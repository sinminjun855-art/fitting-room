# GitHub Actions에서 최신 unsigned IPA 아티팩트를 받아 Downloads에 푼다.
# 사용: powershell -ExecutionPolicy Bypass -File ios/scripts/download-latest-ipa.ps1
param(
  [string]$Repo = ""
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
  throw "gh CLI가 없습니다. winget install GitHub.cli 후 PATH를 새로 여세요."
}

if (-not $Repo) {
  $Repo = (gh repo view --json nameWithOwner -q .nameWithOwner)
}

Write-Host "Repo: $Repo"
$runId = gh run list --repo $Repo --workflow "build-ios-ipa.yml" --limit 1 --json databaseId,conclusion,status -q ".[0].databaseId"
if (-not $runId) { throw "아직 Actions run이 없습니다. GitHub Actions에서 워크플로를 실행하세요." }

Write-Host "Run ID: $runId — 아티팩트 다운로드 중..."
$dest = Join-Path $env:USERPROFILE "Downloads\FittingRoom-ipa"
New-Item -ItemType Directory -Force -Path $dest | Out-Null
Push-Location $dest
try {
  Remove-Item -Recurse -Force .\FittingRoom-unsigned-ipa -ErrorAction SilentlyContinue
  gh run download $runId --repo $Repo --name FittingRoom-unsigned-ipa
  Get-ChildItem -Recurse -Filter *.ipa | ForEach-Object { Write-Host "IPA: $($_.FullName)" }
} finally {
  Pop-Location
}

Write-Host ""
Write-Host "다음: Sideloadly에 위 IPA를 넣고 무료 Apple ID로 Start."
Write-Host "가이드: ios/README.md"
