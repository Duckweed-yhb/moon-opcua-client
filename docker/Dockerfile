# syntax=docker/dockerfile:1
#
# open62541 oracle server for the moon-opcua-client third-implementation
# cross-check. This image is built and started on demand only.
#
# Source pinned to open62541 tag v1.3.19 (MPL-2.0):
#   https://github.com/open62541/open62541/releases/tag/v1.3.19
#
# Status: this image has NOT been built or executed on the author's machine.
# The local toolchain has no docker, no cmake, and no MSVC `cl`; see
# scripts/open62541/README.md. This setup is NOT a passed interoperability
# test, and the project does not claim to have run the OPC Foundation CTT.

FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        build-essential cmake git ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /src
RUN git clone --depth 1 --branch v1.3.19 https://github.com/open62541/open62541.git

WORKDIR /src/open62541

# The bundled server example listens on its compiled default port (4840). Pin
# it to 4842 so the oracle never clashes with the local asyncua (4840) and
# node-opcua (4841) servers. Encryption is disabled: this client only
# exercises SecurityPolicy None with an anonymous identity token.
RUN sed -i 's/4840/4842/g' examples/server/server.c \
    && cmake -Bbuild \
        -DCMAKE_BUILD_TYPE=RelWithDebInfo \
        -DBUILD_EXAMPLES=ON \
        -DUA_ENABLE_ENCRYPTION=OFF \
        -DUA_NAMESPACE_ZERO=REDUCED \
    && cmake --build build -j"$(nproc)"

EXPOSE 4842

# Resolve the bundled example server after the build; the exact output
# directory depends on the open62541 CMake layout. Confirm the chosen binary on
# the first successful build (it should listen on opc.tcp://127.0.0.1:4842).
ENTRYPOINT ["/bin/sh", "-c", "set -e; bin=$(find /src/open62541/build -type f -perm -u+x \\( -name 'server' -o -name 'ua-server' \\) | head -n1); test -n \"$bin\"; echo \"open62541 example server: $bin\"; exec \"$bin\""]
