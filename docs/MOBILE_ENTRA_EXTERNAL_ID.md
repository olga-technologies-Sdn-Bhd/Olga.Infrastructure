# Mobile sign-up and sign-in with Microsoft Entra External ID

The mobile app is bare React Native. Its maintained configuration is in the mobile repository’s `src/config/environments` directory; it does not use Expo environment variables or Expo authentication packages.

## Runtime configuration

- Bundle with `OLGA_ENV=dev` or `OLGA_ENV=prod`; `local` is for explicitly requested local development only.
- Dev and production use separate External ID tenants, client IDs, API scopes, API URLs, and callback schemes. Read these from the selected mobile environment; do not copy dev values into production.
- Production uses the `olga` authentication callback scheme. The `olgaapp` product-link scheme is separate. Dev uses its own callback scheme.
- The mobile app uses `react-native-app-auth` for browser-delegated sign-in and platform Keychain/Keystore storage. Production has `inAppEmailOtp: false`; email codes are entered on Microsoft’s hosted page. The dev client also contains its separately configured native email flow.

## Mobile UI provider contract

Release-scoped OLGA branding, provider-console steps, existing logo sources and device checks are documented in [Authentication branding for this release](AUTHENTICATION_BRANDING_RELEASE.md).

Provider routing is implemented in the mobile repository’s `src/auth/useEntraLogin.ts` and `src/auth/entraConfig.ts`. Email, Google, and Apple use the selected environment’s identity registration and callback. Keep Apple signing credentials and Google provider secrets in the identity-provider configuration, not in the app. Google contact import is a separate integration from sign-in.

## Identity and member sessions

1. Microsoft-hosted email, Google, and Apple sign-in return ownership proof to the app. Provider configuration belongs in Entra, not in mobile secrets.
2. Core verifies ownership during member lookup/registration and issues an opaque member bearer session.
3. Subsequent member calls to Core and NLP send `Authorization: Bearer <session_token>`. The provider token is not a substitute for this member session.
4. Missing, expired, revoked, or invalid sessions return 401. `X-Member-Id` and default-member selection are not accepted authentication in dev or production.
5. Phone verification uses Core’s Twilio flow; see [Twilio Verify](TWILIO_VERIFY.md). Administrative portal authentication remains separate workforce Entra authentication.

## Provider and infrastructure setup

- Use the approved External ID automation and registrations described in [External ID setup](ENTRA_EXTERNAL_ID.md) and [directory configuration scripts](../bootstrap/external-directory/).
- Apple provider details are maintained in [Apple External ID](APPLE_EXTERNAL_ID.md). Keep provider secrets out of mobile bundles, logs, and documentation.
- Native callback schemes and entitlements must match the selected mobile build and Entra registration.
- Google Contacts import has separate OAuth scopes and approval requirements. Successful Google sign-in does not establish that contact import is enabled.

## Deployment and verification

Apply member-session migration 024 before the coordinated Core/NLP/session-enabled mobile release. A working production deployment is the baseline; verify only intended changes using approved staging or production checks.

Verify sign-in, new-member registration, session restoration, sign-out/revocation, expired sessions, provider cancellation, callback handling, and account switching. Verify that unauthenticated member API calls are rejected and that environment-specific credentials are not reused across builds. Never log tokens, OTPs, or private profile data.

Build and device commands are maintained in the mobile repository README. Do not run local applications, builds, tests, migrations, or deployments without an explicit request.
