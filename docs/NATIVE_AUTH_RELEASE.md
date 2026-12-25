# Native authentication release

The changes are additive. Keep existing Microsoft registrations for native email and legacy clients. No production reset, user import, or identity merge is part of this release. Verify one environment at a time, starting with dev.

| Setting | Dev | Production |
| --- | --- | --- |
| GitHub environment for key staging | dev on develop | prd on main |
| Terraform plan environment | dev-plan | prd-plan |
| Apple App ID and iOS bundle | com.olga.dev.connect | com.olga.connect |
| Apple Services ID | com.olga.connect.auth.dev | com.olga.connect.auth.prd |
| Android package | com.olga.connect.dev | com.olga.connect |
| Google project number expected by iOS | 296740301864 | 900198494407 |
| Core domain | ca-olga-core-api-dev.agreeableocean-8bb4ca77.malaysiawest.azurecontainerapps.io | ca-olga-core-api-prod.blueground-4e984cd4.malaysiawest.azurecontainerapps.io |
| Android app return scheme | olgaapp-dev | olgaapp |

## One-time provider setup

1. Keep each working Apple App ID and primary association. Check that the provisioning profile used to sign the build includes the Apple sign-in entitlement. Update the profile only if missing. For Android, add the matching Core domain and HTTPS return URL below to each existing Services ID. Preserve existing callbacks.
   - Dev `https://ca-olga-core-api-dev.agreeableocean-8bb4ca77.malaysiawest.azurecontainerapps.io/auth/apple/callback`
   - Production `https://ca-olga-core-api-prod.blueground-4e984cd4.malaysiawest.azurecontainerapps.io/auth/apple/callback`
2. Use a Google Web OAuth client in the same project as each environment's iOS and Android clients. Reuse matching registrations. If missing, add the package and SHA-1 for each distributed signing certificate, including Play app signing where applicable. A working Google login through Entra alone does not establish the native app registration. No Google client secret belongs in mobile or Terraform.
3. Confirm the existing environment secret `APPLE_PRIVATE_KEY_P8` contains the raw multiline PEM for team Y3X4KPFWM9, the corresponding key covers the primary app, and `APPLE_SERVICE_ID` matches the table. The manually dispatched `native-apple-key.yml` workflow writes `apple-signin-key` to that environment's existing Key Vault using OIDC. Run only with deployment authorization. It requires vault network access and secret set permission. Use an authorized runner or have the existing vault operator store the same secret if restricted. Keep private key material out of plan inputs and logs.
4. Set the GitHub Actions environment variable `SOCIAL_AUTH` in each plan environment. Substitute the full public Web client ID and ten-character Apple key ID.
   ```json
   {"google_audience":"PROJECT-CLIENT.apps.googleusercontent.com","apple_key_id":"KEYID12345"}
   ```
   Leaving it unset omits both providers from the Core configuration. Check that Core's existing managed identity can read the vault secret before enabling the settings.

## Verification gates

Run these in the matching repository's CI workspace. Review the iOS Podfile.lock change after resolving the new Google SDK on macOS.

- Database `python tests/validate_static.py`. Verify the full setup and incremental upgrade on disposable PostgreSQL 17 databases.
- Core `dotnet test Olga.Core.slnx`
- Infra `terraform fmt -check -recursive`, `terraform init -backend=false -input=false`, `terraform validate -no-color`
- Mobile `npx --no-install tsc --noEmit` and `npm test -- --runInBand`
- iOS from the mobile root `cd ios && bundle exec pod install`. From the root use `npm run ios:archive:dev` or `npm run ios:archive:prod` on the signing runner.
- Android from the mobile root `cd android && ./gradlew :app:assembleDebug`. Verify production signing with `npm run build:android:prod` from the mobile root.

## Release order and device checks

After approval, apply outstanding database migrations in order through `032_auth_confirmation.sql`. Stage the Apple key, review the existing Terraform workflow plan for the selected environment, apply it, then release Core before mobile. Keep the old endpoints during rollout. To roll back, withdraw the new mobile build first and leave the additive table in place.

On physical iOS and Android devices, exercise all four methods with disposable accounts. System provider sheets, Apple web authorization on Android and provider consent can appear. A Microsoft page should never open. Check cancellation, expired codes, resending, switching accounts, wrong-environment tokens, offline retry, and cold start. Existing-member signup must stop at the sign-in choice. Unknown sign-in must wait for confirmation before creating a profile. Check Home, postponing and resuming setup, adding a contact, and logout.

Test Profile → Delete account with and without a secondary contact. Cancel first, reject a different provider account, then verify the original identity. Check the Apple grant is revoked before acceptance, the receipt can recover a lost response, all sessions lose access, and local data is cleared. Verify the privacy worker completes erasure, including any linked Entra email. Verify re-registration after erasure. Never use a real member for these checks.
