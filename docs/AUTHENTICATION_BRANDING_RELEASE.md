# Authentication branding for this release

The release retains the existing Entra tenants, applications, Google/Apple providers, account identifiers, callback URLs, PKCE, and secure token storage. No DNS, custom login domain, Azure Front Door, new SDK, or native Apple sign-in migration is included.

## Ownership and future deployments

Entra branding is persistent tenant configuration, applied once per environment using the checked-in script and assets. Reapply only when branding changes, an environment is newly provisioned, or configuration needs restoring. It is not part of application startup, mobile builds, API deployments or every Terraform apply. The current Terraform and GitHub workflows neither manage the branding object nor invoke these scripts, so their ordinary deployments do not reset these settings. Keep the scripts, PNG exports and this guide in source control for reproducibility. A future change that manages organization branding must deliberately reconcile that ownership; creating another tenant would require separate branding setup. Applying Entra branding does not require publishing a new mobile build; the separate mobile sign-in presentation changes do.

## Mobile changes

- Sign-in progress uses the existing canonical `OlgaMark`, custom `OlgaSpinner`, theme colours and “Build your 150.” tagline. No stock illustration or platform loading indicator was introduced.
- Login, session restoration, refresh, member lookup and error recovery use the existing merged implementation. The earlier proposed session-restoration edits were removed to keep this release focused on branding.
- Google and Apple keep their existing provider buttons and secure system-browser authentication. Their logos identify the authentication provider; OLGA artwork belongs around those controls, not in place of their marks.

## Manual branding: repeat separately for dev and production

Use the existing registrations. Do not recreate providers, change IDs, rotate keys, alter scopes or edit return URLs for this branding release. Keep development visibly labelled `Ol-ga Dev`; production should use `Ol-ga` consistently with the mobile app.

### 1. Microsoft Entra

1. Open the Entra admin center and switch to the customer external tenant: `olgaconnectdev` for dev, `olgaconnect` for production. Do not use the workforce/admin tenant.
2. Open **Company branding / Custom Branding → Default sign-in → Edit**.
3. Use the OLGA lockup for the banner, the OLGA mark for square-logo/favicon fields, and the white lockup wherever the background requires it. Export the existing artwork to each field's current pixel/file limits without stretching or redrawing it.
4. Prefer a plain light background matching OLGA's default app theme, with readable ink text. Set available welcome/sign-in text to OLGA wording such as `Sign in to Ol-ga`. Inspect language-specific overrides too.
5. Set the privacy and terms links below. Preview and save. Check the actual sign-in flow, including the page after provider authentication, for residual tenant-name text. Do not rename the tenant or Terraform-managed registrations just to change a header.

