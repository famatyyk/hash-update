<#
 .SYNOPSIS
    Hash.Update - Apply E2E test. Dowodzi rollback (zly hash) i apply (dobry hash).
    Uzywa lokalnego zrodla (SourceUrl = sciezka), bez serwera HTTP.
    Exit 0 = oba scenariusze przechodza.
#>
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$stage = Join-Path $here '_staging'
$null = New-Item -ItemType Directory -Path $stage -Force

$upd = Join-Path $here 'hash_update.ps1'
$origHash = (Get-FileHash -Path $upd -Algorithm SHA256).Hash

$bad = Join-Path $stage 'hash_update.ps1'
Copy-Item $upd $bad -Force
$manifestBad = [ordered]@{
    Product='Hash'; Version='0.1.0'; Generated=(Get-Date).ToString('yyyy-MM-dd')
    Files = @([pscustomobject]@{ Path='hash_update.ps1'; SHA256=('DEAD'+('0'*60)); SourceUrl=$bad })
}
$manifestBad | ConvertTo-Json -Depth 4 | Set-Content -Path (Join-Path $here '_manifest_bad.json') -Encoding UTF8

$good = Join-Path $stage 'hash_update_fresh.ps1'
Copy-Item $upd $good -Force
$manifestGood = [ordered]@{
    Product='Hash'; Version='0.1.0'; Generated=(Get-Date).ToString('yyyy-MM-dd')
    Files = @([pscustomobject]@{ Path='hash_update.ps1'; SHA256=$origHash; SourceUrl=$good })
}
$manifestGood | ConvertTo-Json -Depth 4 | Set-Content -Path (Join-Path $here '_manifest_good.json') -Encoding UTF8

$failures = @()
try {
    & pwsh -NoProfile -ExecutionPolicy Bypass -File $upd -ManifestPath (Join-Path $here '_manifest_bad.json') -Apply -NoFail 2>&1 | Out-Null
    $afterA = (Get-FileHash -Path $upd -Algorithm SHA256).Hash
    if ($afterA -ne $origHash) { $failures += 'Rollback failed' } else { Write-Output 'OK   : Apply with bad hash -> rollback (file unchanged)' }

    & pwsh -NoProfile -ExecutionPolicy Bypass -File $upd -ManifestPath (Join-Path $here '_manifest_good.json') -Apply 2>&1 | Out-Null
    $afterB = (Get-FileHash -Path $upd -Algorithm SHA256).Hash
    if ($afterB -ne $origHash) { $failures += 'Apply failed' } else { Write-Output 'OK   : Apply with good hash -> success' }
} finally {
    Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item (Join-Path $here '_manifest_bad.json') -Force -ErrorAction SilentlyContinue
    Remove-Item (Join-Path $here '_manifest_good.json') -Force -ErrorAction SilentlyContinue
}

if ($failures.Count -eq 0) { Write-Output 'APPLY_E2E_PASS'; exit 0 }
$failures | ForEach-Object { Write-Output "FAIL: $_" }
exit 1
