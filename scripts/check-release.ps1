# scripts/check-release.ps1 — 发布一致性检查（CI 里跑，本地也能手跑）。
#
# 起因：本仓有多处各自写着「当前版本」——moon.mod 的 version、CHANGELOG 的第一段
# 正式版本标题、中英 README 的 `moon add ...@x.y.z`、DELIVERY.md 的安装命令与版本
# 声明、CONFORMANCE.md 开头的符合性基线版本。发布时漏改任何一处都不会报错，编译
# 和测试照样全绿，只是文档慢慢变成谎话。评审看到的恰好就是这些文档。
#
# 本仓此前没有这个脚本，是四个参赛仓里唯一的空缺；规则与 moon-mqtt、
# moon-power-flow 的 scripts/check-release.ps1 对齐，另加两条本仓特有的检查。
#
# 用法（仓库根目录）：
#   pwsh scripts/check-release.ps1
#
# 检查项：
#   1. moon.mod 有 name 与 version，且 version 是 x.y.z；
#   2. CHANGELOG 最新正式版本段标题 == moon.mod 的 version（漏改 [Unreleased] 会报）；
#   3. CHANGELOG 没有重复版本段；
#   4. README.md（必需）与英文 README（README_EN.md / README.en.md，存在才查）里
#      所有 `<模块名>@x.y.z` 与 `Latest x.y.z` 都等于当前版本；
#   5. DELIVERY.md 里所有 `<模块名>@x.y.z`，以及「仓库当前版本为 `x.y.z`」声明；
#   6. CONFORMANCE.md 开头「当前版本（`x.y.z`）」的符合性基线版本。
#
# 刻意不做的事：不扫描全文里所有形如 x.y.z 的字面量。CONFORMANCE.md 里的
# asyncua `1.1.8`、npm `10.9.8` 是第三方工具版本，PROVENANCE.md 里的 `0.3.0`
# 是上游 moonua 的版本，CHANGELOG 与 README 里还有故意保留的历史版本对照。
# 这些都不是本仓的当前版本，一律按锚点匹配，不做无差别替换式校验。

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$modPath = Join-Path $root 'moon.mod'
$clPath = Join-Path $root 'CHANGELOG.md'
$readmePath = Join-Path $root 'README.md'
$deliveryPath = Join-Path $root 'DELIVERY.md'
$conformancePath = Join-Path $root 'CONFORMANCE.md'

foreach ($p in @($modPath, $clPath, $readmePath, $deliveryPath, $conformancePath)) {
  if (-not (Test-Path -LiteralPath $p)) { throw ('missing file: ' + $p) }
}

$mod = Get-Content -LiteralPath $modPath -Raw -Encoding UTF8
$nameMatch = [regex]::Match($mod, '(?m)^\s*name\s*=\s*"([^"]+)"')
if (-not $nameMatch.Success) { throw 'moon.mod: no name field' }
$moduleName = $nameMatch.Groups[1].Value

$verMatch = [regex]::Match($mod, '(?m)^\s*version\s*=\s*"([^"]+)"')
if (-not $verMatch.Success) { throw 'moon.mod: no version field' }
$version = $verMatch.Groups[1].Value
if ($version -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$') {
  throw ('moon.mod: version is not x.y.z: ' + $version)
}

$cl = Get-Content -LiteralPath $clPath -Raw -Encoding UTF8
$heads = @()
foreach ($m in [regex]::Matches($cl, '(?m)^##\s+\[([0-9]+\.[0-9]+\.[0-9]+)\]')) {
  $heads += $m.Groups[1].Value
}
if ($heads.Count -eq 0) {
  throw 'CHANGELOG.md: no "[x.y.z] - date" section (entries stuck under [Unreleased]?)'
}
if ($heads[0] -ne $version) {
  throw ('CHANGELOG newest section is ' + $heads[0] + ' but moon.mod says ' + $version +
    ' (forgot to rename [Unreleased] after release?)')
}
$dup = @($heads | Group-Object | Where-Object { $_.Count -gt 1 })
if ($dup.Count -gt 0) {
  throw ('CHANGELOG has duplicate version sections: ' +
    ((@($dup | ForEach-Object { $_.Name })) -join ', '))
}

$problems = @()
$checked = @()
$escaped = [regex]::Escape($moduleName)
$modPattern = '{0}@([0-9]+\.[0-9]+\.[0-9]+)' -f $escaped

# 模块名锚点：只认本仓自己的 `Duckweed/moon-opcua-client@x.y.z`，
# 不会误伤 `oilleelssq-wq/moonua@0.3.0` 这类上游依赖版本。
foreach ($doc in @(
    @{ path = $readmePath; name = 'README.md' },
    @{ path = (Join-Path $root 'README_EN.md'); name = 'README_EN.md' },
    @{ path = (Join-Path $root 'README.en.md'); name = 'README.en.md' },
    @{ path = $deliveryPath; name = 'DELIVERY.md' }
  )) {
  if (-not (Test-Path -LiteralPath $doc.path)) { continue }
  $text = Get-Content -LiteralPath $doc.path -Raw -Encoding UTF8
  $checked += $doc.name

  foreach ($m in [regex]::Matches($text, $modPattern)) {
    if ($m.Groups[1].Value -ne $version) {
      $problems += ($doc.name + ' references ' + $moduleName + '@' + $m.Groups[1].Value +
        ', current version is ' + $version)
    }
  }
  foreach ($m in [regex]::Matches($text, 'Latest\s+([0-9]+\.[0-9]+\.[0-9]+)')) {
    if ($m.Groups[1].Value -ne $version) {
      $problems += ($doc.name + ' says Latest ' + $m.Groups[1].Value +
        ', current version is ' + $version)
    }
  }
}

# DELIVERY.md 的版本声明句。
$delivery = Get-Content -LiteralPath $deliveryPath -Raw -Encoding UTF8
$dm = [regex]::Match($delivery, '仓库当前版本为\s*`([0-9]+\.[0-9]+\.[0-9]+)`')
if (-not $dm.Success) {
  $problems += 'DELIVERY.md: no "仓库当前版本为 `x.y.z`" declaration'
} elseif ($dm.Groups[1].Value -ne $version) {
  $problems += ('DELIVERY.md declares current version ' + $dm.Groups[1].Value +
    ', moon.mod says ' + $version)
}

# CONFORMANCE.md 的符合性基线版本。这一处最要紧：符合性终点声明的是哪个版本，
# 决定了评审拿哪份能力矩阵去对照发布包。
$conf = Get-Content -LiteralPath $conformancePath -Raw -Encoding UTF8
$cm = [regex]::Match($conf, '当前版本（`([0-9]+\.[0-9]+\.[0-9]+)`）')
if (-not $cm.Success) {
  $problems += 'CONFORMANCE.md: no "当前版本（`x.y.z`）" baseline declaration'
} elseif ($cm.Groups[1].Value -ne $version) {
  $problems += ('CONFORMANCE.md baseline is ' + $cm.Groups[1].Value +
    ', moon.mod says ' + $version)
}

if ($problems.Count -gt 0) {
  throw ('release metadata mismatch:' + [Environment]::NewLine + '  - ' +
    ($problems -join ([Environment]::NewLine + '  - ')))
}

Write-Output ('release consistency OK: ' + $moduleName + '@' + $version +
  ' [' + ($checked -join ', ') + ', CONFORMANCE.md]')