[Microsoft branding instructions](https://learn.microsoft.com/en-us/entra/external-id/customers/how-to-customize-branding-customers).

#### CLI for Entra (verified in dev)

Use [apply-dev-entra-branding-cli.ps1](../scripts/apply-dev-entra-branding-cli.ps1). It uses the existing dev Azure CLI administrator session, validates the supplied PNGs, and invokes [set-entra-branding.ps1](../scripts/set-entra-branding.ps1). It creates no app, credential or permission grant and has no production target.

```powershell
az login --tenant d6b05a66-a3b7-442c-b56f-d4d7a9e154ba --allow-no-subscriptions
.\scripts\apply-dev-entra-branding-cli.ps1
```

Dev has been applied and verified: text/policy links read back correctly, and all five stored image streams match the local PNGs byte for byte. See the [asset manifest and verification record](branding/entra/README.md). The existing login's previously granted directory permission was accepted by Graph; do not request new broad directory permissions for branding. The operator still needs a supported directory role. The script does not bypass Graph authorization.

Ready-to-upload OLGA exports are in [branding/entra](branding/entra). `-WhatIf` validates local images without network access. The script targets default branding with `Accept-Language: 0`; `en` selects a separate locale and is not the default. On a fresh tenant it seeds `en-US` with branding fields so Graph also creates default branding. Existing locale overrides and background images are retained.

Production branding has also been applied using its existing Azure CLI login. The production text is `Sign in to Ol-ga. Build your 150.`; all five stored image streams match the OLGA exports byte for byte, and the production mobile/API registration configuration matches the pre-apply snapshot. No apps, credentials or permission grants were added. Branding writes are sequential; if a future update fails, inspect the tenant before rerunning. This does not remove `ciamlogin.com` from system prompts. End-to-end login and iPhone appearance have not been device-tested.

### 2. Google

1. Select the Google Cloud project whose existing OAuth web client is used by that environment's Entra Google provider. Google Contacts configuration is a separate integration; do not change its scopes or clients.
2. Open **Google Auth Platform → Branding**. Set the application name, OLGA logo, monitored support email, homepage, privacy policy and terms.
3. Use `https://www.ol-ga.com/` as the homepage, with the app policy links below. Review Google's domain-ownership requirements before submitting; a website's existence does not establish verification. If verification requires DNS, leave that step pending for the separately authorized domain work.
4. Submit any required brand verification and publish the approved branding. Draft or unverified branding may not appear to customers. Do not promise approval before the release date.
5. In production, inspect **Audience**: general release must not depend on users being on a development test-user list. Confirm publication/verification requirements before changing audience; this does not authorize adding contact-import scopes.

Google can continue showing `ciamlogin.com` in account-selection or destination text even after branding. Changing the app logo does not change the authentication destination.

[Google brand verification and publication](https://developers.google.com/identity/verification/authentication-verification).

### 3. Apple and iOS

1. In Apple Developer **Certificates, Identifiers & Profiles → Identifiers → Services IDs**, inspect the existing environment's Apple federation Service ID. Use an OLGA description where editable; check the resulting name on the actual authorization screen.
2. Confirm the existing associated primary App ID and its displayed name identify OLGA. Preserve the Service ID, App ID, grouping, key and current domains/return URLs to protect existing account associations.
3. In App Store Connect, inspect the production app's name and existing OLGA app icon. The source already gives the production iOS app the name `Ol-ga`; dev remains `Ol-ga Dev`. Store artwork does not replace Apple's own authentication UI.

Apple controls its sign-in screen, and iOS controls the system permission dialog. This browser-delegated integration does not become native Face ID sign-in through branding changes.

[Apple Services ID configuration](https://developer.apple.com/help/account/capabilities/configure-sign-in-with-apple-for-the-web/).

## Existing OLGA artwork and policy links

- Banner source: [ink lockup](../../Olga_Assets/01_Logo/png/olga_lockup_ink.png), 1200 × 400.
- Dark-background source: [white lockup](../../Olga_Assets/01_Logo/png/olga_lockup_white.png), 1200 × 400.
- Square-logo/favicon source: [ink mark](../../Olga_Assets/01_Logo/png/olga_mark_ink_1024.png), 1024 × 1024.
- Scalable originals are alongside these PNGs in `Olga_Assets/01_Logo`.
- App privacy policy: `https://olga-technologies-sdn-bhd.github.io/Olga.Core/privacy-policy.html`.
- Terms: `https://www.ol-ga.com/terms/`.

These match the mobile app's current policy configuration. Do not substitute the website-only privacy notice for the app policy. Confirm public policy pages are reachable and appropriate before submitting branding.

## Release verification

No local applications, builds or tests were run. Dev and production Entra branding were applied through their existing CLI logins and verified with Graph settings and exact image readback. Production mobile/API registration settings were compared before and after apply and are unchanged. Static review covers the mobile diff and existing authentication references.

Only `src/screens/auth/SignUpScreen.tsx` remains modified in mobile for this branding work. `src/auth/useEntraLogin.ts` and `src/context/AuthContext.tsx` match the merged versions. No additional popup suppression is introduced: direct provider routing and the merged removal of startup check-in browser recovery are preserved. Provider authentication, consent and iOS permission UI remain controlled by their platforms.

Compatibility review against the current merged mobile checkout (`89e9777`) found that check-in startup already avoids opening a recovery browser session and no longer gates navigation on that handoff. The pending branding changes preserve that implementation, iOS callback schemes, build settings, API member-session validation and provider routing. Both environments still use their existing `ciamlogin.com` authorities. This is static compatibility evidence, not a device test or a guarantee against regressions.

From the mobile repository's `olga-ui` directory, the focused CI checks are:

```sh
npx tsc --noEmit
npx eslint src/screens/auth/SignUpScreen.tsx
npm test -- --runInBand __tests__/memberSession.test.ts
```

On signed dev and production iPhone builds, check existing Google/Apple accounts, Apple Hide My Email, hosted email OTP, provider cancellation/retry, app restart with a valid session, expired/revoked sessions, and a slow/offline connection. Confirm the same member/profile returns and that no duplicate account is created. Inspect light/dark themes, larger text and Reduce Motion on the branded progress screen. Existing unit tests do not cover the complete device restoration flow.

The default `ciamlogin.com` domain remains visible where iOS or the provider shows the authentication host. Live console branding and iPhone behavior require the manual checks above; source changes alone cannot verify them.
