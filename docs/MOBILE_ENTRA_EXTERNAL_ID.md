# Mobile sign-up and sign-in with Microsoft Entra External ID

This runbook is for the OLGA React Native/Expo application. The current implementation uses one Microsoft-hosted, browser-delegated user flow for Email OTP, Google, and Apple. The mobile application must never receive provider credentials or generate, send, log, persist, or validate OTP values itself.

The mobile source code is not in this repository, so client-side changes must be completed in the mobile repository. `bootstrap/external-directory` enables **Allow public client flows** and **Enable native authentication** on the mobile registration. These settings permit native authentication; they do not convert an `expo-auth-session` browser flow into an in-app flow. Until the mobile client implements Microsoft's native authentication SDK or API, Email OTP, Google, and Apple remain browser-delegated. The infrastructure values shown here are the tested `dev` values. Production must use its own tenant, registrations, user flow, build configuration, and redirect scheme; do not copy the dev values into a production build.

## 1. Use the dev runtime values

Add these non-secret values to the mobile app's dev environment:

```dotenv
EXPO_PUBLIC_ENVIRONMENT=dev
EXPO_PUBLIC_ENTRA_CLIENT_ID=e8db01a0-3a93-48e0-86fa-68123e026088
EXPO_PUBLIC_ENTRA_TENANT_ID=d6b05a66-a3b7-442c-b56f-d4d7a9e154ba
EXPO_PUBLIC_ENTRA_AUTHORITY=https://olgaconnectdev.ciamlogin.com/
EXPO_PUBLIC_ENTRA_REDIRECT_URI=olga-dev://auth
EXPO_PUBLIC_OLGA_API_SCOPE=api://733db389-f55d-4a33-8cd6-18a14393e3d9/access_as_user
```

These values are public identifiers, not credentials. Never add a client secret to a mobile build. Keep OTPs, authorization codes, access tokens, refresh tokens, and Microsoft Graph credentials out of `EXPO_PUBLIC_*` variables.

For future environments, obtain the values from the matching infrastructure deployment:

```powershell
terraform output EXPO_PUBLIC_ENTRA_CLIENT_ID
terraform output EXPO_PUBLIC_ENTRA_TENANT_ID
terraform output EXPO_PUBLIC_ENTRA_AUTHORITY
terraform output EXPO_PUBLIC_ENTRA_REDIRECT_URI
terraform output EXPO_PUBLIC_OLGA_API_SCOPE
```

Run those commands from an already initialized root Terraform working directory for the required environment. Do not mix outputs from different states.

## 2. Register the native callback in Expo

The native application must claim the same URI scheme that is registered in Entra. For dev, add the scheme to `app.json`:

```json
{
  "expo": {
    "scheme": "olga-dev",
    "plugins": ["expo-secure-store"]
  }
}
```

Keep the mobile project's existing `ios.bundleIdentifier`, `android.package`, and other Expo settings. The resulting callback must be exactly `olga-dev://auth`.

Treat the callback as an exact, case-sensitive value. The canonical dev callback has **no trailing slash**: do not substitute `olga-dev://auth/`. In Entra, verify it under **App registrations** > **olga_mobile_dev** > **Authentication** > **Mobile and desktop applications** (or `publicClient.redirectUris` in the manifest). In iOS/Expo, register the `olga-dev` URL scheme and pass the exact canonical callback in the authorization request. Do not register this custom callback in Apple Developer; Apple returns to Entra through separate HTTPS federation URLs.

Use an Expo development build or a standalone app to test the native callback. Expo Go generates an `exp://` callback instead of claiming `olga-dev://`, so it is not the correct end-to-end test for this registration.

## 3. Add the mobile dependencies

From the mobile repository, install the Expo-compatible packages:

```bash
npx expo install expo-auth-session expo-crypto expo-web-browser expo-secure-store
```

`expo-auth-session` opens the Microsoft-hosted page and manages state and PKCE. `expo-secure-store` stores session tokens using platform-protected storage. No OTP package and no email provider are required.

## 4. Create and validate the auth configuration

Create a small configuration module such as `src/auth/entraConfig.ts`:

