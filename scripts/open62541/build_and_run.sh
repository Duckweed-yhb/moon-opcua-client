#!/usr/bin/env bash
# Build (and optionally run) the pinned open62541 third-implementation oracle.
#
# Same code path for CI and for a local machine that has git / cmake / gcc, so
# the published evidence and a local re-run cannot drift apart. The Docker
# route in docker/ stays available for machines without a C toolchain.
#
#   bash scripts/open62541/build_and_run.sh            # build, then run on 4842
#   OPEN62541_BUILD_ONLY=1 bash scripts/open62541/build_and_run.sh
#
# Upstream is pinned to open62541 v1.3.19 (MPL-2.0). Only this repository's own
# demo_server.c is compiled against it; no upstream source is vendored.
set -euo pipefail

TAG="v1.3.19"
WORK="${OPEN62541_WORK:-/tmp/open62541-oracle}"
SRC="$WORK/open62541"
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

for tool in git cmake gcc; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "missing tool: $tool (use the docker/ route instead)" >&2
    exit 2
  }
done

mkdir -p "$WORK"
if [ ! -d "$SRC/.git" ]; then
  # UA_NAMESPACE_ZERO=FULL needs deps/ua-nodeset, which is a git submodule.
  # A plain --depth 1 clone leaves it empty and CMake configure aborts with
  # "Opc.Ua.NodeSet2.xml not found".
  git clone --depth 1 --branch "$TAG" --recurse-submodules --shallow-submodules \
    https://github.com/open62541/open62541.git "$SRC"
fi

# Amalgamation gives one header/source pair, so the oracle needs no include
# path gymnastics across the open62541 CMake layout.
if [ ! -f "$SRC/build/open62541.c" ]; then
  cmake -S "$SRC" -B "$SRC/build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DUA_ENABLE_AMALGAMATION=ON \
    -DUA_ENABLE_ENCRYPTION=OFF \
    -DUA_NAMESPACE_ZERO=FULL \
    -DUA_BUILD_EXAMPLES=OFF
  cmake --build "$SRC/build" -j"$(nproc)"
fi

gcc -O2 -o "$WORK/oracle" \
  "$REPO/scripts/open62541/demo_server.c" \
  "$SRC/build/open62541.c" \
  -I"$SRC/build" -lpthread

echo "open62541 oracle built: $WORK/oracle (upstream $TAG)"

if [ "${OPEN62541_BUILD_ONLY:-0}" = "1" ]; then
  exit 0
fi

exec "$WORK/oracle"