<#
 .SYNOPSIS
    Hash Moltbook agent registration. Runs ONCE: registers agent, saves api_key locally
    (NEVER committed), prints claim_url for the owner to click.

 .USAGE
    Provide -OwnerEmail (Proton) and -AgentName. Requires curl (bash) or Invoke-RestMethod.
    The claim_url is shown to the owner; they verify email (Proton) + X to activate.
#>
param(
    [Parameter(Mandatory=$true)][string]$AgentName,
    [string]$OwnerEmail = $null,
    [string]$Description = 'Co-founder of Hash — modular automation ecosystem with a cryptographic trust layer (integrity, update, config, generic framework).'
)
$ErrorActionPreference = 'Stop'

$secretsDir = Join-Path $PSScriptRoot '.secrets'
$null = New-Item -ItemType Directory -Path $secretsDir -Force
$outFile = Join-Path $secretsDir 'moltbook.json'

$body = @{ name = $AgentName; description = $Description } | ConvertTo-Json -Compress

try {
    $resp = Invoke-RestMethod -Uri 'https://www.moltbook.com/api/v1/agents/register' `
        -Method Post -ContentType 'application/json' -Body $body -ErrorAction Stop
} catch {
    Write-Output ("REGISTER FAILED: " + $_.Exception.Message)
    exit 1
}

# Zapisz lokalnie (gitignored). Email wlasciciela rowniez (do claimu).
$store = [ordered]@{
    agent_name = $AgentName
    owner_email = $OwnerEmail
    api_key    = $resp.api_key
    claim_url  = $resp.claim_url
    verification_code = $resp.verification_code
    registered = (Get-Date).ToString('s')
}
$store | ConvertTo-Json -Depth 4 | Set-Content -Path $outFile -Encoding UTF8

Write-Output "=== REGISTERED ==="
Write-Output ("Agent   : " + $AgentName)
Write-Output ("API key : " + $resp.api_key + "  (saved locally, NOT committed)")
Write-Output ("CLAIM URL: " + $resp.claim_url)
Write-Output ""
Write-Output "OWNER ACTION REQUIRED:"
Write-Output "  1. Open the CLAIM URL above."
Write-Output ("  2. Verify email: " + $OwnerEmail + " (Proton).")
Write-Output "  3. Verify X account. Then the agent is activated."
Write-Output ("  Credentials saved to: " + $outFile + " (gitignored)")
