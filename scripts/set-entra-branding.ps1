# Applies default OLGA branding only. Provider and application registrations are untouched.
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][ValidateSet('dev', 'prd')][string]$Environment,
    [ValidateSet('AzureCli')][string]$AuthenticationMethod = 'AzureCli',
    [Parameter(Mandatory)][string]$BannerLogoPath,
    [Parameter(Mandatory)][string]$SquareLogoPath,
    [Parameter(Mandatory)][string]$SquareLogoDarkPath,
    [Parameter(Mandatory)][string]$FaviconPath
)

$ErrorActionPreference = 'Stop'
$VerbosePreference = 'SilentlyContinue'
$DebugPreference = 'SilentlyContinue'
$tenantIds = @{
    dev = 'd6b05a66-a3b7-442c-b56f-d4d7a9e154ba'
    prd = '26074038-2875-435c-b759-4941d8a799ca'
}
$targetTenantId = $tenantIds[$Environment]
$displayName = if ($Environment -eq 'dev') { 'Ol-ga Dev' } else { 'Ol-ga' }
$brandingUri = "https://graph.microsoft.com/v1.0/organization/$targetTenantId/branding"
$accessToken = $null

function Read-BrandingPng {
    param([string]$Path, [int]$MaxWidth, [int]$MaxHeight, [int]$MaxBytes)
    $bytes = [IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Path).Path)
    if ($bytes.Length -lt 24 -or [BitConverter]::ToString($bytes[0..7]) -ne '89-50-4E-47-0D-0A-1A-0A') {
        throw "Expected a PNG file: $Path"
    }
    # PNG IHDR dimensions are unsigned big-endian values.
    $width = [double]$bytes[16] * 16777216 + [double]$bytes[17] * 65536 + [double]$bytes[18] * 256 + $bytes[19]
    $height = [double]$bytes[20] * 16777216 + [double]$bytes[21] * 65536 + [double]$bytes[22] * 256 + $bytes[23]
    if ($width -lt 1 -or $height -lt 1 -or $width -gt $MaxWidth -or $height -gt $MaxHeight -or $bytes.Length -gt $MaxBytes) {
        throw "$Path must be at most ${MaxWidth}x${MaxHeight} pixels and $MaxBytes bytes. Export a resized copy of the existing OLGA artwork."
    }
    if ($MaxWidth -eq $MaxHeight -and $width -ne $height) {
        throw "Expected square artwork: $Path"
    }
    return ,$bytes
}

function Invoke-BrandingGraph {
    param([string]$Method, [string]$Uri, $Body, [string]$ContentType = 'application/json', [string]$InputFilePath)
    $parameters = @{
        Method = $Method
        Uri = $Uri
        # Graph uses this header to select the branding object, not just a UI
        # language. Explicit 0 targets default branding; en would select locale en.
        Headers = @{ Authorization = "Bearer $accessToken"; 'Accept-Language' = '0' }
        ErrorAction = 'Stop'
    }
    if ($null -ne $Body -or -not [string]::IsNullOrEmpty($InputFilePath)) {
        $parameters.ContentType = $ContentType
        if ($null -ne $Body) { $parameters.Body = $Body }
    }
    try {
        if (-not [string]::IsNullOrEmpty($InputFilePath)) { $parameters.InFile = $InputFilePath }
        return Invoke-RestMethod @parameters
    }
    catch {
        if ($Method -eq 'GET' -and $null -ne $_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 404) {
            return $null
        }
        $status = if ($null -ne $_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 'unavailable' }
        throw "Graph branding $Method failed (HTTP $status). Check tenant access and OrganizationalBranding.ReadWrite.All. Details suppressed to protect tokens. Branding may be partially applied; rerun after resolving the error."
    }
}

# Validate every image before authentication or any remote change. The stock
# 1200x400 / 1024x1024 source files must not be uploaded without resizing.
$images = [ordered]@{
    bannerLogo = Read-BrandingPng $BannerLogoPath 245 36 10000
    headerLogo = Read-BrandingPng $BannerLogoPath 245 36 10000
    squareLogo = Read-BrandingPng $SquareLogoPath 240 240 10000
    squareLogoDark = Read-BrandingPng $SquareLogoDarkPath 240 240 10000
    favicon = Read-BrandingPng $FaviconPath 32 32 5000
}
$imagePaths = @{
    bannerLogo = (Resolve-Path -LiteralPath $BannerLogoPath).Path
    headerLogo = (Resolve-Path -LiteralPath $BannerLogoPath).Path
    squareLogo = (Resolve-Path -LiteralPath $SquareLogoPath).Path
    squareLogoDark = (Resolve-Path -LiteralPath $SquareLogoDarkPath).Path
    favicon = (Resolve-Path -LiteralPath $FaviconPath).Path
}
$settings = @{
    backgroundColor = '#FFFFFF'
    headerBackgroundColor = '#FFFFFF'
    signInPageText = "Sign in to $displayName. Build your 150."
    customPrivacyAndCookiesText = 'Privacy notice'
    customPrivacyAndCookiesUrl = 'https://olga-technologies-sdn-bhd.github.io/Olga.Core/privacy-policy.html'
    customTermsOfUseText = 'Terms of use'
    customTermsOfUseUrl = 'https://www.ol-ga.com/terms/'
}

