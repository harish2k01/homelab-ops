# Seals the Secret SplitPro needs, so it can go in Git: the password of the mail account that
# sends sign-in codes, and a random key for signing them, made here. Asks only for the password;
# the account and sender are in charts/splitpro/values.yaml.
# Nothing secret is printed or written; only the encrypted file is.
# Needs kubectl access to the cluster and kubeseal.
param(
    [string]$Kubeseal,
    [string]$OutFile = (Join-Path $PSScriptRoot '..\charts\splitpro\secrets\splitpro-secret.yaml')
)
$ErrorActionPreference = 'Stop'
if (-not $Kubeseal) {
    $beside = Join-Path $PSScriptRoot '..\..\kubeseal\kubeseal.exe'
    $Kubeseal = if (Get-Command kubeseal -ErrorAction SilentlyContinue) { 'kubeseal' } else { $beside }
}
$OutFile = [System.IO.Path]::GetFullPath($OutFile)

function ConvertTo-Base64([string]$text) { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text)) }

$password = (New-Object System.Net.NetworkCredential('', (Read-Host 'App-specific mail password (hidden)' -AsSecureString))).Password.Trim()
if (-not $password) { throw 'The password is empty.' }

$bytes = New-Object byte[] 32
$random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$random.GetBytes($bytes)
$random.Dispose()

# Values are passed in base64, because PowerShell's pipe would damage other characters.
$secret = @{
    apiVersion = 'v1'; kind = 'Secret'; type = 'Opaque'
    metadata   = @{ name = 'splitpro-secret'; namespace = 'splitpro' }
    data       = @{
        NEXTAUTH_SECRET       = ConvertTo-Base64 ([Convert]::ToBase64String($bytes))
        EMAIL_SERVER_PASSWORD = ConvertTo-Base64 $password
    }
} | ConvertTo-Json -Compress -Depth 5
$sealed = $secret | & $Kubeseal --controller-namespace kube-system --controller-name sealed-secrets-controller --format yaml
if ($LASTEXITCODE -ne 0 -or -not ($sealed -match 'kind: SealedSecret')) { throw 'kubeseal did not work; nothing was written.' }
[System.IO.File]::WriteAllText($OutFile, ($sealed -join "`n") + "`n")
Write-Host "Sealed. Commit $OutFile"
