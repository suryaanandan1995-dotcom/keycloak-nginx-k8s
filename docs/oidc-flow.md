# OIDC Authorization Code Flow — Keycloak + NGINX + oauth2-proxy

This document walks through exactly what happens when a user requests a
protected application served behind the NGINX ingress, with Keycloak as the
OpenID Connect (OIDC) Identity Provider and oauth2-proxy as the relying party.

## Actors

| Actor | Role |
|-------|------|
| **Browser** | The end user's user-agent. |
| **NGINX ingress** | Edge router. Runs an `auth_request` sub-request before proxying to the app. |
| **oauth2-proxy** | OIDC relying party. Owns the session cookie and the token exchange. |
| **Keycloak** | OIDC Identity Provider (the `/realms/demo` issuer). |
| **Sample app** | Upstream workload. Does no auth; trusts injected headers. |

## Step-by-step

```
 1. GET https://app.example.com/                Browser ─────────────► NGINX
 2. auth_request → GET /oauth2/auth              NGINX ──────────────► oauth2-proxy
 3. 401 (no valid session cookie)                oauth2-proxy ───────► NGINX
 4. 302 → auth-signin (/oauth2/start)            NGINX ──────────────► Browser
 5. GET /oauth2/start                            Browser ────────────► oauth2-proxy
 6. 302 → Keycloak /authorize?... (PKCE, state)  oauth2-proxy ───────► Browser
 7. GET /realms/demo/.../auth                    Browser ────────────► Keycloak
 8. User logs in (credentials / MFA)             Browser ◄──────────► Keycloak
 9. 302 → /oauth2/callback?code=...&state=...    Keycloak ───────────► Browser
10. GET /oauth2/callback?code=...                Browser ────────────► oauth2-proxy
11. POST /token  (code → id+access token)        oauth2-proxy ───────► Keycloak
12. Validate ID token signature/claims;          oauth2-proxy
    set encrypted session cookie
13. 302 → original URL (rd)                      oauth2-proxy ───────► Browser
14. GET https://app.example.com/  (with cookie)  Browser ────────────► NGINX
15. auth_request → /oauth2/auth → 202 Accepted   NGINX ◄────────────► oauth2-proxy
16. proxy to upstream + identity headers         NGINX ──────────────► Sample app
17. 200 OK response                              Sample app ─────────► Browser
```

## How the NGINX annotations drive this

The protected ingress (`helm/nginx/templates/ingress.yaml`) carries:

- **`nginx.ingress.kubernetes.io/auth-url`** → `https://auth.example.com/oauth2/auth`
  NGINX issues an internal sub-request here for **every** request. A `2xx`
  means "allow"; a `401` means "not authenticated".
- **`nginx.ingress.kubernetes.io/auth-signin`** → `https://auth.example.com/oauth2/start?rd=$escaped_request_uri`
  On a `401`, NGINX redirects the browser here. The `rd` param preserves the
  originally requested URL so the user lands back where they started.
- **`nginx.ingress.kubernetes.io/auth-response-headers`** → `X-Auth-Request-User, X-Auth-Request-Email, X-Auth-Request-Groups, Authorization`
  After a successful auth, these headers from oauth2-proxy's response are
  copied onto the upstream request — that is how the app learns *who* the user
  is without doing any authentication itself.

## Tokens & claims

- oauth2-proxy requests the `openid profile email` scopes.
- The realm's `groups` protocol mapper (see `keycloak-realm.yaml`) adds a
  `groups` claim to the ID/access token, surfaced as `X-Auth-Request-Groups`.
- Access token lifespan is 5 minutes; SSO session idle timeout is 30 minutes
  (configurable in the realm JSON). oauth2-proxy transparently refreshes the
  session cookie.

## Why this design

- **Defense in depth at the edge** — unauthenticated traffic never reaches the
  app pod.
- **Single sign-on** — the `.example.com` cookie domain means one login covers
  every protected host in the realm.
- **Portable** — point `oidc-issuer-url` at any compliant IdP (Okta, Auth0,
  Azure AD, Google) and the same plumbing works unchanged.

See the [architecture diagram](architecture.drawio) for the component view.
