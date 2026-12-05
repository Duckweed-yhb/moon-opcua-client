"""Deterministic SecurityPolicy None OPC UA server for local interoperability."""

import asyncio

from asyncua import Server, ua


async def main() -> None:
    server = Server()
    await server.init()
    server.set_endpoint("opc.tcp://127.0.0.1:4840")
    server.set_server_name("moon-opcua-client interoperability server")
    server.set_security_policy([ua.SecurityPolicyType.NoSecurity])
    namespace = await server.register_namespace("urn:moonbit:moon-opcua-client:test")
    demo = await server.nodes.objects.add_object(namespace, "Demo")
    temperature = await demo.add_variable(
        ua.NodeId("Demo.Temperature", namespace),
        "Temperature",
        23.5,
        ua.VariantType.Double,
    )
    await temperature.set_writable()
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