Write-Output "Target: $Environment ($targetTenantId); default branding: $displayName"
Write-Output 'Updates: OLGA text, white background/header, policy links, banner/header logo, square logos and favicon.'
Write-Output 'Existing browser-language overrides and background images are retained; inspect them in the portal preview.'
if (-not $PSCmdlet.ShouldProcess("$Environment external tenant $targetTenantId", 'Apply default OLGA branding')) { return }
if ($null -eq (Get-Command az -ErrorAction SilentlyContinue)) { throw 'Azure CLI is required.' }

try {
    $tokenJson = & az account get-access-token --tenant $targetTenantId --resource-type ms-graph --output json --only-show-errors 2>$null
    if ($LASTEXITCODE -ne 0) { throw 'Sign in to the matching external tenant with Azure CLI first.' }
    $accessToken = [string](($tokenJson -join '') | ConvertFrom-Json).accessToken
    $tokenJson = $null
    # Inspect the CLI-issued token locally only to catch wrong-tenant/permission
    # mistakes. Graph independently authenticates and authorizes every request.
    $encoded = $accessToken.Split('.')[1].Replace('-', '+').Replace('_', '/')
    $encoded = $encoded.PadRight($encoded.Length + ((4 - $encoded.Length % 4) % 4), '=')
    $claims = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($encoded)) | ConvertFrom-Json
    if ([string]$claims.tid -ne $targetTenantId) { throw 'Graph token belongs to another tenant.' }
    $permissions = @([string]$claims.scp -split ' ') + @($claims.roles)
    # Existing delegated CLI sessions can have Directory.AccessAsUser.All.
    # Dev Graph accepted this existing scope and enforces the operator's role.
    # Do not request or grant this broad permission just for branding.
    if ($permissions -notcontains 'OrganizationalBranding.ReadWrite.All' -and
        $permissions -notcontains 'Organization.ReadWrite.All' -and
        $permissions -notcontains 'Directory.AccessAsUser.All') {
        throw 'The Graph token lacks a supported existing branding/directory permission. An Azure subscription role alone is insufficient.'
    }
    $existing = Invoke-BrandingGraph -Method GET -Uri $brandingUri
    if ($null -eq $existing) {
        # Graph cannot create the default using id=0. Seed an English locale;
        # Graph creates the default alongside it, then update the default below.
        $seed = @{ id = 'en-US'; backgroundColor = $settings.backgroundColor; signInPageText = $settings.signInPageText } | ConvertTo-Json -Compress
        $null = Invoke-BrandingGraph -Method POST -Uri "$brandingUri/localizations" -Body $seed
    }
    $json = $settings | ConvertTo-Json -Compress
    $null = Invoke-BrandingGraph -Method PATCH -Uri $brandingUri -Body $json
    foreach ($imageName in $images.Keys) {
        $null = Invoke-BrandingGraph -Method PUT -Uri "$brandingUri/localizations/0/$imageName" -InputFilePath $imagePaths[$imageName] -ContentType 'image/png'
    }
    $saved = Invoke-BrandingGraph -Method GET -Uri $brandingUri
    foreach ($property in $settings.Keys) {
        if ([string]$saved.$property -cne [string]$settings[$property]) { throw "Branding readback differs for $property. Inspect the tenant before continuing." }
    }
    foreach ($imageName in $images.Keys) {
        $imageUrlProperty = "${imageName}RelativeUrl"
        if ([string]::IsNullOrWhiteSpace([string]$saved.$imageUrlProperty)) {
            throw "Graph accepted $imageName but did not return its asset URL. Branding may be partially applied; inspect the tenant before retrying."
        }
    }
    Write-Output 'Default branding text readback matched and all five logo asset URLs are present. Preview the images and browser-language overrides before release.'
}
finally {
    $accessToken = $null
    $tokenJson = $null
    $claims = $null
    $encoded = $null
}
