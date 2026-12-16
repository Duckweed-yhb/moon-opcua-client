# Acceptance rerun before final review

Date: 2026-12-17

Repository root: `E:\future\yhb\03-竞赛\MoonBit-Hackathon\2026-12\moon-opcua-client`

Purpose: rerun every evidence item referenced by `docs/ACCEPTANCE.md` against the
clean working tree at HEAD `bea145a604defb1f433a15825340ee05346783b0`, and record
the exact commands and outputs. No tokens or other credentials are stored here.

## Commands (copy-run from the repository root)

```bash
git rev-list --count HEAD
git rev-parse HEAD
git rev-parse v0.8.0^{}
git show-ref --tags v0.8.0
git status --short
moon fmt --check
moon check --target native --deny-warn
moon check --target js --deny-warn
moon check --target wasm --deny-warn
moon check --target wasm-gc --deny-warn
moon test --target native
moon test --target js
moon test --target wasm
moon test --target wasm-gc
moon search Duckweed/moon-opcua-client --limit 1
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "[Console]::OutputEncoding=[System.Text.Encoding]::UTF8; & '.\scripts\check-release.ps1'; exit $LASTEXITCODE"
```

## Files

- `01-repo.log`: commit count (**156**), HEAD, tag `v0.8.0` dereference
  (`a2d88a7534039b1da0bd8caaec11b2be28a47bd1`), status (clean), recent commits.
- `02-gates.log`: `moon fmt --check`, four `moon check --deny-warn` targets, four
  `moon test` targets (native 226/226, js/wasm/wasm-gc 222/222, failures 0) and
  `scripts/check-release.ps1` — every command exit 0.
- `03-registry.log`: actual `moon search Duckweed/moon-opcua-client --limit 1`
  output line (`Duckweed/moon-opcua-client@0.8.0 (97 downloads)` as measured on
  2026-12-17).
- `04-ci.log`: GitHub Actions API results for run `#86` at release commit
  `a2d88a7` and run `#87` at current HEAD `bea145a`; all five jobs successful in
  both runs (see file for exact job names and conclusions).
