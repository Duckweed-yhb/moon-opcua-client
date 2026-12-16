# BrowseNext multi-page paging evidence (2026-12-16)

Date: 2026-12-16

## Oracle fixture

`scripts/open62541/demo_server.c` adds the `Paging` object
(`ns=2;s=Paging`) with 20 child variable references (4 groups x 5 variables:
`Group1.Item1` .. `Group4.Item5`) to the existing minimal open62541 v1.3.19
oracle. The oracle keeps SecurityPolicy None + anonymous on port 4842.

`examples/live_browse_next` browses `Paging` with
`requestedMaxReferencesPerNode=5`, follows every continuation point with
`BrowseNext` until it clears, and compares the paged set with a single full
Browse (`requestedMaxReferencesPerNode=0`) keyed by
`NodeId + ReferenceType`.

## Assertions

- page count >= 4 and accumulated references == 20;
- every non-final page returns a non-empty, distinct continuation point;
- the final page returns an empty/null continuation point;
- the paged reference set equals the single-page full result set
  (NodeId + ReferenceType keys).

## Fixture boundary

This is a **real open62541 server**, not a UA-TCP stub. The open62541 oracle
natively implements Browse/BrowseNext continuation points; no paging behavior
is simulated by a stub. The asyncua paged view used by other examples is a
controlled tool-forced fixture, so `CONFORMANCE.md` §4.5 BrowseNext is recorded
as **Partial**; expired/invalid cursors remain covered by unit tests and stub
scenarios only (not reproduced on a real server).

## CI

The `open62541 third-implementation cross-check` job runs
`moon run examples/live_browse_next --target native 127.0.0.1 4842` in the
`BrowseNext multi-page paging against open62541` step and uploads
`/tmp/live-browse-next.log` and `/tmp/open62541-paging.log` in artifact
`open62541-crosscheck-log`.

Local unit-test/gate outputs are recorded in this directory.
