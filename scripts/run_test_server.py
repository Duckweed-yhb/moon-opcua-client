"""Deterministic SecurityPolicy None OPC UA server for local interoperability.

Stock asyncua 1.1.8 never splits a Browse result: it ignores
``RequestedMaxReferencesPerNode`` and raises ``NotImplementedError`` for
BrowseNext. This controlled harness adds a small in-memory paging layer on
top of the stock view service so the live client can exercise the full
Browse -> BrowseNext -> Read -> Close chain over the real UA-TCP transport.

The paging state lives only in this process; continuation points are
opaque random cursors and are dropped on release or after the last page.
"""

import asyncio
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

    _install_paging(server)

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
