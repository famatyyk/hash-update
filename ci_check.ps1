<#
 .SYNOPSIS
    Hash.Update - CI check. Weryfikuje manifest + Apply E2E (rollback/apply).
#>
param()
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$env:PYTHON_EXE = "$env:LOCALAPPDATA\Programs\Python\Python311\python.exe"
$upd = Join-Path $here 'hash_update.ps1'
if (-not (Test-Path $upd)) { throw "Updater not found: $upd" }

# 1) VerifyOnly na lokalnym manifeście
& pwsh -NoProfile -ExecutionPolicy Bypass -File $upd -VerifyOnly
if ($LASTEXITCODE -ne 0) { exit 1 }

# 2) Apply E2E (rollback + apply)
& pwsh -NoProfile -ExecutionPolicy Bypass -File (Join-Path $here 'test_apply_e2e.ps1')
if ($LASTEXITCODE -ne 0) { exit 1 }

exit 0