```ts
const required = (value: string | undefined, name: string): string => {
  if (!value) throw new Error(`Missing required mobile setting: ${name}`);
  return value;
};

export const entraConfig = {
  clientId: required(
    process.env.EXPO_PUBLIC_ENTRA_CLIENT_ID,
    'EXPO_PUBLIC_ENTRA_CLIENT_ID',
  ),
  tenantId: required(
    process.env.EXPO_PUBLIC_ENTRA_TENANT_ID,
    'EXPO_PUBLIC_ENTRA_TENANT_ID',
  ),
  authority: required(
    process.env.EXPO_PUBLIC_ENTRA_AUTHORITY,
    'EXPO_PUBLIC_ENTRA_AUTHORITY',
  ),
  redirectUri: required(
    process.env.EXPO_PUBLIC_ENTRA_REDIRECT_URI,
    'EXPO_PUBLIC_ENTRA_REDIRECT_URI',
  ),
  apiScope: required(
    process.env.EXPO_PUBLIC_OLGA_API_SCOPE,
    'EXPO_PUBLIC_OLGA_API_SCOPE',
  ),
};

if (!['dev', 'prd'].includes(process.env.EXPO_PUBLIC_ENVIRONMENT ?? '')) {
  throw new Error('EXPO_PUBLIC_ENVIRONMENT must be dev or prd');
}

if (process.env.EXPO_PUBLIC_ENVIRONMENT === 'dev' &&
    entraConfig.redirectUri !== 'olga-dev://auth') {
  throw new Error('The dev build must use olga-dev://auth');
}
```

Set `EXPO_PUBLIC_ENVIRONMENT=dev` in the dev build. When production is provisioned, add an explicit `prd` branch with the production redirect URI. Never silently fall back to production values.

The dev OpenID issuer and discovery document are:

```text
https://olgaconnectdev.ciamlogin.com/d6b05a66-a3b7-442c-b56f-d4d7a9e154ba/v2.0
https://olgaconnectdev.ciamlogin.com/d6b05a66-a3b7-442c-b56f-d4d7a9e154ba/v2.0/.well-known/openid-configuration
```

Let the library read the authorization, token, and logout endpoints from the discovery document. Do not build those endpoints with the management tenant ID `9972baa6-9591-43d7-8b13-59da8e6f1a72`; that is not the customer External ID tenant.

## 5. Implement the browser-delegated login

Create a hook such as `src/auth/useEntraLogin.ts`. The PKCE code exchange and secure-storage steps are explicit:

```ts
import { useEffect, useMemo, useRef, useState } from 'react';
import * as AuthSession from 'expo-auth-session';
import * as SecureStore from 'expo-secure-store';
import * as WebBrowser from 'expo-web-browser';
import { entraConfig } from './entraConfig';

WebBrowser.maybeCompleteAuthSession();

const SESSION_KEY = 'olga.entra.session';

export type EntraLoginTarget = 'chooser' | 'google' | 'apple';

const domainHintByTarget: Partial<Record<EntraLoginTarget, string>> = {
  google: 'google',
  apple: 'apple',
};

export function useEntraLogin(target: EntraLoginTarget = 'chooser') {
  const [accessToken, setAccessToken] = useState<string | null>(null);
  const exchangedCode = useRef<string | null>(null);
  const domainHint = domainHintByTarget[target];
  const issuer = `${entraConfig.authority}${entraConfig.tenantId}/v2.0`;
  const discovery = AuthSession.useAutoDiscovery(issuer);
  const redirectUri = AuthSession.makeRedirectUri({
    native: entraConfig.redirectUri,
  });
  const scopes = useMemo(
    () => [
      'openid',
      'profile',
      'email',
      'offline_access',
      entraConfig.apiScope,
    ],
    [],
  );

  const [request, response, promptAsync] = AuthSession.useAuthRequest(
    {
      clientId: entraConfig.clientId,
      redirectUri,
      responseType: AuthSession.ResponseType.Code,
      scopes,
      usePKCE: true,
      ...(domainHint ? { extraParams: { domain_hint: domainHint } } : {}),
    },
    discovery,
  );

  useEffect(() => {
    if (response?.type !== 'success' || !response.params.code) return;
    if (!discovery || !request?.codeVerifier) return;
    if (exchangedCode.current === response.params.code) return;
    exchangedCode.current = response.params.code;

    void (async () => {
      const tokens = await AuthSession.exchangeCodeAsync(
        {
          clientId: entraConfig.clientId,
          code: response.params.code,
          redirectUri,
          extraParams: { code_verifier: request.codeVerifier },
        },
        discovery,
      );

      await SecureStore.setItemAsync(
        SESSION_KEY,
        JSON.stringify({
          accessToken: tokens.accessToken,
          refreshToken: tokens.refreshToken,
          idToken: tokens.idToken,
          issuedAt: tokens.issuedAt,
          expiresIn: tokens.expiresIn,
          tokenType: tokens.tokenType,
          scope: tokens.scope,
        }),
        { keychainAccessible: SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY },
      );

      setAccessToken(tokens.accessToken);
    })().catch(() => {
      // Show a generic login failure. Do not log the response, code, or tokens.
      setAccessToken(null);
    });
  }, [discovery, redirectUri, request?.codeVerifier, response]);

  return {
    accessToken,
    loginEnabled: Boolean(request && discovery),
    login: () => promptAsync(),
  };
}
```

