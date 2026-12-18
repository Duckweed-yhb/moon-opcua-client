/* Minimal open62541 oracle for the third-implementation cross-check.
 *
 * The bundled open62541 example server does not expose the node set that
 * `examples/live_crosscheck` asserts on, so this file builds the same small
 * address space the asyncua and node-opcua oracles already expose:
 *
 *   Objects (ns=0;i=85)
 *     └─ Demo               (ns=2;s=Demo, BaseObjectType)
 *          ├─ Temperature   (ns=2;s=Demo.Temperature, Double, 23.5, writable)
 *          ├─ Pressure      (ns=2;s=Demo.Pressure, Double, 101.3, read-only)
 *          └─ Humidity      (ns=2;s=Demo.Humidity, Double, 45.0, read-only)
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

    UA_Double pressure = 101.3;
    UA_VariableAttributes pressure_attr = UA_VariableAttributes_default;
    UA_Variant_setScalar(&pressure_attr.value, &pressure,
                         &UA_TYPES[UA_TYPES_DOUBLE]);
    pressure_attr.displayName = UA_LOCALIZEDTEXT("en-US", "Pressure");
    pressure_attr.dataType = UA_TYPES[UA_TYPES_DOUBLE].typeId;
    pressure_attr.valueRank = UA_VALUERANK_SCALAR;
    pressure_attr.accessLevel = UA_ACCESSLEVELMASK_READ;
    rc = UA_Server_addVariableNode(
        server, UA_NODEID_STRING(ns, "Demo.Pressure"),
        UA_NODEID_STRING(ns, "Demo"),
        UA_NODEID_NUMERIC(0, UA_NS0ID_HASCOMPONENT),
        UA_QUALIFIEDNAME(ns, "Pressure"),
        UA_NODEID_NUMERIC(0, UA_NS0ID_BASEDATAVARIABLETYPE),
        pressure_attr, NULL, NULL);
    if(rc != UA_STATUSCODE_GOOD) {
        fprintf(stderr, "addVariableNode(Demo.Pressure) failed: %s\n",
                UA_StatusCode_name(rc));
        UA_Server_delete(server);
        return EXIT_FAILURE;
    }

    UA_Double humidity = 45.0;
    UA_VariableAttributes humidity_attr = UA_VariableAttributes_default;
    UA_Variant_setScalar(&humidity_attr.value, &humidity,
                         &UA_TYPES[UA_TYPES_DOUBLE]);
    humidity_attr.displayName = UA_LOCALIZEDTEXT("en-US", "Humidity");
    humidity_attr.dataType = UA_TYPES[UA_TYPES_DOUBLE].typeId;
    humidity_attr.valueRank = UA_VALUERANK_SCALAR;
    humidity_attr.accessLevel = UA_ACCESSLEVELMASK_READ;
    rc = UA_Server_addVariableNode(
        server, UA_NODEID_STRING(ns, "Demo.Humidity"),
        UA_NODEID_STRING(ns, "Demo"),
        UA_NODEID_NUMERIC(0, UA_NS0ID_HASCOMPONENT),
        UA_QUALIFIEDNAME(ns, "Humidity"),
        UA_NODEID_NUMERIC(0, UA_NS0ID_BASEDATAVARIABLETYPE),
        humidity_attr, NULL, NULL);
    if(rc != UA_STATUSCODE_GOOD) {
        fprintf(stderr, "addVariableNode(Demo.Humidity) failed: %s\n",
                UA_StatusCode_name(rc));
        UA_Server_delete(server);
        return EXIT_FAILURE;
    }

    /* Paging fixture: 20 references under ns=<ns>;s=Paging (4 groups x 5
     * variables), so Browse with requestedMaxReferencesPerNode=5 yields four
     * pages with distinct continuation points. */
    UA_ObjectAttributes paging_attr = UA_ObjectAttributes_default;
    paging_attr.displayName = UA_LOCALIZEDTEXT("en-US", "Paging");
    rc = UA_Server_addObjectNode(server,
                                 UA_NODEID_STRING(ns, "Paging"),
                                 UA_NODEID_NUMERIC(0, UA_NS0ID_OBJECTSFOLDER),
                                 UA_NODEID_NUMERIC(0, UA_NS0ID_ORGANIZES),
                                 UA_QUALIFIEDNAME(ns, "Paging"),
                                 UA_NODEID_NUMERIC(0, UA_NS0ID_BASEOBJECTTYPE),
                                 paging_attr, NULL, NULL);
    if(rc != UA_STATUSCODE_GOOD) {
        fprintf(stderr, "addObjectNode(Paging) failed: %s\n",
                UA_StatusCode_name(rc));
        UA_Server_delete(server);
        return EXIT_FAILURE;
    }
    for(int group = 1; group <= 4; ++group) {
        for(int item = 1; item <= 5; ++item) {
            char node_id[48];
            char display_name[32];
            snprintf(node_id, sizeof(node_id), "Paging.Group%d.Item%d", group,
                     item);
            snprintf(display_name, sizeof(display_name), "Group%d.Item%d", group,
                     item);
            UA_Double value = (UA_Double)((group - 1) * 5 + item);
            UA_VariableAttributes item_attr = UA_VariableAttributes_default;
            UA_Variant_setScalar(&item_attr.value, &value,
                                 &UA_TYPES[UA_TYPES_DOUBLE]);
            item_attr.displayName =
                UA_LOCALIZEDTEXT("en-US", display_name);
            item_attr.dataType = UA_TYPES[UA_TYPES_DOUBLE].typeId;
            item_attr.valueRank = UA_VALUERANK_SCALAR;
            item_attr.accessLevel = UA_ACCESSLEVELMASK_READ;
            rc = UA_Server_addVariableNode(
                server, UA_NODEID_STRING(ns, node_id),
                UA_NODEID_STRING(ns, "Paging"),
                UA_NODEID_NUMERIC(0, UA_NS0ID_HASCOMPONENT),
                UA_QUALIFIEDNAME(ns, display_name),
                UA_NODEID_NUMERIC(0, UA_NS0ID_BASEDATAVARIABLETYPE),
                item_attr, NULL, NULL);
            if(rc != UA_STATUSCODE_GOOD) {
                fprintf(stderr, "addVariableNode(%s) failed: %s\n", node_id,
                        UA_StatusCode_name(rc));
                UA_Server_delete(server);
                return EXIT_FAILURE;
            }
        }
    }

    printf("open62541 oracle ready: opc.tcp://127.0.0.1:4842 "
           "node=ns=%u;s=Demo.Temperature value=23.5 "
           "pressure=ns=%u;s=Demo.Pressure value=101.3 "
           "humidity=ns=%u;s=Demo.Humidity value=45.0 "
           "paging=ns=%u;s=Paging refs=20\n",
           (unsigned)ns, (unsigned)ns, (unsigned)ns, (unsigned)ns);
    fflush(stdout);

    rc = UA_Server_run(server, &running);
    UA_Server_delete(server);
    return rc == UA_STATUSCODE_GOOD ? EXIT_SUCCESS : EXIT_FAILURE;
}