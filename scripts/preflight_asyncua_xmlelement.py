"""Why this round cannot publish an XmlElement node value from asyncua 1.1.8.

Run with the same interpreter that runs ``scripts/run_test_server.py``:

    python scripts/preflight_asyncua_xmlelement.py

It prints the versions in play, then asks asyncua's own Variant encoder to
serialize an XmlElement variant and reports the outcome verbatim. A failure here
is the evidence for keeping XmlElement at Partial in ``CONFORMANCE.md`` section 5:
the controlled server has no way to put that value on the wire, so no client-side
read can exercise it. The ExpandedNodeId case is the control: same script, same
encoder, and it succeeds.
"""

import sys


def main() -> int:
    from asyncua import ua
    from asyncua.ua.ua_binary import variant_to_binary

    print(f"python: {sys.version.split()[0]}")
    try:
        import importlib.metadata as metadata

        print(f"asyncua version: {metadata.version('asyncua')}")
    except Exception as exc:  # metadata is informational only
        print(f"asyncua version: unavailable ({exc})")

    cases = [
        (
            "XmlElement",
            ua.Variant(
                '<probe xmlns="urn:moonbit:probe">ok</probe>',
                ua.VariantType.XmlElement,
            ),
        ),
        (
            "ExpandedNodeId (control)",
            ua.Variant(
                ua.ExpandedNodeId(
                    Identifier="Demo.Temperature",
                    NamespaceIndex=2,
                    NamespaceUri="urn:moonbit:moon-opcua-client:test",
                    ServerIndex=0,
                ),
                ua.VariantType.ExpandedNodeId,
            ),
        ),
    ]
    failed = 0
    for name, variant in cases:
        try:
            encoded = variant_to_binary(variant)
        except Exception as exc:
            failed += 1
            print(f"{name}: variant_to_binary raised {type(exc).__name__}: {exc}")
            continue
        print(
            f"{name}: variant_to_binary ok, encoding=0x{encoded[0]:02x} hex={encoded.hex()}"
        )
    print(f"result: {failed} of {len(cases)} cases could not be encoded")
    return 0


if __name__ == "__main__":
    sys.exit(main())
