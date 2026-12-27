# Seals the two Secrets firefly-mcp needs, so they can go in Git:
#   firefly-mcp-secrets  the Firefly token and the password for the sign-in page
#   ghcr-pull            the registry login the portfolio already uses, sealed again for this namespace
# Nothing secret is printed or written; only the encrypted files are.
# With -TokenOnly it replaces just the Firefly token and keeps the rest as it is.
# Needs kubectl access to the cluster and kubeseal.
param(
    [switch]$TokenOnly,
    [string]$Kubeseal,
    [string]$OutDir = (Join-Path $PSScriptRoot '..\charts\firefly-mcp\secrets')
)
$ErrorActionPreference = 'Stop'
$namespace = 'firefly-iii'
if (-not $Kubeseal) {
    $beside = Join-Path $PSScriptRoot '..\..\kubeseal\kubeseal.exe'
    $Kubeseal = if (Get-Command kubeseal -ErrorAction SilentlyContinue) { 'kubeseal' } else { $beside }
}
$OutDir = [System.IO.Path]::GetFullPath($OutDir)

function ConvertTo-Base64([string]$text) { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text)) }
function Read-Hidden([string]$prompt) {
    (New-Object System.Net.NetworkCredential('', (Read-Host $prompt -AsSecureString))).Password
}
# Values are passed in base64, because PowerShell's pipe would damage other characters.
function Get-Sealed([string]$name, [string]$type, [hashtable]$data) {
    $secret = @{
        apiVersion = 'v1'; kind = 'Secret'; type = $type; data = $data
        metadata   = @{ name = $name; namespace = $namespace }
    } | ConvertTo-Json -Compress -Depth 5
    $sealed = $secret | & $Kubeseal --controller-namespace kube-system --controller-name sealed-secrets-controller --format yaml
    if ($LASTEXITCODE -ne 0 -or -not ($sealed -match 'kind: SealedSecret')) { throw "kubeseal did not work for $name; nothing was written." }
    ($sealed -join "`n") + "`n"
}

Read-Host 'Copy the Firefly token to the clipboard, then press Enter' | Out-Null
$token = ([string](Get-Clipboard -Raw)).Trim()
# Firefly's tokens are three long parts joined by dots. Catches a copy that went wrong.
if ($token -notmatch '^[\w-]{10,}\.[\w-]{10,}\.[\w-]{10,}$') { throw 'The clipboard does not hold a Firefly personal access token.' }

if ($TokenOnly) {
    $path = Join-Path $OutDir 'firefly-mcp-secret.yaml'
    $line = '(?m)^    FIREFLY_TOKEN: \S+$'
    $current = [System.IO.File]::ReadAllText($path)
    $new = [regex]::Match((Get-Sealed 'firefly-mcp-secrets' 'Opaque' @{ FIREFLY_TOKEN = ConvertTo-Base64 $token }), $line)
    if (-not $new.Success -or [regex]::Matches($current, $line).Count -ne 1) { throw "Could not find the token in $path; nothing was written." }
    [System.IO.File]::WriteAllText($path, [regex]::Replace($current, $line, $new.Value))
    Write-Host "Sealed the new token. Commit $path"
    return
}

$password = Read-Hidden 'Password for the sign-in page, 12 or more characters (hidden)'
if ($password.Length -lt 12) { throw 'The password needs at least 12 characters.' }
if ($password -cne $password.Trim()) { throw 'The password must not start or end with a space.' }
if ($password -cne (Read-Hidden 'Same password again')) { throw 'The two passwords are different.' }

# The portfolio's registry login works for every package of the same GitHub account.
$login = kubectl -n portfolio get secret ghcr-pull -o 'jsonpath={.data.\.dockerconfigjson}'
if ($LASTEXITCODE -ne 0 -or -not $login) { throw 'Could not read the ghcr-pull Secret in the portfolio namespace.' }

$files = [ordered]@{
    'firefly-mcp-secret.yaml' = Get-Sealed 'firefly-mcp-secrets' 'Opaque' @{
        FIREFLY_TOKEN              = ConvertTo-Base64 $token
        FIREFLY_MCP_OWNER_PASSWORD = ConvertTo-Base64 $password
    }
    'ghcr-pull-secret.yaml'   = Get-Sealed 'ghcr-pull' 'kubernetes.io/dockerconfigjson' @{ '.dockerconfigjson' = "$login" }
}
foreach ($file in $files.Keys) {
    [System.IO.File]::WriteAllText((Join-Path $OutDir $file), $files[$file])
    Write-Host "Sealed. Commit $(Join-Path $OutDir $file)"
}
