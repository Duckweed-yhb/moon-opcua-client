/* Minimal open62541 oracle for the third-implementation cross-check.
 *
 * The bundled open62541 example server does not expose the node set that
 * `examples/live_crosscheck` asserts on, so this file builds the same small
 * address space the asyncua and node-opcua oracles already expose:
 *
 *   Objects (ns=0;i=85)
 *     └─ Demo               (ns=2;s=Demo, BaseObjectType)
 *          └─ Temperature   (ns=2;s=Demo.Temperature, Double, 23.5, writable)
 *
 * Everything else is left at the open62541 defaults. SecurityPolicy None and
 * an anonymous identity token only, matching the client's declared scope.
 *
 * Pinned upstream: open62541 v1.3.19 (MPL-2.0). Build against the amalgamated
 * distribution so a single header/source pair is enough:
 *
 *   git clone --depth 1 --branch v1.3.19 https://github.com/open62541/open62541.git
 *   cmake -S open62541 -B open62541/build \
 *         -DCMAKE_BUILD_TYPE=Release -DUA_ENABLE_AMALGAMATION=ON \
 *         -DUA_ENABLE_ENCRYPTION=OFF -DUA_NAMESPACE_ZERO=FULL \
 *         -DUA_BUILD_EXAMPLES=OFF
 *   cmake --build open62541/build -j"$(nproc)"
 *   gcc -O2 -o oracle demo_server.c open62541/build/open62541.c \
 *       -Iopen62541/build -lpthread
 *
 * This file is original to this repository; no upstream source is copied in.
 */

#include <open62541.h>

#include <signal.h>
#include <stdio.h>
#include <stdlib.h>

static volatile UA_Boolean running = true;

static void stop_handler(int signum) {
    (void)signum;
    running = false;
}

int main(void) {
    signal(SIGINT, stop_handler);
    signal(SIGTERM, stop_handler);

    UA_Server *server = UA_Server_new();
    if(server == NULL)
        return EXIT_FAILURE;

    UA_ServerConfig *config = UA_Server_getConfig(server);
    /* No certificate: SecurityPolicy None only, port 4842 so this oracle never
     * clashes with asyncua (4840) or node-opcua (4841). */
    UA_StatusCode rc = UA_ServerConfig_setMinimal(config, 4842, NULL);
    if(rc != UA_STATUSCODE_GOOD) {
        UA_Server_delete(server);
        return EXIT_FAILURE;
    }

    UA_UInt16 ns =
        UA_Server_addNamespace(server, "urn:moonbit:moon-opcua-client:test");

    UA_ObjectAttributes demo_attr = UA_ObjectAttributes_default;
    demo_attr.displayName = UA_LOCALIZEDTEXT("en-US", "Demo");
    rc = UA_Server_addObjectNode(server,
                                 UA_NODEID_STRING(ns, "Demo"),
                                 UA_NODEID_NUMERIC(0, UA_NS0ID_OBJECTSFOLDER),
                                 UA_NODEID_NUMERIC(0, UA_NS0ID_ORGANIZES),
                                 UA_QUALIFIEDNAME(ns, "Demo"),
                                 UA_NODEID_NUMERIC(0, UA_NS0ID_BASEOBJECTTYPE),
                                 demo_attr, NULL, NULL);
    if(rc != UA_STATUSCODE_GOOD) {
        fprintf(stderr, "addObjectNode(Demo) failed: %s\n",
                UA_StatusCode_name(rc));
        UA_Server_delete(server);
        return EXIT_FAILURE;
    }

    UA_Double temperature = 23.5;
    UA_VariableAttributes temp_attr = UA_VariableAttributes_default;
    UA_Variant_setScalar(&temp_attr.value, &temperature,
                         &UA_TYPES[UA_TYPES_DOUBLE]);
    temp_attr.displayName = UA_LOCALIZEDTEXT("en-US", "Temperature");
    temp_attr.dataType = UA_TYPES[UA_TYPES_DOUBLE].typeId;
    temp_attr.valueRank = UA_VALUERANK_SCALAR;
    temp_attr.accessLevel = UA_ACCESSLEVELMASK_READ | UA_ACCESSLEVELMASK_WRITE;
    rc = UA_Server_addVariableNode(
        server, UA_NODEID_STRING(ns, "Demo.Temperature"),
        UA_NODEID_STRING(ns, "Demo"),
        UA_NODEID_NUMERIC(0, UA_NS0ID_HASCOMPONENT),
        UA_QUALIFIEDNAME(ns, "Temperature"),
        UA_NODEID_NUMERIC(0, UA_NS0ID_BASEDATAVARIABLETYPE),
        temp_attr, NULL, NULL);
    if(rc != UA_STATUSCODE_GOOD) {
        fprintf(stderr, "addVariableNode(Demo.Temperature) failed: %s\n",
                UA_StatusCode_name(rc));
        UA_Server_delete(server);
        return EXIT_FAILURE;
    }

    printf("open62541 oracle ready: opc.tcp://127.0.0.1:4842 "
           "node=ns=%u;s=Demo.Temperature value=23.5\n",
           (unsigned)ns);
    fflush(stdout);

    rc = UA_Server_run(server, &running);
    UA_Server_delete(server);
    return rc == UA_STATUSCODE_GOOD ? EXIT_SUCCESS : EXIT_FAILURE;
}