Connect `login()` to the app's authentication buttons and disable a button while its `loginEnabled` is false. The Microsoft-hosted page presents Email OTP and the associated federated providers from the same environment-specific user flow.

### Mobile UI provider contract

No additional Expo environment placeholder is required for Apple or Google. In particular, do not add the Apple Service ID, Apple provider object ID, Team ID, Key ID, `.p8` key, Google client ID, or Google client secret to the mobile app. Those values belong to the provider-to-Entra configuration; the app continues to use only the existing Entra client ID, authority, redirect URI, and scopes from section 1.

The mobile team can use either one generic button or separate provider buttons:

| UI action | Hook target | Authorization request behavior |
| --- | --- | --- |
| **Sign up or sign in** | `useEntraLogin('chooser')` | No `domain_hint`; Entra displays Email OTP, Google, and Apple. |
| **Continue with Google** | `useEntraLogin('google')` | Adds `domain_hint=google` and Entra routes to Google. |
| **Continue with Apple** | `useEntraLogin('apple')` | Adds `domain_hint=apple` and Entra routes to Apple. |

The UI team owns the button components and styling. Each action calls the `login()` function returned by its corresponding hook target. Keep these routing targets unchanged and do not import or call a direct Apple or Google authentication SDK.

All three requests must retain the same Entra issuer, client ID, callback, scopes, state validation, PKCE exchange, secure storage, refresh, and sign-out implementation. `domain_hint` selects the upstream provider only; Apple must still be launched through Entra and must return through `olga-dev://auth`. There is no supported local-email `domain_hint` in this contract, so the generic route is used when the customer needs the hosted Email OTP option.

For Email OTP, new-customer sign-up and existing-customer sign-in follow this sequence:

1. The app opens the system browser.
2. The customer enters an email address on the Microsoft-hosted page.
3. For a new address, the customer selects **No account? Create one**.
4. Microsoft sends the code to that email address.
5. The customer enters the code on the Microsoft-hosted page.
6. Entra validates the code and redirects to `olga-dev://auth`.
7. `expo-auth-session` checks the returned OAuth state.
8. The app exchanges the authorization code with the PKCE verifier and no client secret.
9. The app stores the resulting tokens in `expo-secure-store`.

For Google, the customer selects Google on the hosted page or uses the accelerated Google button, completes authentication with Google, and returns through the same registered callback and PKCE exchange. The Google client secret belongs only to the server-side Entra identity-provider configuration; it must never be placed in the mobile application or its build environment.

Apple follows the same browser-delegated pattern: the customer selects Apple on the hosted page or uses the accelerated Apple action and returns through the existing Entra callback and PKCE exchange. Do not add the Apple `.p8` key or a direct Apple authentication integration to the mobile build. Google and Apple remain web flows even when an application later adopts native authentication for local accounts.

The Microsoft-hosted **Are you trying to sign in to olga_mobile_dev?** page is a security confirmation for the browser flow returning to a custom URI scheme; it is not the API consent page. The directory bootstrap already preauthorizes and grants the API scope. A successful native Email OTP flow avoids this browser page. Google and Apple still open a browser and may show it while the app uses `olga-dev://auth`. Removing it for those providers requires a separately designed, verified HTTPS Universal Link/App Link callback; enabling native authentication alone does not remove it.

The browser-delegated Email OTP experience includes Microsoft's **No account? Create one** step for a new address. Removing that step requires a separately designed and implemented native-authentication sign-up flow; it is not part of this `expo-auth-session` implementation. Native sign-in and sign-up use different protocol starts, and the `registration_required` capability concerns strong-authentication-method registration rather than automatic account creation for an unknown email.

