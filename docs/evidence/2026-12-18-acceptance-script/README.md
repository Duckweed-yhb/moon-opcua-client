# verify_acceptance.ps1 rerun evidence (2026-12-18)

Date: 2026-12-18

Repository root: `E:\future\yhb\03-竞赛\MoonBit-Hackathon\2026-12\moon-opcua-client`

Purpose: one real run of the December acceptance checklist through
`scripts/verify_acceptance.ps1`, covering commit count, tag dereference,
clean worktree, `moon fmt --check`, four-target `moon check --deny-warn`,
four-target `moon test` parsed counts, `scripts/check-release.ps1`, and the
`moon search` version line against `moon.mod`.

## Command

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify_acceptance.ps1
```

## Files

- `verify_acceptance.log`: complete stdout of the successful run (exit code 0).
  No tokens, credentials, or environment secrets are recorded.

The expected values live as a commented constant table at the top of
`scripts/verify_acceptance.ps1`.
