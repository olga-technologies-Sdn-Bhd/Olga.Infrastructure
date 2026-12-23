# OLGA Entra branding exports

These PNGs are deterministic resizes of the existing approved artwork in `Olga_Assets/01_Logo/png`. No new artwork was generated. The banner trims transparent outer padding; all exports preserve transparency and original proportions. No original file was modified.

| Export | Source | Dimensions | Bytes | Entra usage |
| --- | --- | --- | --- | --- |
| `olga-banner.png` | `olga_lockup_ink.png` | 148 × 36 | 3,422 | Banner and header logo |
| `olga-square-light.png` | `olga_mark_ink_1024.png` | 240 × 240 | 7,538 | Square logo on light background |
| `olga-square-dark.png` | `olga_mark_white_1024.png` | 240 × 240 | 5,535 | Square logo on dark background |
| `olga-favicon.png` | `olga_mark_ink_1024.png` | 32 × 32 | 891 | Browser favicon |

## Dev applied and verified

Dev branding was applied using the existing Azure CLI administrator session. No app, credential, permission grant, customer login configuration or production resource was created or changed.

Verified by independent Graph readback:

- Default background and header: white.
- Text: `Sign in to Ol-ga Dev. Build your 150.`.
- App privacy and terms links match the mobile policy configuration.
- Banner, header, light/dark square logos and favicon downloaded from Graph match the local PNG uploads byte for byte.
- No `olga_branding_admin_dev` app exists.

The existing CLI session's already-consented `Directory.AccessAsUser.All` was accepted by dev Graph with the operator's existing directory role. No broader permission was granted. A new branding-specific CLI scope request was unnecessary. The earlier apply was blocked by our overly narrow local permission check and by selecting locale `en` instead of default branding. The script now explicitly uses `Accept-Language: 0`. Initializing branding also needs branding fields alongside the seed locale ID; an empty locale seed was rejected.

## Production applied and verified

Production tenant `26074038-2875-435c-b759-4941d8a799ca` (`OLGA Connect Production`) now uses the same OLGA artwork and colours, with text `Sign in to Ol-ga. Build your 150.` and the same app privacy/terms links. The existing production Azure CLI login was used; no apps, credentials or permission grants were added.

Independent readback confirmed all five image streams match the local exports byte for byte. Production mobile/API registration IDs, display names, sign-in audience, public-client callbacks/configuration and required-resource access match their pre-apply snapshot. No login-flow, provider, DNS or account changes were made.

The apply command used from the repository root was:

```powershell
.\scripts\set-entra-branding.ps1 -Environment prd -AuthenticationMethod AzureCli -BannerLogoPath '.\docs\branding\entra\olga-banner.png' -SquareLogoPath '.\docs\branding\entra\olga-square-light.png' -SquareLogoDarkPath '.\docs\branding\entra\olga-square-dark.png' -FaviconPath '.\docs\branding\entra\olga-favicon.png'
```

The production iPhone appearance and end-to-end provider login still require a device check; cloud metadata and exact image verification do not prove those interactions.

## Repeatable dev command

From PowerShell in the repository root:

```powershell
az login --tenant d6b05a66-a3b7-442c-b56f-d4d7a9e154ba --allow-no-subscriptions
.\scripts\apply-dev-entra-branding-cli.ps1
```

If already signed into dev, only the second command is needed. Append `-WhatIf` for offline image validation with no Graph calls. Reapply only when updating or restoring branding, not on every application deployment. No Graph PowerShell module or device code is needed for this verified CLI route.

## Read-only verification

```powershell
az rest --method get --url 'https://graph.microsoft.com/v1.0/organization/d6b05a66-a3b7-442c-b56f-d4d7a9e154ba/branding' --headers 'Accept-Language=0' --query '{text:signInPageText,banner:bannerLogoRelativeUrl,square:squareLogoRelativeUrl,favicon:faviconRelativeUrl}'
```

Default branding and the bootstrap `en-US` locale exist; other browser languages use the tenant's normal fallback behavior. Inspect the real dev and production sign-in screens on iPhone. API metadata and exact image readback do not replace a device login check. DNS and `ciamlogin.com` remain unchanged.