In the current browser-delegated flow, do not render an OTP input in OLGA or intercept the OTP. If a future approved native-authentication implementation collects an OTP, keep it only in memory and submit it directly to Entra through a supported SDK or API. Never add a custom `/send-otp` or `/verify-otp` endpoint, and never put OTP or token values in logs, crash reports, analytics, Redux persistence, AsyncStorage, or SQLite.

## 6. Restore and refresh the session

On startup, read the secure session. If its access token is still fresh, keep it in memory. If it is expired and a refresh token exists, refresh it through the discovered token endpoint:

```ts
const refreshed = await AuthSession.refreshAsync(
  {
    clientId: entraConfig.clientId,
    refreshToken: stored.refreshToken,
    scopes: [
      'openid',
      'profile',
      'email',
      'offline_access',
      entraConfig.apiScope,
    ],
  },
  discovery,
);

const nextRefreshToken = refreshed.refreshToken ?? stored.refreshToken;
```

Write the refreshed session back to the same secure-store key, including `nextRefreshToken`. Microsoft can rotate refresh tokens, so always replace the stored value when a new one is returned. If refresh fails with an OAuth error, delete the local session and require an interactive login; do not loop indefinitely.

Treat the stable external identity as the combination of token issuer (`iss`) and subject (`sub`). Do not use email address, mobile number, or display name as proof of identity or as the permanent account key.

## 7. Send the access token to Core API

Add the access token only to authenticated-session requests:

```ts
const response = await fetch(`${coreApiUrl}/v1/...`, {
  headers: {
    Authorization: `Bearer ${accessToken}`,
    'Content-Type': 'application/json',
  },
});
```

