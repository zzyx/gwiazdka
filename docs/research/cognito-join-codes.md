# Join codes and months-long sessions with Amazon Cognito

Research for [issue #93](https://github.com/zzyx/gwiazdka/issues/93) (map: [#81 Move Gwiazdki to AWS](https://github.com/zzyx/gwiazdka/issues/81)). Researched 2026-12-17. All AWS pages were read on that date; AWS docs pages carry no "last updated" date, so the read date is the date of each claim.

**Short answer: Cognito fits, and the current Join code design carries over almost unchanged.**
- **Parent:** email + password, checked by a Next.js server action with `AdminInitiateAuth` / `ADMIN_USER_PASSWORD_AUTH`. This is the same shape as today's `signInWithPassword`.
- **Child (recommended):** keep Join codes in our own Postgres table exactly as today (`issue_join_code` / `redeem_join_code`). When a code redeems, the server sets a fresh random password on the child's Cognito user (`AdminSetUserPassword`, never shown or stored) and signs in with `ADMIN_USER_PASSWORD_AUTH` in the same request. No Lambda triggers, works on any feature plan, and can be emulated locally with moto.
- **Months-long sessions:** set the refresh token validity to its maximum, **10 years**. Cognito's refresh token lifetime is fixed from sign-in and rotation does not extend it, so the maximum is what makes the session last.
- **Cookies:** keep the tokens in `HttpOnly` cookies set by the server action and refreshed in `proxy.ts`. Re-set the cookies on every refresh, because browsers cap a cookie's lifetime at 400 days.
- **Cost:** free. Lite and Essentials both include 10,000 monthly active users (MAUs) free, with no 12-month end. A family is a handful of MAUs.
- **Local stand-in:** use **moto** in docker compose. It supports the admin flows above. LocalStack now needs an account, and its Cognito is a paid feature. cognito-local lacks `AdminRespondToAuthChallenge` and the custom-challenge triggers.

---

## 1. Parent: email + password

- **Sign-in identifier:** create the user pool with **alias attributes** (`AliasAttributes: ["email"]`), not username attributes. With alias attributes, every user has a fixed `username` and can *also* sign in with a verified email. That lets a child user exist with no email at all. With `UsernameAttributes: ["email"]`, every username must be an email, which would force placeholder emails on children as Supabase does today.
  - Two caveats from the same page:
    - *"After you create a user pool, you can't change this setting."*
    - *"If you select email address as an alias, Amazon Cognito doesn't accept a username that matches a valid email address format."* Child usernames like `child-<uuid>` are fine.
  - Source: https://docs.aws.amazon.com/cognito/latest/developerguide/user-pool-settings-attributes.html
  - Identify users by `sub`, not by a sign-in attribute: *"The fixed-value user identifier `sub` is the only consistent indicator of your user's identity."* — same page.
- **Server-side sign-in flow:** `AdminInitiateAuth` *"Starts sign-in for applications with a server-side component, for example a traditional web application."* Its `ADMIN_USER_PASSWORD_AUTH` flow is *"Server-side username-password authentication with the password sent directly in the request."* It needs IAM credentials: *"you must use IAM credentials to authorize requests"*. On Lambda, those come from the function's role.
  - Source: https://docs.aws.amazon.com/cognito-user-identity-pools/latest/APIReference/API_AdminInitiateAuth.html
  - The app client must list `ALLOW_ADMIN_USER_PASSWORD_AUTH` (and `ALLOW_REFRESH_TOKEN_AUTH`) in `ExplicitAuthFlows`. The default list is `ALLOW_REFRESH_TOKEN_AUTH`, `ALLOW_USER_SRP_AUTH`, `ALLOW_CUSTOM_AUTH`, so it has to be set explicitly. — https://docs.aws.amazon.com/cognito-user-identity-pools/latest/APIReference/API_CreateUserPoolClient.html
  - AWS's general advice is *"use SRP authentication for username and password authentication in custom-built applications"*. — https://docs.aws.amazon.com/cognito/latest/developerguide/user-pool-settings-client-apps.html
    - SRP protects the password from the *server*. Our server action already receives the password in a form post, as it does today with Supabase, so SRP adds nothing here.
- **Hide whether an account exists:** set `PreventUserExistenceErrors: ENABLED`. The default is `LEGACY`, which returns `UserNotFoundException`. — CreateUserPoolClient page above.
- **Parent emails (sign-up confirmation, forgot password):**
  - Cognito's default sender has a daily cap: *"For typical production environments, the default email limit is below the required delivery volume."*
  - A Frankfurt pool can send through SES in Frankfurt, N. Virginia, Oregon or Ireland.
  - This matters only if parents self-register or reset passwords by email.
  - Source: https://docs.aws.amazon.com/cognito/latest/developerguide/user-pool-email.html

## 2. Child: single-use Join code, no password to remember

The constraint from [`ios-pwa-persistent-child-session.md`](./ios-pwa-persistent-child-session.md) still holds: **the code must be redeemed inside the installed app**, and the session must be created in that same request, so its cookies land in the Home Screen app's cookie jar. Today `app/join/actions.ts` does exactly this with `generateLink` + `verifyOtp`. Three Cognito options:

### Option A — Custom auth challenge Lambda triggers (`CUSTOM_AUTH`)

- **How it works:** three Lambda triggers. *Define* *"Initiates a challenge sequence"*. *Create* *"Issues the question"*. *Verify* *"Knows the expected answer and compares it"*. *"Successful authentication happens when the define auth challenge function … returns `IssueTokens`."*
  - The server would call `AdminInitiateAuth` with `CUSTOM_AUTH` and `USERNAME`, then `AdminRespondToAuthChallenge` with `ANSWER` set to the code.
  - To skip the password step: *"initiate sign-in with the `AuthParameters` map including `CHALLENGE_NAME: CUSTOM_CHALLENGE`."*
  - Source: https://docs.aws.amazon.com/cognito/latest/developerguide/user-pool-lambda-challenge.html
- **Requirements:**
  - The app client needs `ALLOW_CUSTOM_AUTH`.
  - *"All three triggers must be assigned to the user pool."* — same page
  - Available on every plan: *"Password, custom, refresh-token, and SRP authentication … Lite + Essentials + Plus"*. — https://docs.aws.amazon.com/cognito/latest/developerguide/cognito-sign-in-feature-plans.html
  - The challenge session lasts 3–15 minutes (`AuthSessionValidity`). — CreateUserPoolClient page
- **Costs:**
  - Three more Lambda functions to deploy, test and version.
  - The Verify trigger must reach the Join code store, either the database or a shared secret.
  - None of the local emulators runs these triggers (see §6).

### Option B — Server redeems the code, then admin password sign-in with a throwaway password (**recommended**)

1. **Parent adds a child.**
   - The server calls `AdminCreateUser` with `Username: child-<uuid>`, no email, and the invitation message suppressed.
   - It stores the Cognito `sub` on `children.user_id`.
2. **Code issue and redeem stay in Postgres, unchanged** (`issue_join_code`, `redeem_join_code`): hashed, single use, 15 minutes.
3. **Child types the code in the installed app.** The server action:
   1. Redeems the code (no row means a generic error, as today).
   2. Calls `AdminSetUserPassword` with a fresh 64-character random password and `Permanent: true`. The password is never logged or stored.
   3. Calls `AdminInitiateAuth` with `ADMIN_USER_PASSWORD_AUTH` and that password.
   4. Writes the returned tokens to `HttpOnly` cookies (§4) and redirects to `/`.
   - On `Permanent`: *"set a password that the user can immediately sign in with"* and the user's status *"becomes `Confirmed`."* — https://docs.aws.amazon.com/cognito-user-identity-pools/latest/APIReference/API_AdminSetUserPassword.html
- **Why recommended:**
  - It is a 1:1 port of today's `generateLink` + `verifyOtp` step.
  - The Join code logic and its tests stay in SQL.
  - No Lambda triggers. It works on Lite as well as Essentials.
  - moto can emulate every call it makes (§6).
- **Trade-off:** the child user technically has a password. It is random, never leaves the server, and is replaced at every redemption, so it is no weaker than the code itself.
  - Note that the password cannot be taken away later: *"You can't remove the password for a user who already has a password so that they can only sign in with passwordless methods."* — AdminSetUserPassword page
  - A move to Option A or passkeys later would keep the same user. Only the sign-in step would change.

### Option C — Built-in passwordless (Essentials `USER_AUTH` with `EMAIL_OTP` / `SMS_OTP` / passkeys)

- Essentials adds *"Passwordless sign-in with one-time codes"* and passkeys. — feature-plans page
- **Not a fit for Join codes:** the OTP goes to the child's own email or phone, which children don't have.
- **Keep in mind** passkeys as a later "re-connect without a parent" option, as Apple suggests for web apps (see the iOS research).

### Recommendation

**Option B.** Move to Option A only if we later want the child account to have no password at all. Both use the same user model and cookies, so the switch would be local to the join action.

## 3. Keeping an installed iOS PWA signed in for months

- **Range:** *"By default, the refresh token expires 30 days after your application user signs into your user pool. … you can set the application's refresh token expiration to any value between 60 minutes and 10 years."* — https://docs.aws.amazon.com/cognito/latest/developerguide/amazon-cognito-user-pools-using-the-refresh-token.html
  - In the API, `RefreshTokenValidity` goes up to 315,360,000 seconds (10 years).
  - Access and ID tokens are 1 hour by default, at most 1 day (86,400 s).
  - Source: https://docs.aws.amazon.com/cognito-user-identity-pools/latest/APIReference/API_CreateUserPoolClient.html
- **The window is fixed, not sliding:**
  - Rotation keeps the start date: *"Rotation reissues a refresh token within the same fixed validity window. It doesn't extend the window. … The session still expires 30 days after the first sign-in, not 30 days after the most recent rotation. To keep a user signed in past that window, they must reauthenticate."* — refresh-token page above
  - So unlike Supabase, which never expires refresh tokens, Cognito sessions end at the validity limit no matter how active the user is. **Set child and parent refresh validity to 10 years** (`RefreshTokenValidity: 3650`, unit `days`).
  - A child who is logged out (new phone, cleared data) is re-joined with a new Join code, as today.
- **Rotation: recommend off at first.**
  - Rotation is Essentials-only (*"Refresh token rotation … Essentials + Plus"* — feature-plans page). With rotation on, `REFRESH_TOKEN_AUTH` can't be used, and refresh must go through `GetTokensFromRefreshToken`. The retry grace period is at most 60 seconds.
  - Several requests from one PWA can arrive at once: parallel RSC fetches, or the app resuming. Each Lambda instance would then refresh separately. With rotation, the losers would hold a revoked token once the grace period passes.
  - Without rotation, *"the original refresh token remains valid"*, so there is no race.
  - AWS lists rotation as a *"security best practice"*. Revisit it once refresh is serialised through one cookie write.
- **Sign-out and revoke:**
  - Revoking one refresh token signs out one device.
  - `AdminUserGlobalSignOut` signs a user out of all devices (useful for "this phone was lost").
  - On Essentials, opt-in session tracking adds `AdminListUserSessions` / `AdminRevokeUserSession` per device.
  - Session tracking also caps a user at 20 active token sessions by default (max 100) and evicts the least recently used one. That is plenty for one child on one or two devices.
  - Sources: refresh-token page; https://docs.aws.amazon.com/cognito/latest/developerguide/managing-user-sessions.html
- **Client-side storage on iOS** is unchanged from the earlier research:
  - Home Screen apps keep their own cookie jar and are exempt from ITP's 7-day wipe.
  - Cookies need a real `Max-Age`, because session cookies were reported reset in iOS 17 Home Screen apps.

## 4. Session in HTTP-only cookies with Next.js 16 on Lambda

- **Where cookies can be set:** `cookies().set(...)` works only in a Server Function or Route Handler: *"HTTP does not allow setting cookies after streaming starts, so you must use `.set` in a Server Function or Route Handler."*
  - Options include `httpOnly`, `secure`, `sameSite` and `maxAge`.
  - Source: https://nextjs.org/docs/app/api-reference/functions/cookies (page dated 2026-11-23)
  - So the join and sign-in server actions write the cookies directly, as today.
- **Refresh in `proxy.ts`** (Next 16 renamed `middleware` to `proxy`; it *"defaults to using the Node.js runtime"*):
  - Proxy can read request cookies and set response cookies. — https://nextjs.org/docs/app/api-reference/file-conventions/proxy (page dated 2026-12-01)
  - If the access token is missing or near expiry, proxy calls `AdminInitiateAuth` with `REFRESH_TOKEN_AUTH`, sets the new access/ID token cookies on the response, and forwards them on the request.
  - AWS advises: *"use Amazon Cognito tokens for about 75% of the token lifetime, and only then retrieve new tokens."* — https://docs.aws.amazon.com/cognito/latest/developerguide/amazon-cognito-user-pools-using-tokens-caching-tokens.html
  - Proxy is not a security boundary: *"Always verify authentication and authorization inside each Server Function rather than relying on Proxy alone."* — proxy page. Server code still verifies the access-token JWT (signature against the pool's JWKS, `exp`, `client_id`) on every data access.
- **Cookie lifetime cap:** browsers cap `Max-Age`/`Expires` at **400 days** (RFC 6265bis: *"The user agent MUST limit the maximum value of the Max-Age attribute"* to 400 days; https://datatracker.ietf.org/doc/draft-ietf-httpbis-rfc6265bis/).
  - The refresh-token cookie has to be **re-set with a fresh 400-day `Max-Age` on each refresh** so an active child never reaches it.
  - A child idle for more than 400 days re-joins with a code.
- **Cookie size:** keep the refresh, access and ID tokens in separate cookies. Each must stay under the roughly 4 KB per-cookie limit. Turning on rotation or customising claims adds claims (`origin_jti`, `jti`) and grows the tokens. — https://docs.aws.amazon.com/cognito/latest/developerguide/amazon-cognito-user-pools-using-tokens-with-identity-providers.html
- **Recommended cookie settings:** `httpOnly: true`, `secure: true`, `sameSite: 'lax'`, `path: '/'`.
- **Amplify's Next.js adapter does not fit:**
  - Its HttpOnly server-side flow sends users to Cognito **managed login** pages and is marked *"experimental"*. — https://docs.amplify.aws/nextjs/build-a-backend/server-side-rendering/
  - Neither the Join code screen nor our own sign-in form fits that.
  - (npm `@aws-amplify/adapter-nextjs@1.8.2` declares `next >=13.5.0 <17.0.0`, so the version itself is fine.)
  - Use `@aws-sdk/client-cognito-identity-provider` directly. That is about the same amount of code as today's Supabase server client.

## 5. Free allowance and pricing (eu-central-1)

- **Free tier:** *"10,000 direct-sign-in MAUs per month per account or AWS organization"* for **Lite and Essentials**, none for Plus. *"The free tier does not automatically expire at the end of your 12-month AWS Free Tier term."* — https://aws.amazon.com/cognito/pricing/
- **What counts as a MAU:** a user is counted in a month when there is an identity operation for them: sign-in, **token refresh**, sign-out, attribute update, `AdminGetUser`, and so on. — pricing page
  - A family is a few MAUs, so **$0**.
- **Frankfurt rates beyond the free tier**, from the AWS public price list for `AmazonCognito` / `eu-central-1` (publication date 2026-11-19, https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonCognito/current/eu-central-1/index.json). These match the US rates on the pricing page.

  | Plan | USD per MAU |
  |---|---|
  | Lite | 0.0055 (first 90k), then 0.0046 |
  | Essentials | 0.015 |
  | Plus | 0.020 (no free tier) |

- **Default plan:** *"The default plan selection for new user pools is Essentials."* Plans can be switched at any time. — https://docs.aws.amazon.com/cognito/latest/developerguide/cognito-sign-in-feature-plans.html
- **Recommendation: Essentials.** It costs the same as Lite at our scale ($0) and keeps open rotation, per-device session revoke and passkeys.

## 6. Local stand-in for docker compose

| Emulator | Fits Option B? | Notes |
|---|---|---|
| **moto** (`motoserver/moto`, server mode) | **Yes** | See below |
| LocalStack | No (cost/licence) | See below |
| cognito-local (`jagregory/cognito-local`) | No | See below |

**moto** — the best fit for local development and CI.
- Implements `admin_create_user`, `admin_set_user_password`, `admin_initiate_auth`, `admin_user_global_sign_out` and `admin_disable_user`.
- `admin_initiate_auth` handles `ADMIN_USER_PASSWORD_AUTH`, `ADMIN_NO_SRP_AUTH`, `REFRESH_TOKEN_AUTH` and `REFRESH_TOKEN` (moto source `moto/cognitoidp/models.py`). `CUSTOM_AUTH` is accepted only on non-admin `initiate_auth`, with no trigger support.
- `get_tokens_from_refresh_token` is **not** implemented, which is another reason to keep rotation off.
- *"Moto mocks the JWK uris."*
- Server mode needs an `Authorization` header with a `cognito-idp` credential scope to route requests.
- Sources: https://docs.getmoto.org/en/latest/docs/services/cognito-idp.html ; https://github.com/getmoto/moto/blob/master/moto/cognitoidp/models.py

**LocalStack**
- Cognito is *"available starting with the Base plan"*. — https://docs.localstack.cloud/aws/services/cognito-idp/
- Since March 2026 the image *"will require authentication via an auth token"*. The free tier *"is intended for non-commercial use"* and offers the old community services. — https://blog.localstack.cloud/the-road-ahead-for-localstack/ (published 2025-12-18, updated 2026-03-17)
- Its docs list no custom-challenge triggers.

**cognito-local**
- *"Only `USER_PASSWORD_AUTH` flow is supported"*. `AdminInitiateAuth` is partial and `AdminRespondToAuthChallenge` is not supported.
- Define/Create/Verify auth-challenge triggers are listed as unsupported.
- Last push 2026-05-21, not archived.
- Source: https://github.com/jagregory/cognito-local

**Limits common to all of them:**
- None runs custom auth challenge triggers. Option A could only be tested against a real dev user pool.
- None reproduces Cognito's token-validity edge cases or feature-plan checks.
- So keep one end-to-end check (Join code → signed in → refresh) against the **dev** user pool in CI, and use moto for local and unit work.

## 7. Suggested follow-up tickets

1. **Infra:** dev and prod user pools in eu-central-1.
   - Essentials plan, `AliasAttributes: ["email"]`.
   - One confidential app client with `ExplicitAuthFlows: [ALLOW_ADMIN_USER_PASSWORD_AUTH, ALLOW_REFRESH_TOKEN_AUTH]`.
   - Refresh validity 10 years, access/ID tokens 1 hour, `PreventUserExistenceErrors: ENABLED`, rotation off.
   - Lambda role allowed `cognito-idp:AdminInitiateAuth`, `AdminCreateUser`, `AdminSetUserPassword`, `AdminUserGlobalSignOut` on that pool only.
2. **Auth module:** a small server-only `lib/auth` module that wraps the Cognito SDK (sign in, redeem-and-sign-in, refresh, verify JWT, sign out) behind one interface, with moto in docker compose for local runs.
3. **Port parent sign-in / sign-out** (`app/sign-in/actions.ts`). Sign-out revokes only this device's refresh token, keeping today's `scope: "local"` behaviour.
4. **Port the Join flow** (`app/join/actions.ts`) to Option B, and create the Cognito user when a parent adds a child.
5. **`proxy.ts` refresh:** re-set cookies with `Max-Age` 400 days, and verify the JWT in server code.
6. **Migration:** create Cognito users for existing parents and children, and keep `children.user_id` pointing at the new `sub`.
   - Parents would need a password reset, or a just-in-time import through the user-migration trigger.
   - Children re-join with a code.

## Could not verify

- **Whether `AdminSetUserPassword` revokes the user's existing refresh tokens.** The API page doesn't say.
  - If it doesn't, an older device stays signed in after a re-join. That matches today's behaviour, and `AdminUserGlobalSignOut` covers the "lost phone" case.
  - If it does, re-joining on a second device would log out the first. Check this on the dev pool before relying on multi-device children.
- **Whether moto's issued tokens verify** against its mocked JWKS with the same verifier code used for real Cognito (issuer URL and `kid`). Settle this with a short prototype.
- **The exact daily cap of Cognito's default email sender.** The email page defers to the Quotas page, which was not read.
- **Safari's handling of the 400-day cookie cap.** The cap comes from the RFC 6265bis draft. I did not find a WebKit statement confirming Safari enforces exactly 400 days.
- **The `AdminInitiateAuth` request-rate quota** (requests per second) for a burst of proxy refreshes. Not checked, but irrelevant at family scale.
