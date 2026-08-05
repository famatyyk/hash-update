<#
 .SYNOPSIS
    Hash.Update - przelicza hasze plikow i podpisuje manifest ed25519.
    Uruchamiaj po kazdej zmianie plikow w repo, by manifest byl aktualny.
#>
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$out = Join-Path $here 'manifest.json'
$files = @('hash_update.ps1','hash_sign.py','ci_check.ps1','test_apply_e2e.ps1','README.md')
$items = @()
foreach ($f in $files) {
    $p = Join-Path $here $f
    if (Test-Path $p) {
        $h = (Get-FileHash -Path $p -Algorithm SHA256).Hash
        $items += [pscustomobject]@{ Path = $f; SHA256 = $h; SourceUrl = $f }
    }
}
$manifest = [ordered]@{
    Product = 'Hash'
    Version = '0.1.0'
    Generated = (Get-Date).ToString('yyyy-MM-dd')
    Files = $items
}
$manifest | ConvertTo-Json -Depth 4 | Set-Content -Path $out -Encoding UTF8
Write-Output ("Manifest zaktualizowany: " + $items.Count + " plikow (bez podpisu)")

$py = "$env:LOCALAPPDATA\Programs\Python\Python311\python.exe"
if (-not (Test-Path $py)) { Write-Output "PYTHON_EXE brak: $py"; exit 1 }
& $py (Join-Path $here 'hash_sign.py') sign $out 2>&1
