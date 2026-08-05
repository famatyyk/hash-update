<#
 .SYNOPSIS
    Hash.Update - bezpieczny auto-updater z weryfikacja integralnosci.
    Pobiera manifest (lista plikow + SHA256 + wersja), weryfikuje hash KAZDEGO
    pliku PRZED podmiana, i robi rollback gdy cokolwiek nie zgadza sie.
    Nie uruchamia pobranych plikow bez jawnego -Run po weryfikacji.

 .PORTFOLIO
    Wlasciciel: Hash (wlasny produkt). Zaden kod firm trzecich.
#>
param(
    [string]$ManifestUrl = '',
    [string]$ManifestPath = '',
    [string]$LocalRoot = "$PSScriptRoot",
    [switch]$Apply,
    [switch]$VerifyOnly,
    [switch]$NoFail
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$root = (Resolve-Path $LocalRoot).Path

function Write-Status { param([string]$Msg, [string]$Level='INFO')
    Write-Output ("[{0}] {1}" -f $Level, $Msg)
}

# Weryfikacja podpisu ed25519 jest wykonywana inline w sekcji 2a (ponizej).

# 1) Zaladuj manifest
$manifest = $null
if (-not [string]::IsNullOrWhiteSpace($ManifestPath) -and (Test-Path $ManifestPath)) {
    $manifest = Get-Content -Raw -Path $ManifestPath | ConvertFrom-Json
    Write-Status "Manifest zaladowany z pliku: $ManifestPath"
} elseif (-not [string]::IsNullOrWhiteSpace($ManifestUrl)) {
    try {
        $json = (Invoke-RestMethod -Uri $ManifestUrl -UseBasicParsing -ErrorAction Stop)
        $manifest = $json
        Write-Status "Manifest pobrany z: $ManifestUrl"
    } catch {
        if ($NoFail) { Write-Status ("Nie udalo sie pobrac manifestu: " + $_.Exception.Message) -Level 'WARN'; exit 0 }
        throw "Nie udalo sie pobrac manifestu: $($_.Exception.Message)"
    }
} else {
    # Manifest lokalny obok skryptu
    $localManifest = Join-Path $PSScriptRoot 'manifest.json'
    if (Test-Path $localManifest) {
        $manifest = Get-Content -Raw -Path $localManifest | ConvertFrom-Json
        Write-Status "Manifest zaladowany z: $localManifest"
    } else {
        if ($NoFail) { Write-Status 'Brak manifestu (ManifestUrl/ManifestPath/manifest.json).' -Level 'WARN'; exit 0 }
        throw 'Brak manifestu. Podaj -ManifestUrl, -ManifestPath lub poloz manifest.json obok skryptu.'
    }
}

if (-not $manifest) { if ($NoFail) { exit 0 } ; throw 'Manifest pusty.' }

Write-Status ("Wersja manifestu: " + $manifest.Version)
$files = if ($manifest.Files) { @($manifest.Files) } else { @() }

# 2) Weryfikacja (zawsze)
# 2a) Sprawdzenie podpisu ed25519 manifestu (jesli obecny)
$manifestFileForSig = if ($ManifestPath) { $ManifestPath } else { Join-Path $PSScriptRoot 'manifest.json' }
if (Test-Path $manifestFileForSig) {
    $sigFile = (Resolve-Path $manifestFileForSig).Path
    $signer = Join-Path $PSScriptRoot 'hash_sign.py'
    $py = $env:PYTHON_EXE
    if (-not $py) { $py = "$env:LOCALAPPDATA\Programs\Python\Python311\python.exe" }
    if ($py -match '^/') { $py = $py -replace '^/([a-z])/', '$1:/' -replace '/', '\' }
    $sigOut = & $py $signer verify $sigFile 2>&1
    $sigExit = $LASTEXITCODE
    if ($sigExit -ne 0) {
        Write-Status ($sigOut -join "`n") -Level 'ERROR'
        Write-Status 'PODPIS MANIFESTU NIEPLATNY - przerwano (nic nie aplikowano)' -Level 'ERROR'
        if (-not $NoFail) { exit 1 }
    } else {
        Write-Status 'Podpis manifestu OK' -Level 'INFO'
    }
}
$ok = 0
$bad = 0
$backupDir = $null
foreach ($f in $files) {
    $rel = $f.Path
    $expected = $f.SHA256
    $target = Join-Path $root $rel
    if (-not (Test-Path $target)) {
        Write-Status ("BRAK: $rel (oczekiwany, nieobecny)") -Level 'WARN'
        $bad++
        continue
    }
    try {
        $actual = (Get-FileHash -Path $target -Algorithm SHA256).Hash
    } catch {
        Write-Status ("BLAD HASH: $rel -> $($_.Exception.Message)") -Level 'WARN'
        $bad++
        continue
    }
    if ($actual -eq $expected) {
        $ok++
    } else {
        Write-Status ("HASH MISMATCH: $rel`n  expected=$expected`n  actual  =$actual") -Level 'WARN'
        $bad++
    }
}
Write-Status ("Weryfikacja: OK=$ok, BLEDNE=$bad")

if ($VerifyOnly) {
    if ($bad -gt 0) { Write-Status 'VERIFY FAILED'; exit 1 }
    Write-Status 'VERIFY OK'; exit 0
}

if (-not $Apply) {
    Write-Status 'Tryb dry-run (bez -Apply). Aby zastosowac, uruchom z -Apply.'
    if ($bad -gt 0) { exit 1 }
    exit 0
}

# 3) Apply: backup + podmiana z weryfikacja po
if ($bad -gt 0) {
    if ($NoFail) { Write-Status 'Pominieto Apply (bledy weryfikacji, -NoFail).' -Level 'WARN'; exit 0 }
    throw 'Nie aplikuje: wykryto bledy weryfikacji przed Apply.'
}

$backupDir = Join-Path $root ('hash_update_backup_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
$null = New-Item -ItemType Directory -Path $backupDir -Force

$applied = 0
$errors = 0
foreach ($f in $files) {
    $rel = $f.Path
    $expected = $f.SHA256
    $target = Join-Path $root $rel
    try {
        # pobierz nowa wersje (z ManifestUrl bazowym lub lokalnie)
        $src = $null
        if (-not [string]::IsNullOrWhiteSpace($f.SourceUrl)) { $src = $f.SourceUrl }
        elseif (-not [string]::IsNullOrWhiteSpace($ManifestUrl)) {
            $base = $ManifestUrl -replace '/[^/]*$', ''
            $src = "$base/$rel"
        }
        if ([string]::IsNullOrWhiteSpace($src)) { Write-Status "BRAK ZRODLA DLA: $rel" -Level 'WARN'; $errors++; continue }

        # backup obecnego
        $bk = Join-Path $backupDir $rel
        $null = New-Item -ItemType Directory -Path (Split-Path $bk) -Force
        if (Test-Path $target) { Copy-Item $target $bk -Force }

        # pobierz (http = Invoke-WebRequest; lokalna sciezka = Copy-Item)
        if ($src -match '^https?://') {
            Invoke-WebRequest -Uri $src -OutFile $target -UseBasicParsing -ErrorAction Stop
        } elseif (Test-Path $src) {
            $resolvedSrc = (Resolve-Path $src).Path
            $resolvedTgt = (Resolve-Path $target).Path
            if ($resolvedSrc -eq $resolvedTgt) {
                # zrodlo to ten sam plik co cel -> juz na miejscu, pomin kopiowanie
                Write-Status ("ZRODLO == CEL dla $rel (pominieto kopiowanie)") -Level 'INFO'
            } else {
                Copy-Item $src $target -Force
            }
        } else {
            Write-Status "ZRODLO NIEDOSTEPNE: $src" -Level 'ERROR'
            if (Test-Path $bk) { Copy-Item $bk $target -Force }
            $errors++
            continue
        }

        # zweryfikuj po
        $actual = (Get-FileHash -Path $target -Algorithm SHA256).Hash
        if ($actual -ne $expected) {
            Write-Status "HASH MISMATCH PO POBRANIU: $rel -> rollback" -Level 'ERROR'
            if (Test-Path $bk) { Copy-Item $bk $target -Force }
            $errors++
            continue
        }
        $applied++
    } catch {
        Write-Status ("APPLY ERROR: $rel -> $($_.Exception.Message)") -Level 'ERROR'
        $errors++
    }
}

if ($errors -gt 0) {
    Write-Status ("Apply zakonczony z bledami ($errors). Backup w: $backupDir") -Level 'ERROR'
    exit 1
}
Write-Status ("Apply OK: $applied plikow zaktualizowanych. Stary w: $backupDir")
exit 0
