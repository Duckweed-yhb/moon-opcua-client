# Build and start the open62541 oracle server on opc.tcp://127.0.0.1:4842.
#
# Pre-flight: docker is required to build and run the image. cmake and an MSVC
# `cl` are only needed for a native (non-Docker) local build; this script goes
# through the Docker build path. A missing tool is reported as "not executed"
# instead of failing silently. The open62541 chain has NOT been run on this
# machine; this script produces no passed interoperability evidence by itself.

$ErrorActionPreference = "Stop"

function Test-Command([string]$Name) {
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

$missing = @()
if (-not (Test-Command "docker")) { $missing += "docker" }

if ($missing.Count -gt 0) {
    Write-Host "open62541 交叉验证未执行：本机缺少 $($missing -join '、')。"
    Write-Host "本机同时未检测到 cmake 与 MSVC cl；脚本与 Dockerfile 已就绪，待工具链具备后"
    Write-Host "按 scripts/open62541/README.md 复跑。当前不构成任何已通过的互操作证据。"
    exit 2
}

# Informational only: a native local build would need these; the in-image
# Docker build does not depend on the host having them.
foreach ($tool in @("cmake", "cl")) {
    if (-not (Test-Command $tool)) {
        Write-Host "提示：未检测到 $tool（仅本机原生构建需要；镜像内构建不依赖本机 $tool）。"
    }
}

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot "..\..")
Push-Location $repoRoot
try {
    docker compose -f docker/docker-compose.yml up --build
}
finally {
    Pop-Location
}