Current MVP limitation: Core API does not yet validate this header, and Core API and NLP API remain directly callable without authentication. Entra External ID currently protects only the mobile sign-up/sign-in experience. Do not hide this limitation in the mobile UI or documentation, and do not treat a successful login as server-side authorization. The deferred enforcement work is recorded in [authentication and security runbook](CORE_CHAT_INFRASTRUCTURE.md#authentication-and-security).

## 8. Sign out

Sign-out must first delete every locally stored token and clear in-memory identity state:

```ts
await SecureStore.deleteItemAsync('olga.entra.session');
setAccessToken(null);
```

For a full Entra browser-session sign-out, open the `endSessionEndpoint` returned by discovery and return through an environment-specific registered post-logout URI. Do not hard-code a logout endpoint that was not returned by discovery. Local sign-out is still required even if browser-session sign-out fails.

## 9. Handle outcomes without leaking data

Handle these cases explicitly:

- `success`: exchange the code once, securely persist the session, and navigate into the app.
- `cancel`, `dismiss`, or browser close: keep the user signed out and allow retry.
- OAuth error: show a generic message and a retry button; record only a safe error category/correlation ID.
- callback mismatch: verify the build claims `olga-dev` and that the exact request URI is `olga-dev://auth`.
- missing refresh token: confirm that `offline_access` is requested; otherwise require interactive login after access-token expiry.

Never log the authorization response object because it can contain a code or tokens. Ensure HTTP/network inspectors, telemetry processors, and crash-report breadcrumbs redact the `Authorization` header and all token values.

## 10. End-to-end dev verification

Use a real development build on a device, then verify Email OTP and every configured federated provider:

Before testing, open **olga_mobile_dev** > **Authentication** and confirm **Allow public client flows** and **Enable native authentication** are enabled, and that the registered callback is exactly `olga-dev://auth`.

1. Start with no `olga.entra.session` secure-store entry.
2. Tap **Sign up or sign in with email**.
3. Confirm the browser host is exactly `olgaconnectdev.ciamlogin.com`.
4. Create a customer with an email address not previously used in this dev tenant.
5. Confirm Microsoft delivers the OTP and that OLGA never sees or logs it.
6. Complete the hosted form and confirm the browser returns to the mobile app instead of remaining on the `createuser` page.
7. Confirm an access token and refresh token were obtained without exposing their values in logs.
8. Decode tokens only in a safe local diagnostic tool and verify the tenant/issuer is the dev External ID tenant and the access-token audience is the dev API registration. Do not paste real tokens into tickets or shared websites.
9. Close and reopen the app; confirm the session restores from secure storage.
10. Exercise token refresh and confirm a rotated refresh token replaces the old one.
11. Sign out and confirm the secure-store entry is deleted.
12. Repeat with the same email address and confirm existing-customer sign-in succeeds.
13. Confirm cancel, incorrect/expired OTP, offline, and callback-error paths show safe retry behavior.
14. Start a fresh hosted session from **Continue with Google** (or select Google in the chooser), authenticate with an approved dev Google test identity, and confirm the same dev callback, issuer, audience, PKCE, secure-storage, refresh, and sign-out rules.
15. Start another fresh hosted session from **Continue with Apple** (or select Apple in the chooser), test both **Share My Email** and **Hide My Email**, and confirm the same callback and token-handling rules.
16. Confirm Email OTP, Google, and Apple remain visible in `olga_signup_signin_dev` and that no provider credential is present in the mobile bundle or environment.

The infrastructure-side dev objects expected by this test are:

| Object | Dev value |
| --- | --- |
| External tenant | `olga-connect-dev` |
| Tenant ID | `d6b05a66-a3b7-442c-b56f-d4d7a9e154ba` |
| User flow | `olga_signup_signin_dev` |
| Mobile registration | `olga_mobile_dev` / `e8db01a0-3a93-48e0-86fa-68123e026088` |
| API registration | `olga_api_dev` / `733db389-f55d-4a33-8cd6-18a14393e3d9` |
| Redirect URI | `olga-dev://auth` |

## 11. Production release gate

Do not produce a production build until the separate production External ID tenant and its independent Google and Apple providers, `olga_signup_signin_prd`, `olga_mobile_prd`, and `olga_api_prd` objects exist and have been tested. The production build must:

- accept only the production output set;
- claim only the production redirect scheme (currently planned as `olga://auth`);
- contain no dev tenant, client, scope, callback, token, or customer data;
- fail its build/config validation when any production value is missing;
- use the same browser-delegated Authorization Code with PKCE flow and secure-storage rules; and
- contain no provider private credential and use only the Google and Apple providers configured in the prd external tenant.

Production infrastructure execution remains manual-only. Creating the dev setup does not create or modify the production tenant.

## 12. Mobile team handoff checklist

Before the mobile change is marked complete, confirm that:

- the app uses the browser-delegated Entra flow implemented in this runbook for Email OTP, Google, and Apple;
- the dev build claims `olga-dev://auth` and does not contain a production callback;
- the app requests `openid`, `profile`, `email`, `offline_access`, and the dev `access_as_user` scope, and contains no mobile client secret;
- a dedicated **Continue with Apple** button, when present, sends `domain_hint=apple` to the existing Entra authorization endpoint rather than invoking Apple directly;
- no Apple Service ID, provider object ID, Team ID, Key ID, or `.p8` key is included in mobile source, environment variables, or build configuration;
- new-customer sign-up and existing-customer sign-in both complete on a physical device;
- Email OTP, Google, and Apple complete through the matching environment's hosted user flow;
- access, refresh, and ID tokens are stored only in OS-backed secure storage or kept in memory;
- refresh-token rotation replaces the previous stored refresh token;
- sign-out removes all local token material;
- logs, analytics, crash reports, screenshots, and support tickets contain no OTP, authorization code, or token value;
- Core API requests can include the Bearer token, while the team acknowledges that the API does not yet validate it; and
- the pull request records the tested platform, build version, test date, and sanitized result without including customer data.

## References

- [Expo AuthSession](https://docs.expo.dev/versions/latest/sdk/auth-session/)
- [Expo authentication guide](https://docs.expo.dev/guides/authentication/)
- [Expo SecureStore](https://docs.expo.dev/versions/latest/sdk/securestore/)
- [Microsoft Entra External ID identity providers and issuer acceleration](https://learn.microsoft.com/en-us/entra/external-id/customers/concept-authentication-methods-customers)
- [Microsoft Entra authentication approach comparison](https://learn.microsoft.com/en-us/entra/external-id/customers/concept-choose-authentication-approach)
- [Microsoft Entra External ID endpoint formats](https://learn.microsoft.com/en-us/entra/external-id/customers/how-to-custom-url-domain#configure-your-applications)
- [Microsoft Entra native authentication](https://learn.microsoft.com/en-us/entra/identity-platform/concept-native-authentication)
- [Microsoft Entra native authentication challenge types and capabilities](https://learn.microsoft.com/en-us/entra/identity-platform/concept-native-authentication-challenge-types)
- [Microsoft Entra native authentication API](https://learn.microsoft.com/en-us/entra/identity-platform/reference-native-authentication-api)
