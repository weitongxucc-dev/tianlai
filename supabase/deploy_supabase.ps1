#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-z]{20}$')][string]$ProjectRef,
    [switch]$Deploy,
    [string]$SecretsFile
)
$ErrorActionPreference = 'Stop'
if ($ProjectRef -cnotmatch '^[a-z]{20}$') { throw 'Invalid Supabase project ref.' }
if (!$env:SUPABASE_PUBLISHABLE_KEY -or !$env:SUPABASE_USER_JWT) {
    throw 'Provide SUPABASE_PUBLISHABLE_KEY and a short-lived SUPABASE_USER_JWT for the test account.'
}
$base = "https://$ProjectRef.supabase.co"
Add-Type -AssemblyName System.Net.Http
$handler = [System.Net.Http.HttpClientHandler]::new()
$handler.AllowAutoRedirect = $false
$http = [System.Net.Http.HttpClient]::new($handler)
$http.Timeout = [TimeSpan]::FromSeconds(20)

function Invoke-Probe([string]$Path, [bool]$SignedIn, [int]$Expected) {
    $request = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Get, "$base$Path")
    try {
        $request.Headers.Add('apikey', $env:SUPABASE_PUBLISHABLE_KEY)
        if ($SignedIn) {
            $request.Headers.Authorization = [System.Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer', $env:SUPABASE_USER_JWT)
        }
        $response = $http.SendAsync($request).GetAwaiter().GetResult()
        try {
            if ([int]$response.StatusCode -ne $Expected) {
                throw "$Path expected HTTP $Expected, received $([int]$response.StatusCode)."
            }
            Write-Host "$Path HTTP $Expected"
            return $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        } finally { $response.Dispose() }
    } finally { $request.Dispose() }
}

function Invoke-Supabase([string[]]$Arguments) {
    & supabase @Arguments
    if ($LASTEXITCODE -ne 0) { throw "Supabase command failed (exit $LASTEXITCODE)." }
}

# Check the token against the actual project before any deployment.
try {
    $user = (Invoke-Probe '/auth/v1/user' $true 200) | ConvertFrom-Json
    if (!$user.id -or $user.is_anonymous) { throw 'Sign in as a non-anonymous test user.' }

    if ($Deploy) {
        if ($SecretsFile) { $SecretsFile = (Resolve-Path -LiteralPath $SecretsFile).Path }
        Push-Location (Split-Path -Parent $PSScriptRoot)
        try {
            Invoke-Supabase @('db', 'push', '--project-ref', $ProjectRef, '--dry-run')
            Invoke-Supabase @('db', 'push', '--project-ref', $ProjectRef, '--yes')
            if ($SecretsFile) {
                Invoke-Supabase @('secrets', 'set', '--project-ref', $ProjectRef, '--env-file', $SecretsFile)
            }
            # The handler calls Auth /user and rejects anonymous sessions on every route.
            Invoke-Supabase @('functions', 'deploy', 'agent-gateway', '--project-ref', $ProjectRef, '--use-api', '--no-verify-jwt')
        } finally { Pop-Location }
    }
    $null = Invoke-Probe '/rest/v1/sync_operations?select=server_cursor&limit=0' $true 200
    $health = '/functions/v1/agent-gateway/health'
    $null = Invoke-Probe $health $false 401
    $result = (Invoke-Probe $health $true 200) | ConvertFrom-Json
    if ($result.status -ne 'ok') { throw 'Unexpected gateway health response.' }
} finally { $http.Dispose() }
