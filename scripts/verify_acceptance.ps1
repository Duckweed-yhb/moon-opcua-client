# scripts/verify_acceptance.ps1 - local acceptance verification for December.
#
# Usage (from repository root, Windows PowerShell 5.1 or PowerShell 7):
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify_acceptance.ps1
#
# This script is offline/credential-free: it runs local git/moon commands plus
# `moon search` as required by the acceptance checklist. It never reads tokens,
# writes credentials, or prints environment secrets.
#
# Constant table: every expected value and its source.
# Charter = MoonBit Hackathon Charter, stage 3 acceptance items 1..9
# (赛事规则与评审/章程/MoonBit 黑客松大赛章程.txt lines 113..121) and
# submission item 8 (lines 71..78).
$EXPECTED_COMMIT_COUNT = 159          # Source: charter stage-3 item 2 + docs/ACCEPTANCE.md section 1 row 2 (git rev-list --count HEAD, after A commit)
$EXPECTED_TAG_NAME = 'v0.9.0'         # Source: CHANGELOG.md newest [0.9.0] + docs/ROADMAP.md release row + docs/ACCEPTANCE.md section 3
$EXPECTED_RELEASE_COMMIT = '8f393f95ec11d5886e077debbc697beecd1fdc1a' # Source: tag v0.9.0 dereference (release commit) in docs/ACCEPTANCE.md section 3
$EXPECTED_VERSION = '0.9.0'           # Source: moon.mod version + CHANGELOG.md [0.9.0] + CONFORMANCE.md current version + README.md/README_EN.md/DELIVERY.md anchors
$EXPECTED_MODULE = 'Duckweed/moon-opcua-client' # Source: moon.mod name + README.md install anchor + docs/ACCEPTANCE.md row 8
$EXPECTED_TEST_NATIVE = 242           # Source: charter stage-3 item 7 + docs/ACCEPTANCE.md section 1 row 7 + README.md development section (native)
$EXPECTED_TEST_JS = 238               # Source: charter stage-3 item 7 + docs/ACCEPTANCE.md section 1 row 7 + README_EN.md development section (js)
$EXPECTED_TEST_WASM = 238             # Source: charter stage-3 item 7 + docs/ACCEPTANCE.md section 1 row 7 + README_EN.md development section (wasm)
$EXPECTED_TEST_WASM_GC = 238          # Source: charter stage-3 item 7 + docs/ACCEPTANCE.md section 1 row 7 + README_EN.md development section (wasm-gc)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$script:Rows = New-Object System.Collections.ArrayList

function Invoke-Tool {
    param(
        [string]$Exe,
        [string[]]$Arguments
    )
    $oldEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $raw = & $Exe @Arguments 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $oldEap
    $lines = @()
    if ($null -ne $raw) {
        foreach ($line in $raw) {
            $lines += $line.ToString()
        }
    }
    return [pscustomobject]@{
        Code = $code
        Output = ($lines -join "`n")
    }
}

function One-Line {
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    $s = $Text.Trim()
    $s = [regex]::Replace($s, "\r?\n", ' | ')
    if ($s.Length -gt 160) { $s = $s.Substring(0, 157) + '...' }
    return $s
}

function Add-Row {
    param(
        [bool]$Ok,
        [string]$Item,
        [string]$Actual,
        [string]$Expected,
        [string]$Command
    )
    $status = if ($Ok) { 'PASS' } else { 'FAIL' }
    $row = [pscustomobject]@{
        Ok = $Ok
        Status = $status
        Item = $Item
        Actual = (One-Line $Actual)
        Expected = (One-Line $Expected)
        Command = $Command
    }
    [void]$script:Rows.Add($row)
    return $row
}

function Format-Row {
    param($Row)
    return ('{0} | {1} | {2} | {3} | {4}' -f $Row.Status, $Row.Item, $Row.Actual, $Row.Expected, $Row.Command)
}

