"""Deterministic SecurityPolicy None OPC UA server for local interoperability.

Stock asyncua 1.1.8 never splits a Browse result: it ignores
``RequestedMaxReferencesPerNode`` and raises ``NotImplementedError`` for
BrowseNext. This controlled harness adds a small in-memory paging layer on
top of the stock view service so the live client can exercise the full
Browse -> BrowseNext -> Read -> Close chain over the real UA-TCP transport.

The paging state lives only in this process; continuation points are
opaque random cursors and are dropped on release or after the last page.

Stock asyncua 1.1.8 also implements TranslateBrowsePathsToNodeIds. The paging
wrapper replaces the stock ViewService, so PagedViewService delegates that
method to the stock implementation; ``OPCUA_TRANSLATE_TRACE=1`` only logs the
server-side translations used as evidence.
"""

import asyncio
import datetime
import logging
import os
import uuid

from asyncua import Server, ua
from asyncua.server.address_space import ViewService
from asyncua.server.internal_session import InternalSession
from asyncua.server.uaprocessor import UaProcessor
from asyncua.ua.ua_binary import struct_from_binary


class _PagedCursor:
    """References left to hand out for one unfinished Browse result."""

    def __init__(self, references, page_size):
        self.references = list(references)
        self.page_size = page_size
        # The first page was already handed out by Browse, so the next
        # BrowseNext slice starts after it.
        self.offset = page_size


class PagedViewService:
    """View service that splits filtered references per requested page size.

    Delegates the reference filtering to the stock :class:`ViewService`, so
    direction / reference-type / node-class semantics stay upstream-owned.
    Only the page slicing and continuation-point bookkeeping are added here.
    """

    def __init__(self, aspace):
        self._stock = ViewService(aspace)
        self._cursors = {}

    def browse(self, params):
        results = []
        page_size = params.RequestedMaxReferencesPerNode
        for desc in params.NodesToBrowse:
            result = self._stock._browse(desc)
            if not result.StatusCode.is_good():
                results.append(result)
                continue
            references = list(result.References)
            if page_size <= 0 or page_size >= len(references):
                result.References = references
                results.append(result)
                continue
            cursor = _PagedCursor(references, page_size)
            cp = uuid.uuid4().bytes
            self._cursors[cp] = cursor
            result.References = references[:page_size]
            result.ContinuationPoint = cp
            results.append(result)
        return results

    def translate_browsepaths_to_nodeids(self, browsepaths):
        results = self._stock.translate_browsepaths_to_nodeids(browsepaths)
        if os.environ.get("OPCUA_TRANSLATE_TRACE") == "1":
            for path, result in zip(browsepaths, results):
                targets = ", ".join(
                    "%s(remaining=%s)"
                    % (str(t.TargetId), int(t.RemainingPathIndex))
                    for t in result.Targets
                )
                print(
                    "translate fixture: starting=%s elements=%d status=0x%08X targets=[%s]"
                    % (
                        str(path.StartingNode),
                        len(path.RelativePath.Elements),
                        int(result.StatusCode.value),
                        targets,
                    ),
                    flush=True,
                )
        return results

    def browse_next(self, parameters):
        results = []
        for raw_cp in parameters.ContinuationPoints:
            cp = bytes(raw_cp)
            result = ua.BrowseResult()
            if parameters.ReleaseContinuationPoints:
                self._cursors.pop(cp, None)
                results.append(result)
                continue
            cursor = self._cursors.get(cp)
            if cursor is None:
                # Bad_ContinuationPointInvalid (0x804A0000): the server no
                # longer recognises the cursor. The client surfaces this as
                # a safe walk failure instead of skipping it.
                result.StatusCode = ua.StatusCode(
                    ua.StatusCodes.BadContinuationPointInvalid
                )
                results.append(result)
                continue
            chunk = cursor.references[cursor.offset : cursor.offset + cursor.page_size]
            cursor.offset += cursor.page_size
            result.References = chunk
            if cursor.offset < len(cursor.references):
                result.ContinuationPoint = cp
            else:
                self._cursors.pop(cp, None)
                result.ContinuationPoint = None
            results.append(result)
        return results


def _install_paging(server):
    """Replace the view service and wire BrowseNext through the processor."""

    paged = PagedViewService(server.iserver.aspace)
    server.iserver.view_service = paged

    async def browse_next(self, parameters):
        return self.iserver.view_service.browse_next(parameters)

    InternalSession.browse_next = browse_next

    original_process = UaProcessor._process_message

    async def process_message(self, typeid, requesthdr, seqhdr, body):
        if typeid == ua.NodeId(
            ua.ObjectIds.BrowseNextRequest_Encoding_DefaultBinary
        ):
            params = struct_from_binary(ua.BrowseNextParameters, body)
            results = await self.session.browse_next(params)
            response = ua.BrowseNextResponse()
            response.Parameters.Results = results
            self.send_response(
                requesthdr.RequestHandle, seqhdr, response
            )
            return True
        return await original_process(
            self, typeid, requesthdr, seqhdr, body
        )

    UaProcessor._process_message = process_message


