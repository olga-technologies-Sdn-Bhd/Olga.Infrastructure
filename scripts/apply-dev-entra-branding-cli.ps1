# Reuses the existing Azure CLI dev administrator session. No application,
# credential, permission grant, SDK login, or customer login flow is created.
[CmdletBinding(SupportsShouldProcess)]
param()

$ErrorActionPreference = 'Stop'
$brandingScript = Join-Path $PSScriptRoot 'set-entra-branding.ps1'
$brandingInputs = @{
    Environment = 'dev'
    AuthenticationMethod = 'AzureCli'
    BannerLogoPath = Join-Path $PSScriptRoot '../docs/branding/entra/olga-banner.png'
    SquareLogoPath = Join-Path $PSScriptRoot '../docs/branding/entra/olga-square-light.png'
    SquareLogoDarkPath = Join-Path $PSScriptRoot '../docs/branding/entra/olga-square-dark.png'
    FaviconPath = Join-Path $PSScriptRoot '../docs/branding/entra/olga-favicon.png'
}

& $brandingScript @brandingInputs -WhatIf
if (-not $PSCmdlet.ShouldProcess('OLGA dev external tenant', 'Apply and verify OLGA branding using the existing Azure CLI session')) { return }
& $brandingScript @brandingInputs
Write-Output 'Dev branding applied and metadata verified. No apps, credentials or permissions were added. Production was not changed.'
