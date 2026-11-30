# 1) GitHub Actions workflow 권한 부여 2) 워크플로 푸시 3) IPA 빌드 4) 다운로드
# 실행: powershell -ExecutionPolicy Bypass -File ios/scripts/enable-ci-and-build.ps1
$ErrorActionPreference = "Stop"
$env:Path = [System.Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path","User")

Write-Host "=== 1/4 GitHub workflow 권한 (브라우저에서 Continue) ===" -ForegroundColor Cyan
gh auth refresh -h github.com -s workflow -s repo
if ($LASTEXITCODE -ne 0) { throw "gh auth refresh 실패" }

Set-Location (Resolve-Path (Join-Path $PSScriptRoot "..\.."))

Write-Host "=== 2/4 워크플로 커밋·푸시 ===" -ForegroundColor Cyan
git add .github/workflows/build-ios-ipa.yml
git status --short
git commit -m "Add unsigned iOS IPA GitHub Actions workflow." 2>$null
$token = gh auth token
git remote set-url origin "https://x-access-token:${token}@github.com/sinminjun855-art/fitting-room.git"
git push origin main
git remote set-url origin "https://github.com/sinminjun855-art/fitting-room.git"

Write-Host "=== 3/4 Actions 빌드 시작·대기 ===" -ForegroundColor Cyan
gh workflow run "build-ios-ipa.yml" --ref main
Start-Sleep -Seconds 5
$runId = $null
for ($i = 0; $i -lt 60; $i++) {
  $run = gh run list --workflow "build-ios-ipa.yml" --limit 1 --json databaseId,status,conclusion | ConvertFrom-Json
  $runId = $run[0].databaseId
  $status = $run[0].status
  Write-Host "run $runId status=$status"
  if ($status -eq "completed") { break }
  Start-Sleep -Seconds 20
}

$conclusion = (gh run view $runId --json conclusion -q .conclusion)
Write-Host "conclusion=$conclusion"
if ($conclusion -ne "success") {
  gh run view $runId --log-failed
  throw "빌드 실패. 로그를 확인하세요."
}

Write-Host "=== 4/4 IPA 다운로드 ===" -ForegroundColor Cyan
$dest = Join-Path $env:USERPROFILE "Downloads\FittingRoom-ipa"
New-Item -ItemType Directory -Force -Path $dest | Out-Null
Push-Location $dest
Remove-Item -Recurse -Force .\FittingRoom-unsigned-ipa -ErrorAction SilentlyContinue
gh run download $runId --name FittingRoom-unsigned-ipa
Pop-Location
Get-ChildItem -Path $dest -Recurse -Filter *.ipa | ForEach-Object {
  Write-Host "IPA ready: $($_.FullName)" -ForegroundColor Green
}

Write-Host ""
Write-Host "다음: Sideloadly에 IPA를 넣고 무료 Apple ID로 Start." -ForegroundColor Yellow
Write-Host "설치 파일: $env:USERPROFILE\Downloads\FittingRoom-tools\SideloadlySetup.exe"
Write-Host "가이드: ios/README.md"
