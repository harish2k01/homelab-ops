# Seals the mail password for the portfolio's contact form, so it can go in Git.
# Asks for a Google app password (https://myaccount.google.com/apppasswords) and
# writes only the encrypted result. Needs kubeseal and access to the cluster.
param(
    [string]$Kubeseal = 'kubeseal',
    [string]$Out = (Join-Path $PSScriptRoot '..\charts\portfolio-v3\templates\contact-password.yaml')
)
$ErrorActionPreference = 'Stop'
$typed = Read-Host 'Google app password (hidden while you type)' -AsSecureString
$password = (New-Object System.Net.NetworkCredential('', $typed)).Password -replace '\s', ''
# Google app passwords are always 16 letters. Catches a paste that went wrong.
if ($password -notmatch '^[a-z]{16}$') { throw 'That is not a Google app password: it should be 16 letters.' }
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