Push-Location $Root
try {
    # moon test --target js invokes node; add common local Node locations only when node is missing.
    if ($null -eq (Get-Command node -ErrorAction SilentlyContinue)) {
        foreach ($candidate in @('C:\Users\yhb\scoop\apps\nodejs\current', 'C:\Program Files\nodejs')) {
            if (Test-Path (Join-Path $candidate 'node.exe')) {
                $env:PATH = $candidate + ';' + $env:PATH
                break
            }
        }
    }

    # 1. Clean worktree.
    $r = Invoke-Tool 'git' @('status', '--porcelain')
    $clean = ($r.Code -eq 0) -and ($r.Output.Trim().Length -eq 0)
    [void](Add-Row $clean 'worktree clean' ($(if ($clean) { 'empty' } else { $r.Output })) 'empty git status --porcelain' 'git status --porcelain')

    # 2. Commit count.
    $r = Invoke-Tool 'git' @('rev-list', '--count', 'HEAD')
    $countText = $r.Output.Trim()
    $countOk = ($r.Code -eq 0) -and ($countText -eq [string]$EXPECTED_COMMIT_COUNT)
    [void](Add-Row $countOk 'commit count' $countText ([string]$EXPECTED_COMMIT_COUNT) 'git rev-list --count HEAD')

    # 3. Tag dereference vs HEAD (docs/script-only commit after release is allowed and reported).
    $tagDeref = Invoke-Tool 'git' @('rev-parse', ($EXPECTED_TAG_NAME + '^{}'))
    $head = Invoke-Tool 'git' @('rev-parse', 'HEAD')
    $tagSha = $tagDeref.Output.Trim()
    $headSha = $head.Output.Trim()
    $tagOk = ($tagDeref.Code -eq 0) -and ($tagSha -eq $EXPECTED_RELEASE_COMMIT)
    $relation = 'UNKNOWN'
    $relationOk = $false
    if ($tagOk) {
        if ($headSha -eq $tagSha) {
            $relation = 'HEAD == tag'
            $relationOk = $true
        } else {
            $anc = Invoke-Tool 'git' @('merge-base', '--is-ancestor', $tagSha, 'HEAD')
            $names = Invoke-Tool 'git' @('diff', '--name-only', ($tagSha + '..HEAD'))
            $paths = @()
            if ($names.Output.Trim().Length -gt 0) {
                $paths = $names.Output.Trim() -split "`n"
            }
            $onlyDocs = $true
            foreach ($p in $paths) {
                $trimmed = $p.Trim()
                if ($trimmed.Length -eq 0) { continue }
                if ($trimmed -notmatch '^(docs/|scripts/verify_acceptance\.ps1$)') {
                    $onlyDocs = $false
                }
            }
            if (($anc.Code -eq 0) -and ($paths.Count -gt 0) -and $onlyDocs) {
                $relation = 'HEAD ahead of tag by docs/scripts-only commit(s)'
                $relationOk = $true
            } else {
                $relation = 'HEAD differs from tag outside docs/scripts'
            }
        }
    }
    $tagRowOk = $tagOk -and $relationOk
    [void](Add-Row $tagRowOk 'tag deref == HEAD' ($tagSha + '; ' + $relation) ($EXPECTED_TAG_NAME + ' -> ' + $EXPECTED_RELEASE_COMMIT + '; HEAD == tag or docs/scripts-only ahead') ('git rev-parse ' + $EXPECTED_TAG_NAME + '^{}; git rev-parse HEAD; git diff --name-only tag..HEAD'))

    # 4. moon fmt --check.
    $r = Invoke-Tool 'moon' @('fmt', '--check')
    $fmtOk = ($r.Code -eq 0)
    [void](Add-Row $fmtOk 'moon fmt --check' ('exit ' + $r.Code + '; ' + (One-Line $r.Output)) 'exit 0' 'moon fmt --check')

    # 5. Four targets: moon check --deny-warn.
    foreach ($target in @('native', 'js', 'wasm', 'wasm-gc')) {
        $r = Invoke-Tool 'moon' @('check', '--target', $target, '--deny-warn')
        $ok = ($r.Code -eq 0)
        [void](Add-Row $ok ('moon check --target ' + $target + ' --deny-warn') ('exit ' + $r.Code) 'exit 0' ('moon check --target ' + $target + ' --deny-warn'))
    }

    # 6. Four targets: moon test, parse actual counts from output.
    $testExpectations = [ordered]@{
        'native' = $EXPECTED_TEST_NATIVE
        'js' = $EXPECTED_TEST_JS
        'wasm' = $EXPECTED_TEST_WASM
        'wasm-gc' = $EXPECTED_TEST_WASM_GC
    }
    foreach ($target in $testExpectations.Keys) {
        $expected = [int]$testExpectations[$target]
        $r = Invoke-Tool 'moon' @('test', '--target', $target)
        $m = [regex]::Match($r.Output, 'Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)')
        $actual = 'no Total tests line'
        $ok = $false
        if ($m.Success) {
            $total = [int]$m.Groups[1].Value
            $passed = [int]$m.Groups[2].Value
            $failed = [int]$m.Groups[3].Value
            $actual = ('Total tests: ' + $total + ', passed: ' + $passed + ', failed: ' + $failed + ' | exit ' + $r.Code)
            $ok = ($r.Code -eq 0) -and ($total -eq $expected) -and ($passed -eq $expected) -and ($failed -eq 0)
        } else {
            $actual = ('exit ' + $r.Code + '; ' + (One-Line $r.Output))
        }
        [void](Add-Row $ok ('moon test --target ' + $target + ' count') $actual ('total=' + $expected + ' passed=' + $expected + ' failed=0') ('moon test --target ' + $target))
    }

    # 7. scripts/check-release.ps1.
    $checkRelease = Join-Path $Root 'scripts\check-release.ps1'
    $r = Invoke-Tool 'powershell.exe' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $checkRelease)
    $expectedReleaseLine = 'release consistency OK: ' + $EXPECTED_MODULE + '@' + $EXPECTED_VERSION
    $releaseOk = ($r.Code -eq 0) -and ($r.Output -match [regex]::Escape($expectedReleaseLine))
    [void](Add-Row $releaseOk 'scripts/check-release.ps1' ('exit ' + $r.Code + '; ' + (One-Line $r.Output)) ('exit 0 and ' + $expectedReleaseLine) 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\check-release.ps1')

    # 8. moon search version line equals moon.mod version.
    $modText = Get-Content -LiteralPath (Join-Path $Root 'moon.mod') -Raw -Encoding UTF8
    $modMatch = [regex]::Match($modText, '(?m)^\s*version\s*=\s*"([^"]+)"')
    $modVersion = ''
    if ($modMatch.Success) { $modVersion = $modMatch.Groups[1].Value }
    $r = Invoke-Tool 'moon' @('search', $EXPECTED_MODULE, '--limit', '1')
    $searchMatch = [regex]::Match($r.Output, '(?m)^' + [regex]::Escape($EXPECTED_MODULE) + '@([0-9]+\.[0-9]+\.[0-9]+)')
    $searchVersion = ''
    if ($searchMatch.Success) { $searchVersion = $searchMatch.Groups[1].Value }
    $searchLine = ''
    if ($searchMatch.Success) { $searchLine = $searchMatch.Value }
    $searchOk = ($r.Code -eq 0) -and ($modVersion -eq $EXPECTED_VERSION) -and ($searchVersion -eq $modVersion)
    [void](Add-Row $searchOk 'moon search version == moon.mod version' ($searchLine + ' | moon.mod=' + $modVersion + ' | exit ' + $r.Code) ($EXPECTED_MODULE + '@' + $modVersion) ('moon search ' + $EXPECTED_MODULE + ' --limit 1'))

} finally {
    Pop-Location
}

Write-Output 'STATUS | ITEM | ACTUAL | EXPECTED | COMMAND'
$failures = @()
foreach ($row in $script:Rows) {
    Write-Output (Format-Row $row)
    if (-not $row.Ok) { $failures += $row }
}
if ($failures.Count -gt 0) {
    Write-Output ''
    Write-Output 'FAILED ITEMS (item / actual / expected / rerun command):'
    foreach ($row in $failures) {
        Write-Output (($row.Item + ' / ' + $row.Actual + ' / ' + $row.Expected + ' / ' + $row.Command))
    }
    Write-Output ('RESULT: FAIL (' + $failures.Count + ' failed, ' + $script:Rows.Count + ' total)')
    exit 1
}
Write-Output ('RESULT: PASS (' + $script:Rows.Count + ' checks)')
exit 0
