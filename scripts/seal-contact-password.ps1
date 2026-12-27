# Seals the mail password for the portfolio's contact form, so it can go in Git.
# Asks for an Apple app-specific password (https://account.apple.com, Sign-In and
# Security) and writes only the encrypted result. Nothing secret is printed or saved.
# Needs kubectl access to the cluster and kubeseal.
param(
    [string]$Kubeseal,
    [string]$Out = (Join-Path $PSScriptRoot '..\charts\portfolio-v3\secrets\contact-password.yaml')
)
$ErrorActionPreference = 'Stop'
if (-not $Kubeseal) {
    $beside = Join-Path $PSScriptRoot '..\..\kubeseal\kubeseal.exe'
    $Kubeseal = if (Get-Command kubeseal -ErrorAction SilentlyContinue) { 'kubeseal' } else { $beside }
}
$typed = Read-Host 'Apple app-specific password (hidden while you type or paste)' -AsSecureString
$password = (New-Object System.Net.NetworkCredential('', $typed)).Password.Trim()
# Apple always makes them as xxxx-xxxx-xxxx-xxxx. Catches a paste that went wrong.
if ($password -cnotmatch '^[a-z]{4}(-[a-z]{4}){3}$') {
    throw 'That is not an app-specific password: it should look like xxxx-xxxx-xxxx-xxxx. Nothing was written.'
}
$secret = @{
    apiVersion = 'v1'
    kind       = 'Secret'
    metadata   = @{ name = 'portfolio-v3-contact'; namespace = 'portfolio' }
    type       = 'Opaque'
    stringData = @{ password = $password }
} | ConvertTo-Json -Compress
$sealed = $secret | & $Kubeseal --controller-namespace kube-system --controller-name sealed-secrets-controller --format yaml
if ($LASTEXITCODE -ne 0 -or -not ($sealed -match 'kind: SealedSecret')) { throw 'kubeseal did not work; nothing was written.' }
$path = [System.IO.Path]::GetFullPath($Out)
[System.IO.File]::WriteAllText($path, ($sealed -join "`n") + "`n")
Write-Host "Sealed. Commit $path"