async def main() -> None:
    logging.basicConfig(level=logging.ERROR)
    if os.environ.get("OPCUA_ACK_TRACE") == "1":
        # Server-side acknowledgement evidence: asyncua logs every Publish
        # request that carries acknowledgements at INFO. Off by default so
        # ordinary harness runs keep their quiet output.
        logging.getLogger("asyncua.server.subscription_service").setLevel(
            logging.INFO
        )
    if os.environ.get("OPCUA_REPUBLISH_TRACE") == "1":
        # Server-side Republish evidence: InternalSubscription.republish logs
        # every retransmission at INFO ("re-publishing ack N"), and the
        # subscription service logs a request for a sequence it does not hold.
        logging.getLogger("asyncua.server.internal_subscription").setLevel(
            logging.INFO
        )
        logging.getLogger("asyncua.server.subscription_service").setLevel(
            logging.INFO
        )
    server = Server()
    await server.init()
    server.set_endpoint("opc.tcp://127.0.0.1:4840")
    server.set_server_name("moon-opcua-client interoperability server")
    server.set_security_policy([ua.SecurityPolicyType.NoSecurity])
    namespace = await server.register_namespace("urn:moonbit:moon-opcua-client:test")
    demo = await server.nodes.objects.add_object(namespace, "Demo")
    # Five child variables give the Browse service enough references to
    # split across continuation points when the client requests a small
    # maxReferencesPerNode, exercising Browse -> BrowseNext on a live server.
    variables = [
        ("Demo.Temperature", "Temperature", 23.5),
        ("Demo.Pressure", "Pressure", 101.3),
        ("Demo.Humidity", "Humidity", 45.0),
        ("Demo.Level", "Level", 0.62),
        ("Demo.Flow", "Flow", 12.4),
    ]
    for node_id, display_name, value in variables:
        variable = await demo.add_variable(
            ua.NodeId(node_id, namespace),
            display_name,
            value,
            ua.VariantType.Double,
        )
        if node_id == "Demo.Temperature":
            await variable.set_writable()
    # A writable String variable gives the chunking example a large payload to
    # write and read back, so the multi-chunk C/F reassembly path can be
    # exercised end to end over the real UA-TCP transport.
    greeting = await demo.add_variable(
        ua.NodeId("Demo.Greeting", namespace),
        "Greeting",
        "hello",
        ua.VariantType.String,
    )
    await greeting.set_writable()
    # A read-only long ASCII String gives the inbound chunking example a large
    # response body. The client declares a small ReceiveBufferSize in its HEL,
    # so the server splits this ReadResponse into continuation (`C`) chunks
    # plus one final (`F`) chunk over the real UA-TCP transport.
    large_text = ("abcdefghij" * 250)
    await demo.add_variable(
        ua.NodeId("Demo.LargeText", namespace),
        "LargeText",
        large_text,
        ua.VariantType.String,
    )
    # Standard Float array and 2x2 matrix nodes exercise legal OPC UA Variant
    # array/matrix values through a real ReadResponse, not only codec fixtures.
    await demo.add_variable(
        ua.NodeId("Demo.FloatArray", namespace),
        "FloatArray",
        ua.Variant([1.25, 2.5, 3.75], ua.VariantType.Float),
    )
    float_matrix = await demo.add_variable(
        ua.NodeId("Demo.FloatMatrix", namespace),
        "FloatMatrix",
        [1.0, 2.0, 3.0, 4.0],
        ua.VariantType.Float,
    )
    await float_matrix.write_value(
        ua.Variant([1.0, 2.0, 3.0, 4.0], ua.VariantType.Float, [2, 2])
    )
    # Non-numeric scalars. The client's Variant codec covers BuiltInType 0-22, but
    # every real-link value used to be a number, a String, or a Float array. These
    # four nodes hand back a NodeId, a StatusCode, a LocalizedText, and a
    # QualifiedName, so the Variant matrix row has live evidence beyond numbers.
    # Both types are frozen dataclasses in asyncua 1.1.8: assign through the
    # constructor, not the attributes.
    scalar_localized_text = ua.LocalizedText(Text="温度", Locale="zh-CN")
    scalar_qualified_name = ua.QualifiedName(
        Name="Temperature", NamespaceIndex=namespace
    )
    scalar_variables = [
        (
            "Demo.ScalarNodeId",
            "ScalarNodeId",
            ua.Variant(
                ua.NodeId("Demo.Temperature", namespace), ua.VariantType.NodeId
            ),
        ),
        (
            "Demo.ScalarStatusCode",
            "ScalarStatusCode",
            ua.Variant(
                ua.StatusCode(0x80340000), ua.VariantType.StatusCode
            ),
        ),
        (
            "Demo.ScalarLocalizedText",
            "ScalarLocalizedText",
            ua.Variant(scalar_localized_text, ua.VariantType.LocalizedText),
        ),
        (
            "Demo.ScalarQualifiedName",
            "ScalarQualifiedName",
            ua.Variant(scalar_qualified_name, ua.VariantType.QualifiedName),
        ),
    ]
    for node_id, display_name, value in scalar_variables:
        await demo.add_variable(
            ua.NodeId(node_id, namespace), display_name, value
        )

    # One node per server-producible BuiltInType family, for
    # examples/live_read_builtin_types. Each value is chosen so that a
    # mis-decoded field cannot accidentally match: signed values are negative,
    # unsigned values sit above the signed range of the same width, the Guid is
    # not all zeros, the DateTime is a fixed instant, the LocalizedText has a
    # non-ASCII body, and the ByteString carries 0x00/0x7f/0x80/0xff. XmlElement
    # is deliberately absent: asyncua 1.1.8 has no encoder for that variant, so no
    # node value of that type can be published (see
    # docs/evidence/2026-12-14-builtin-type-coverage/02-asyncua-xmlelement-preflight.log).
    builtin_guid = uuid.UUID("00112233-4455-6677-8899-aabbccddeeff")
    builtin_datetime = datetime.datetime(
        2026, 12, 14, 3, 4, 5, 678000, tzinfo=datetime.timezone.utc
    )
    builtin_variables = [
        # BuiltInType 0: a Variant with no body. BaseDataType (i=24) is the only
        # DataType a null Variant can be declared under, so the node carries it
        # explicitly; on the wire the value is a single 0x00 type byte.
        ("Null", ua.Variant(None, ua.VariantType.Null)),
        ("Boolean", ua.Variant(True, ua.VariantType.Boolean)),
        ("SByte", ua.Variant(-42, ua.VariantType.SByte)),
        ("Byte", ua.Variant(200, ua.VariantType.Byte)),
        ("Int16", ua.Variant(-12345, ua.VariantType.Int16)),
        ("UInt16", ua.Variant(54321, ua.VariantType.UInt16)),
        ("Int32", ua.Variant(-1234567890, ua.VariantType.Int32)),
        ("UInt32", ua.Variant(3210987654, ua.VariantType.UInt32)),
        ("Int64", ua.Variant(-1234567890123456, ua.VariantType.Int64)),
        ("UInt64", ua.Variant(12345678901234567890, ua.VariantType.UInt64)),
        ("Float", ua.Variant(1.5, ua.VariantType.Float)),
        ("Double", ua.Variant(2.718281828459045, ua.VariantType.Double)),
        ("String", ua.Variant("moonbit-builtin-probe", ua.VariantType.String)),
        ("DateTime", ua.Variant(builtin_datetime, ua.VariantType.DateTime)),
        ("Guid", ua.Variant(builtin_guid, ua.VariantType.Guid)),
        (
            "ByteString",
            ua.Variant(b"\x00\x01\x7f\x80\xff", ua.VariantType.ByteString),
        ),
        (
            "NodeId",
            ua.Variant(
                ua.NodeId("Demo.Temperature", namespace), ua.VariantType.NodeId
            ),
        ),
        (
            "ExpandedNodeId",
            ua.Variant(
                ua.ExpandedNodeId(
                    Identifier="Demo.Temperature",
                    NamespaceIndex=namespace,
                    NamespaceUri="urn:moonbit:moon-opcua-client:test",
                    ServerIndex=0,
                ),
                ua.VariantType.ExpandedNodeId,
            ),
        ),
        # Part 6 says an ExpandedNodeId that carries a NamespaceUri shall have a
        # namespace index of 0; asyncua writes both any way. The client keeps the
        # URI and normalises the index to 0, which the row above records. This
        # row is the plain index-only form.
        (
            "ExpandedNodeIdIndexOnly",
            ua.Variant(
                ua.ExpandedNodeId(
                    Identifier="Demo.Temperature", NamespaceIndex=namespace
                ),
                ua.VariantType.ExpandedNodeId,
            ),
        ),
        ("StatusCode", ua.Variant(ua.StatusCode(0x80340000), ua.VariantType.StatusCode)),
        (
            "QualifiedName",
            ua.Variant(
                ua.QualifiedName(Name="Temperature", NamespaceIndex=namespace),
                ua.VariantType.QualifiedName,
            ),
        ),
        (
            "LocalizedText",
            ua.Variant(
                ua.LocalizedText(Text="温度", Locale="zh-CN"),
                ua.VariantType.LocalizedText,
            ),
        ),
        (
            "ExtensionObject",
            ua.Variant(
                ua.ExtensionObject(TypeId=ua.NodeId(864), Body=b"\x01\x02\x03\x04"),
                ua.VariantType.ExtensionObject,
            ),
        ),
        # BuiltInType 24: a Variant[] whose elements keep their own types, and a
        # Variant that contains one Int32 Variant. Both are what
        # uabinary/variant.mbt decodes locally instead of through MoonUA.
        (
            "VariantArray",
            ua.Variant(
                [
                    ua.Variant(7, ua.VariantType.Int32),
                    ua.Variant("hi", ua.VariantType.String),
                    ua.Variant(True, ua.VariantType.Boolean),
                ],
                ua.VariantType.Variant,
            ),
        ),
        (
            "VariantNested",
            # A Variant whose single element is itself a Variant array: on the
            # wire that is 0x98 01 | 0x98 02 06 07 06 08, i.e. two levels of
            # BuiltInType 24. asyncua keeps it because a Variant-list value is
            # not unwrapped by ua.Variant.__post_init__.
            ua.Variant(
                [
                    ua.Variant(
                        [
                            ua.Variant(7, ua.VariantType.Int32),
                            ua.Variant(8, ua.VariantType.Int32),
                        ],
                        ua.VariantType.Variant,
                    )
                ],
                ua.VariantType.Variant,
            ),
        ),
    ]
    # The families live under their own object rather than under Demo.
    # examples/live_read walks the Demo branch through the paged Browse planner
    # with an 8-page limit; 22 extra children below Demo push that walk past it.
    # NodeIds keep the "Demo.Builtin<Family>" identifiers, so every path quoted
    # in the builtin evidence log stays valid.
    demo_builtin = await server.nodes.objects.add_object(namespace, "DemoBuiltin")
    for suffix, value in builtin_variables:
        extra = {}
        if suffix == "ExtensionObject":
            # asyncua cannot guess a DataType for a bare ExtensionObject variant
            # (`_guess_datatype` raises UaError), so the variable is declared
            # Structure (i=22), which is what a server publishes for one.
            extra["datatype"] = ua.NodeId(22)
        if suffix in ("VariantArray", "VariantNested"):
            # Same reason: a Variant-typed value has no inferable DataType, so
            # the variable is declared Variant (i=24) explicitly.
            extra["datatype"] = ua.NodeId(24)
        if suffix == "Null":
            # A null Variant has no inferable DataType either; BaseDataType is
            # the DataType every server publishes for a bare null value.
            extra["datatype"] = ua.NodeId(24)
        await demo_builtin.add_variable(
            ua.NodeId("Demo.Builtin" + suffix, namespace),
            "Builtin" + suffix,
            value,
            **extra,
        )

    # DataChangeFilter PercentDeadband node: Part 4 §7.22.2 defines
    # DeadbandType=Percent as "PercentDeadband (This type is specified in
    # OPC 10000-8)"; Part 8 §7.2 makes the deadband
    # (deadbandValue / 100.0) * (EURange.high - EURange.low) and requires an
    # EURange Property on the Variable. Kept under its own object so the Demo
    # branch reference counts used by examples/live_read do not change.
    analog = await server.nodes.objects.add_object(namespace, "Analog")
    percent_variable = await analog.add_variable(
        ua.NodeId("Analog.PercentTemperature", namespace),
        "PercentTemperature",
        50.0,
        ua.VariantType.Double,
    )
    await percent_variable.set_writable()
    await percent_variable.add_property(
        ua.NodeId("Analog.PercentTemperature.EURange", namespace),
        "EURange",
        ua.Range(Low=0.0, High=100.0),
    )

    _install_paging(server)

    # Republish error fixture: OPC UA Part 4 §5.14.6 Republish returns
    # BadSubscriptionIdInvalid (0x80280000) for an unknown subscription and
    # BadMessageNotAvailable (0x807B0000) for a sequence the subscription no
    # longer holds. Stock asyncua 1.1.8's SubscriptionService.republish has a
    # TODO and returns an empty NotificationMessage with ServiceResult Good in
    # both cases. With OPCUA_REPUBLISH_ERRORS=1 the controlled server keeps the
    # real subscription/PublishResult state (a still-held sequence is
    # retransmitted through asyncua's real republish path, which pops it) and
    # only sets the Part 4 ServiceResult on the real TypeId 835 response when
    # the subscription id is unknown or the sequence is no longer available.
    # It is not a UA-TCP stub.
    if os.environ.get("OPCUA_REPUBLISH_ERRORS") == "1":
        previous_process = UaProcessor._process_message

        async def process_message_republish_errors(
            self, typeid, requesthdr, seqhdr, body
        ):
            if typeid == ua.NodeId(
                ua.ObjectIds.RepublishRequest_Encoding_DefaultBinary
            ):
                params = struct_from_binary(ua.RepublishParameters, body.copy())
                subscriptions = self.session.subscription_service.subscriptions
                if params.SubscriptionId not in subscriptions:
                    code = ua.StatusCodes.BadSubscriptionIdInvalid
                    name = "Bad_SubscriptionIdInvalid"
                    print(
                        "republish-errors fixture: "
                        f"subscription={params.SubscriptionId} "
                        f"sequence={params.RetransmitSequenceNumber} "
                        f"service_result={name} status={int(code):08x}",
                        flush=True,
                    )
                    response = ua.RepublishResponse()
                    response.ResponseHeader.ServiceResult = ua.StatusCode(code)
                    response.NotificationMessage = ua.NotificationMessage()
                    self.send_response(requesthdr.RequestHandle, seqhdr, response)
                    return True
                subscription = subscriptions[params.SubscriptionId]
                if (
                    params.RetransmitSequenceNumber
                    in subscription._not_acknowledged_results
                ):
                    return await previous_process(
                        self, typeid, requesthdr, seqhdr, body
                    )
                code = ua.StatusCodes.BadMessageNotAvailable
                name = "Bad_MessageNotAvailable"
                print(
                    "republish-errors fixture: "
                    f"subscription={params.SubscriptionId} "
                    f"sequence={params.RetransmitSequenceNumber} "
                    f"service_result={name} status={int(code):08x}",
                    flush=True,
                )
                response = ua.RepublishResponse()
                response.ResponseHeader.ServiceResult = ua.StatusCode(code)
                response.NotificationMessage = ua.NotificationMessage()
                self.send_response(requesthdr.RequestHandle, seqhdr, response)
                return True
            return await previous_process(self, typeid, requesthdr, seqhdr, body)

        UaProcessor._process_message = process_message_republish_errors

    # Re-establishing-connections fixture (OPC 10000-4 §6.7): with
    # OPCUA_RECOVERY_FIXTURE=1 the controlled server adds the two standard
    # behaviours stock asyncua 1.1.8 lacks for re-establishing a connection,
    # on top of its real Session / InternalSubscription /
    # _not_acknowledged_results state (it is not a UA-TCP stub):
    #   * A lost TCP connection does not delete the Session or its
    #     Subscriptions (stock asyncua closes the Session on connection_lost).
    #   * ActivateSession from a new connection carrying the token of an
    #     existing Session re-assigns that Session and its Subscriptions to the
    #     new connection. A Session whose connection was lost longer ago than
    #     OPCUA_RECOVERY_SESSION_TIMEOUT_MS (default 2000 ms) is treated as
    #     expired and answers the standard ServiceFault
    #     Bad_SessionIdInvalid (0x80250000), which is what forces a client
    #     onto the "new Session + TransferSubscriptions" branch of §6.7.
    #   * TransferSubscriptions (TypeId 841 -> 844) moves a real
    #     InternalSubscription to the calling Session, re-binds its Publish
    #     callbacks to the calling connection and reports the still
    #     unacknowledged sequence numbers as availableSequenceNumbers.
    #   * With OPCUA_RECOVERY_SEND_INITIAL_VALUES=1 a successful transfer with
    #     sendInitialValues=true applies OPC 10000-4 §5.14.7 Table 94 on the
    #     real MonitoredItem state: for each Reporting data item with no value
    #     queued, the current (last sent) value is enqueued for the next
    #     Publish response; items with a queued value keep that queued value.
    #   * With OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL set, a subscription
    #     whose RevisedPublishingInterval matches it exists on the server but
    #     TransferSubscriptions refuses the move with Bad_SubscriptionIdInvalid.
    if os.environ.get("OPCUA_RECOVERY_FIXTURE") == "1":
        import time as _time

        from asyncua.server.internal_session import SessionState

        recovery_sessions = {}
        recovery_lost_at = {}
        recovery_previous_process = UaProcessor._process_message
        recovery_previous_close = UaProcessor.close

        async def close_recovery(self):
            session = self.session
            if session is not None and session.state != SessionState.Closed:
                recovery_lost_at[session.auth_token.Identifier] = _time.monotonic()
                self._closing = True
                print(
                    "recovery fixture: connection lost for "
                    f"session={session.session_id.Identifier}; session and its "
                    "subscriptions kept for §6.7 re-establishment",
                    flush=True,
                )
                return
            return await recovery_previous_close(self)

        def rebind_subscriptions(processor, session):
            for sub in session.subscription_service.subscriptions.values():
                if sub.session_id == session.session_id:
                    sub.pub_result_callback = processor.forward_publish_response
                    sub.pub_request_callback = processor.get_publish_request

        async def process_message_recovery(self, typeid, requesthdr, seqhdr, body):
            if typeid == ua.NodeId(
                ua.ObjectIds.ActivateSessionRequest_Encoding_DefaultBinary
            ):
                # ActivateSession body is the bare ActivateSessionParameters (the
                # RequestHeader, carrying the authentication token, is decoded
                # separately as requesthdr by UaProcessor.process_message).
                token = requesthdr.AuthenticationToken.Identifier
                session = recovery_sessions.get(token)
                if session is not None and self.session is None:
                    lost_at = recovery_lost_at.get(token)
                    timeout_ms = float(
                        os.environ.get("OPCUA_RECOVERY_SESSION_TIMEOUT_MS", "2000")
                    )
                    expired = (
                        lost_at is not None
                        and (_time.monotonic() - lost_at) * 1000.0 > timeout_ms
                    )
                    if expired or session.state == SessionState.Closed:
                        recovery_sessions.pop(token, None)
                        session.state = SessionState.Closed
                        print(
                            "recovery fixture: session="
                            f"{session.session_id.Identifier} expired "
                            f"(lost {(_time.monotonic() - lost_at) * 1000.0:.0f} ms ago) "
                            "-> ActivateSession answers Bad_SessionIdInvalid",
                            flush=True,
                        )
                    else:
                        self.session = session
                        if session.state == SessionState.Activated:
                            session.state = SessionState.Created
                        rebind_subscriptions(self, session)
                        print(
                            "recovery fixture: ActivateSession re-assigns "
                            f"existing session={session.session_id.Identifier} to a "
                            "new SecureChannel",
                            flush=True,
                        )
                return await recovery_previous_process(
                    self, typeid, requesthdr, seqhdr, body
                )

            if typeid == ua.NodeId(
                ua.ObjectIds.TransferSubscriptionsRequest_Encoding_DefaultBinary
            ):
                import copy as _copy

                params = struct_from_binary(
                    ua.TransferSubscriptionsParameters, body.copy()
                )
                response = ua.TransferSubscriptionsResponse()
                subscription_service = self.session.subscription_service
                refuse_raw = os.environ.get(
                    "OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL"
                )
                refuse_interval = float(refuse_raw) if refuse_raw else None
                send_initial_enabled = (
                    os.environ.get("OPCUA_RECOVERY_SEND_INITIAL_VALUES") == "1"
                )
                for subscription_id in params.SubscriptionIds:
                    result = ua.TransferResult()
                    sub = subscription_service.subscriptions.get(subscription_id)
                    if sub is None:
                        result.StatusCode_ = ua.StatusCode(
                            ua.StatusCodes.BadSubscriptionIdInvalid
                        )
                    elif sub.session_id == self.session.session_id:
                        result.StatusCode_ = ua.StatusCode(
                            ua.StatusCodes.BadNothingToDo
                        )
                    elif (
                        refuse_interval is not None
                        and abs(
                            float(sub.data.RevisedPublishingInterval)
                            - refuse_interval
                        )
                        < 1e-6
                    ):
                        result.StatusCode_ = ua.StatusCode(
                            ua.StatusCodes.BadSubscriptionIdInvalid
                        )
                        print(
                            "recovery fixture: TransferSubscriptions refusal "
                            f"subscription={subscription_id} "
                            f"interval={sub.data.RevisedPublishingInterval} "
                            "exists but is configured untransferable -> "
                            "Bad_SubscriptionIdInvalid",
                            flush=True,
                        )
                    else:
                        sub.session_id = self.session.session_id
                        sub.pub_result_callback = self.forward_publish_response
                        sub.pub_request_callback = self.get_publish_request
                        result.StatusCode_ = ua.StatusCode(0)
                        result.AvailableSequenceNumbers = list(
                            sub._not_acknowledged_results.keys()
                        )
                        if params.SendInitialValues and send_initial_enabled:
                            initial_values = []
                            queued_preserved = []
                            for mid, mdata in (
                                sub.monitored_item_srv._monitored_items.items()
                            ):
                                if mdata.mode != ua.MonitoringMode.Reporting:
                                    continue
                                if sub._triggered_datachanges.get(mid):
                                    queued_preserved.append(mid)
                                    continue
                                current = (
                                    mdata.mvalue.get_current_datavalue()
                                )
                                if current is None:
                                    continue
                                event = ua.MonitoredItemNotification()
                                event.ClientHandle = mdata.client_handle
                                event.Value = _copy.deepcopy(current)
                                sub._triggered_datachanges[mid] = [event]
                                value = (
                                    current.Value.Value
                                    if current.Value is not None
                                    else None
                                )
                                initial_values.append(
                                    (mdata.client_handle, value)
                                )
                            print(
                                "recovery fixture: sendInitialValues "
                                f"subscription={subscription_id} "
                                f"initial_values={initial_values} "
                                f"queued_preserved={queued_preserved}",
                                flush=True,
                            )
                    response.Parameters.Results.append(result)
                    print(
                        "recovery fixture: TransferSubscriptions "
                        f"subscription={subscription_id} "
                        f"to session={self.session.session_id.Identifier} "
                        f"status={int(result.StatusCode_.value):08x} "
                        f"available={list(result.AvailableSequenceNumbers)} "
                        f"sendInitialValues={params.SendInitialValues}",
                        flush=True,
                    )
                response.ResponseHeader.ServiceResult = ua.StatusCode(0)
                self.send_response(requesthdr.RequestHandle, seqhdr, response)
                return True

            processed = await recovery_previous_process(
                self, typeid, requesthdr, seqhdr, body
            )
            if typeid == ua.NodeId(
                ua.ObjectIds.CreateSessionRequest_Encoding_DefaultBinary
            ):
                if self.session is not None:
                    recovery_sessions[self.session.auth_token.Identifier] = self.session
            return processed

        from asyncua.server.internal_subscription import InternalSubscription
        from asyncua.server.subscription_service import SubscriptionService

        original_recovery_create_subscription = (
            SubscriptionService.create_subscription
        )

        async def create_subscription_with_log(
            self, params, callback, session_id, request_callback=None
        ):
            result = await original_recovery_create_subscription(
                self, params, callback, session_id, request_callback
            )
            print(
                "recovery fixture: CreateSubscription "
                f"id={result.SubscriptionId} "
                f"interval={result.RevisedPublishingInterval}",
                flush=True,
            )
            return result

        SubscriptionService.create_subscription = create_subscription_with_log
        original_recovery_create_monitored_items = (
            SubscriptionService.create_monitored_items
        )

        async def create_monitored_items_with_log(self, params):
            results = await original_recovery_create_monitored_items(
                self, params
            )
            print(
                "recovery fixture: CreateMonitoredItems "
                f"subscription={params.SubscriptionId} "
                f"results={[r.MonitoredItemId for r in results]}",
                flush=True,
            )
            return results

        SubscriptionService.create_monitored_items = (
            create_monitored_items_with_log
        )
        original_recovery_pop_publish_result = (
            InternalSubscription._pop_publish_result
        )

        def pop_publish_result_with_log(self):
            result = original_recovery_pop_publish_result(self)
            items = []
            for notif in getattr(
                result.NotificationMessage, "NotificationData", []
            ):
                for item in getattr(notif, "MonitoredItems", []):
                    value = None
                    if item.Value is not None and item.Value.Value is not None:
                        value = item.Value.Value.Value
                    items.append((item.ClientHandle, value))
            if items:
                print(
                    "recovery fixture: PublishResult "
                    f"subscription={self.data.SubscriptionId} "
                    f"seq={result.NotificationMessage.SequenceNumber} "
                    f"items={items}",
                    flush=True,
                )
            return result

        InternalSubscription._pop_publish_result = (
            pop_publish_result_with_log
        )
        UaProcessor.close = close_recovery
        UaProcessor._process_message = process_message_recovery

    # Pure-silent Publish fixture: with OPCUA_SILENT_PUBLISH=1 every
    # PublishRequest is consumed without a PublishResponse while the TCP
    # connection stays open. examples/live_silent_publish uses it to exercise
    # the client-side Publish deadline, KeepAlive idle window and the
    # exhaustion/cancellation terminal states over a live socket.
    if os.environ.get("OPCUA_SILENT_PUBLISH") == "1":
        previous_process = UaProcessor._process_message

        async def process_message_silent_publish(
            self, typeid, requesthdr, seqhdr, body
        ):
            if typeid == ua.NodeId(
                ua.ObjectIds.PublishRequest_Encoding_DefaultBinary
            ):
                print(
                    "silent-publish fixture: consumed PublishRequest "
                    f"handle={requesthdr.RequestHandle}, no response",
                    flush=True,
                )
                return True
            return await previous_process(
                self, typeid, requesthdr, seqhdr, body
            )

        UaProcessor._process_message = process_message_silent_publish

    # DataChangeFilter trace fixture: with OPCUA_DEADBAND_TRACE=1 the asyncua
    # absolute deadband evaluation logs each old/new value pair and its decision
    # so evidence can correlate server suppression with client notifications.
    # asyncua 1.1.8 implements Absolute deadband; Percent only logs a warning.
    if os.environ.get("OPCUA_DEADBAND_TRACE") == "1":
        from asyncua.server.monitored_item_service import MonitoredItemService

        original_deadband_exceeded = MonitoredItemService._is_deadband_exceeded

        def traced_deadband_exceeded(self, values, flt):
            passed = original_deadband_exceeded(self, values, flt)
            current = values.get_current_datavalue()
            old = values.get_old_datavalue()
            new_value = current.Value.Value if current is not None else None
            old_value = old.Value.Value if old is not None else None
            print(
                "deadband fixture: "
                f"trigger={int(flt.Trigger)} type={flt.DeadbandType} "
                f"deadband={flt.DeadbandValue} old={old_value} new={new_value} "
                f"passed={bool(passed)}",
                flush=True,
            )
            return passed

        MonitoredItemService._is_deadband_exceeded = traced_deadband_exceeded

    # DataChangeFilter PercentDeadband fixture: with OPCUA_PERCENT_DEADBAND=1
    # the controlled server evaluates DeadbandType=Percent per OPC 10000-4
    # §7.22.2 (which delegates the PercentDeadband definition to OPC 10000-8
    # §7.2). Part 8 §7.2 pseudo code: a DataChange is reported when
    #   |last cached value - current value| >
    #       (deadbandValue / 100.0) * (EURange.high - EURange.low)
    # "last cached value" is the last value pushed to the queue (Part 4
    # §7.22.2) and the deadband is ignored when the StatusCode changes
    # (Part 4 Table 142). asyncua 1.1.8 itself only logs a warning and always
    # reports for Percent; EURange is read from the monitored Variable's
    # EURange Property in the address space when the item is created.
    if os.environ.get("OPCUA_PERCENT_DEADBAND") == "1":
        from asyncua.server.monitored_item_service import MonitoredItemService

        def _read_eurange(aspace, nodeid):
            node = aspace.get(nodeid)
            if node is None:
                return None
            for ref in node.references:
                browsename = ref.BrowseName
                if browsename is not None and browsename.Name == "EURange":
                    dv = aspace.read_attribute_value(ref.NodeId, ua.AttributeIds.Value)
                    value = (
                        dv.Value.Value
                        if dv is not None and dv.Value is not None
                        else None
                    )
                    if (
                        value is not None
                        and hasattr(value, "Low")
                        and hasattr(value, "High")
                    ):
                        return (float(value.Low), float(value.High))
            return None

        def _fmt_eurange(eurange):
            if eurange is None:
                return "None"
            return f"{eurange[0]}..{eurange[1]}"

        original_make_common = MonitoredItemService._make_monitored_item_common

        def make_monitored_item_common_with_percent(self, params):
            result, mdata = original_make_common(self, params)
            flt = params.RequestedParameters.Filter
            if (
                flt is not None
                and getattr(flt, "DeadbandType", None) == ua.DeadbandType.Percent
            ):
                eurange = _read_eurange(self.aspace, params.ItemToMonitor.NodeId)
                object.__setattr__(flt, "_fixture_eurange", eurange)
                object.__setattr__(flt, "_fixture_last_pushed", None)
                nodeid = params.ItemToMonitor.NodeId
                print(
                    "percent deadband fixture: item "
                    f"node=ns={nodeid.NamespaceIndex};s={nodeid.Identifier} "
                    f"deadband={flt.DeadbandValue} eurange={_fmt_eurange(eurange)}",
                    flush=True,
                )
            return result, mdata

        MonitoredItemService._make_monitored_item_common = (
            make_monitored_item_common_with_percent
        )

        original_percent_deadband_exceeded = MonitoredItemService._is_deadband_exceeded

        def percent_deadband_exceeded(self, values, flt):
            if getattr(flt, "DeadbandType", None) != ua.DeadbandType.Percent:
                return original_percent_deadband_exceeded(self, values, flt)
            current = values.get_current_datavalue()
            old = values.get_old_datavalue()
            new_value = (
                current.Value.Value
                if current is not None and current.Value is not None
                else None
            )
            eurange = getattr(flt, "_fixture_eurange", None)
            last_pushed = getattr(flt, "_fixture_last_pushed", None)
            threshold = None
            baseline = None
            if eurange is not None:
                threshold = (flt.DeadbandValue / 100.0) * (eurange[1] - eurange[0])
            if old is None:
                # First sample is always reported.
                passed = True
            elif eurange is None or threshold is None:
                # Part 8 §7.3 Table 61: PercentDeadband without EURange is
                # Bad_DeadbandFilterInvalid; this fixture simply does not pass.
                passed = False
                baseline = last_pushed
            elif current.StatusCode != old.StatusCode:
                # Part 4 Table 142: deadband is ignored when status changes.
                passed = True
                baseline = last_pushed
            else:
                baseline = (
                    last_pushed if last_pushed is not None else old.Value.Value
                )
                passed = abs(baseline - new_value) > threshold
            if passed and new_value is not None:
                object.__setattr__(flt, "_fixture_last_pushed", new_value)
            print(
                "percent deadband fixture: "
                f"trigger={int(flt.Trigger)} type={int(flt.DeadbandType)} "
                f"deadband={flt.DeadbandValue} eurange={_fmt_eurange(eurange)} "
                f"threshold={threshold} "
                f"last={baseline if baseline is not None else 'None'} new={new_value} "
                f"passed={bool(passed)}",
                flush=True,
            )
            return passed

        MonitoredItemService._is_deadband_exceeded = percent_deadband_exceeded

    # MonitoredItem queue overflow fixture: OPC 10000-4 §5.13.1.5 / §7.21
    # Table 140 / §7.38 Table 177. Stock asyncua 1.1.8's
    # InternalSubscription._enqueue_event always pops the oldest entry when
    # full (it ignores DiscardOldest) and never sets the DataValue Overflow
    # InfoBits bit (bit 7, 0x80). With OPCUA_QUEUE_OVERFLOW=1 the controlled
    # server keeps asyncua's real queue/pop behavior, counts each discarded
    # notification, and sets the Overflow bit on the new value exactly when
    # the queue size is greater than one (the spec forbids setting the bit
    # when the queue size is 1). The fixture only changes that status bit and
    # emits observation lines; it is not a UA-TCP stub.
    if os.environ.get("OPCUA_QUEUE_OVERFLOW") == "1":
        import dataclasses
        from asyncua.server.internal_subscription import InternalSubscription
        from asyncua.server.monitored_item_service import MonitoredItemService

        original_make_common = MonitoredItemService._make_monitored_item_common

        def make_monitored_item_common_with_discard(self, params):
            result, mdata = original_make_common(self, params)
            object.__setattr__(
                mdata,
                "_fixture_discard_oldest",
                bool(params.RequestedParameters.DiscardOldest),
            )
            return result, mdata

        MonitoredItemService._make_monitored_item_common = (
            make_monitored_item_common_with_discard
        )

        original_enqueue_datachange = InternalSubscription.enqueue_datachange_event

        async def enqueue_datachange_with_overflow(self, mid, eventdata, maxsize):
            queue = self._triggered_datachanges
            existing = queue.get(mid)
            overflow = (
                maxsize != 0
                and existing is not None
                and len(existing) >= maxsize
            )
            if overflow:
                mdata = self.monitored_item_srv._monitored_items.get(mid)
                discard_oldest = getattr(mdata, "_fixture_discard_oldest", True)
                stats = getattr(self, "_fixture_queue_overflow_drops", None)
                if stats is None:
                    stats = {}
                    object.__setattr__(self, "_fixture_queue_overflow_drops", stats)
                stats[mid] = stats.get(mid, 0) + 1
                drops = stats[mid]
                overflow_bit = 0
                new_event = eventdata
                if maxsize > 1:
                    dv = eventdata.Value
                    old_sc = (
                        dv.StatusCode.value
                        if getattr(dv, "StatusCode", None) is not None
                        else 0
                    )
                    new_dv = dataclasses.replace(
                        dv,
                        StatusCode_=ua.StatusCode(old_sc | 0x00000080),
                    )
                    new_event = dataclasses.replace(eventdata, Value=new_dv)
                    overflow_bit = 1
                value = None
                if (
                    new_event.Value is not None
                    and getattr(new_event.Value, "Value", None) is not None
                ):
                    value = new_event.Value.Value.Value
                print(
                    "queue-overflow fixture: "
                    f"sub={self.data.SubscriptionId} mid={mid} "
                    f"queue_size={maxsize} discard_oldest={discard_oldest} "
                    f"dropped={drops} overflow_bit={overflow_bit} value={value}",
                    flush=True,
                )
                if maxsize > 1 and not discard_oldest:
                    existing[-1] = new_event
                    return
                eventdata = new_event
            await original_enqueue_datachange(self, mid, eventdata, maxsize)

        InternalSubscription.enqueue_datachange_event = (
            enqueue_datachange_with_overflow
        )

    # Event source: a BaseEventType generator on the Server object. It emits on a
    # fixed cadence, so a client that subscribes to the Server object's
    # EventNotifier with an EventFilter receives a real EventNotificationList.
    event_generator = await server.get_event_generator()
    event_generator.event.Severity = 500
    event_generator.event.SourceName = "Demo"

    async def emit_events() -> None:
        while True:
            await asyncio.sleep(0.3)
            try:
                await event_generator.trigger(message="Demo over-temperature")
            except Exception:  # keep the fixture alive for the next tick
                logging.exception("event trigger failed")

    if os.environ.get("OPCUA_EVENTS", "1") == "1":
        asyncio.create_task(emit_events())

    # StatusChange fixture: with OPCUA_STATUSCHANGE=1 every new subscription gets
    # a Bad_Timeout status change a while after creation, so a client that keeps
    # publishing receives a real StatusChangeNotification body. Off by default so
    # the other harnesses see exactly the traffic they always saw.
    if os.environ.get("OPCUA_STATUSCHANGE") == "1":
        from asyncua.server.subscription_service import SubscriptionService

        original_create_subscription = SubscriptionService.create_subscription

        async def create_subscription_with_statuschange(
            self, params, callback, session_id, request_callback=None
        ):
            result = await original_create_subscription(
                self, params, callback, session_id, request_callback
            )

            async def trigger_later() -> None:
                # The client's DataChange round can consume the first status change
                # before it starts watching for one, so enqueue on a fixed cadence
                # until the watching loop has had several chances to see a body.
                for _ in range(4):
                    await asyncio.sleep(0.8)
                    subscription = self.subscriptions.get(result.SubscriptionId)
                    if subscription is None:
                        print(
                            f"statuschange fixture: subscription {result.SubscriptionId} is gone",
                            flush=True,
                        )
                        return
                    print(
                        f"statuschange fixture: triggering for subscription {result.SubscriptionId}",
                        flush=True,
                    )
                    await subscription.monitored_item_srv.trigger_statuschange(
                        ua.StatusCode(ua.StatusCodes.BadTimeout)
                    )

            asyncio.create_task(trigger_later())
            return result

        SubscriptionService.create_subscription = create_subscription_with_statuschange

        # Stock asyncua 1.1.8 only checks startup / data changes / events in
        # InternalSubscription.has_published_results, so a queued status change
        # waits for the KeepAlive counter instead of riding the Publish request
        # the client already keeps in flight. Honour the queue directly here;
        # the normal _pop_triggered_statuschanges path still encodes and sends
        # the real StatusChangeNotification body.
        from asyncua.server.internal_subscription import InternalSubscription

        original_has_published_results = InternalSubscription.has_published_results

        def has_published_results_with_statuschange(self):
            if self._triggered_statuschanges:
                print(
                    "statuschange fixture: queued notification forces publish "
                    f"for subscription {self.data.SubscriptionId}",
                    flush=True,
                )
                return True
            return original_has_published_results(self)

        InternalSubscription.has_published_results = (
            has_published_results_with_statuschange
        )

        original_forward = UaProcessor.forward_publish_response

        async def forward_publish_response_with_trace(self, result, requestdata):
            kinds = [
                type(notif).__name__
                for notif in result.NotificationMessage.NotificationData
            ]
            print(
                "statuschange fixture: forwards PublishResponse "
                f"seq={result.NotificationMessage.SequenceNumber} kinds={kinds}",
                flush=True,
            )
            await original_forward(self, result, requestdata)

        UaProcessor.forward_publish_response = forward_publish_response_with_trace


    print(
        "OPC UA test server ready: opc.tcp://127.0.0.1:4840 "
        f"node=ns={namespace};s=Demo.Temperature value=23.5",
        flush=True,
    )
    async with server:
        while True:
            await asyncio.sleep(3600)


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
