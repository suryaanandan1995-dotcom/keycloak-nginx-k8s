# Keycloak SSO on Kubernetes (OIDC + NGINX)

> Enterprise Single Sign-On for your Kubernetes apps — Keycloak as the OIDC Identity Provider, NGINX ingress + oauth2-proxy enforcing authentication at the edge.

[![Keycloak](https://img.shields.io/badge/Keycloak-IdP-4D4D4D?style=flat-square&logo=keycloak&logoColor=white)](https://www.keycloak.org/)
[![NGINX](https://img.shields.io/badge/NGINX-Ingress-009639?style=flat-square&logo=nginx&logoColor=white)](https://kubernetes.github.io/ingress-nginx/)
[![Helm](https://img.shields.io/badge/Helm-Charts-0F1689?style=flat-square&logo=helm&logoColor=white)](https://helm.sh/)
[![Kubernetes](https://img.shields.io/badge/Kubernetes-1.27%2B-326CE5?style=flat-square&logo=kubernetes&logoColor=white)](https://kubernetes.io/)
[![OIDC](https://img.shields.io/badge/OIDC-OpenID%20Connect-F78C40?style=flat-square&logo=openid&logoColor=white)](https://openid.net/connect/)
[![CI](https://img.shields.io/github/actions/workflow/status/suryaanandan1995-dotcom/keycloak-nginx-k8s/ci.yml?branch=main&label=CI&style=flat-square&logo=githubactions&logoColor=white)](https://github.com/suryaanandan1995-dotcom/keycloak-nginx-k8s/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow?style=flat-square)](LICENSE)

## Overview

This repository provides a production-shaped reference for adding **enterprise Single Sign-On (SSO)** to applications running on Kubernetes. [Keycloak](https://www.keycloak.org/) acts as the central **OpenID Connect (OIDC) Identity Provider (IdP)**, while the [NGINX ingress controller](https://kubernetes.github.io/ingress-nginx/) — together with [oauth2-proxy](https://oauth2-proxy.github.io/oauth2-proxy/) — enforces authentication at the edge **before** a single request reaches your upstream application.

Everything is packaged as **Helm** so the whole stack is repeatable, versioned, and CI-validated:

- `helm/keycloak` — a values overlay over the upstream Bitnami Keycloak chart, plus a realm/client ConfigMap that provisions a ready-to-use demo realm.
- `helm/nginx` — a values overlay over the upstream `ingress-nginx` chart, plus an oauth2-proxy deployment and an ingress wired with `auth-url` / `auth-signin` annotations.
- `k8s/sample-app.yaml` — a tiny protected workload to prove the whole flow end to end.

## The Problem It Solves

Most teams re-implement login in every microservice: passwords, session cookies, token validation, password resets, MFA. That is duplicated effort, an inconsistent user experience, and a large, fragmented attack surface.

This stack solves that by **externalizing authentication**:

- **One login, every app.** Users authenticate once against Keycloak and get SSO across all protected apps behind the ingress.
- **Apps stay auth-free.** The sample app contains *zero* authentication code — NGINX `auth_request` + oauth2-proxy gate traffic before it arrives.
- **Centralized identity & policy.** Users, roles, MFA, password policy, social/LDAP federation, and token lifetimes all live in Keycloak.
- **Standards-based.** Pure OIDC/OAuth2 — no proprietary glue. Swap in Okta, Auth0, or Azure AD by changing the issuer URL.
- **GitOps-friendly.** Realm, clients, ingress, and proxy are declarative and reproducible.

## Architecture

![Architecture](docs/architecture.png)

The request path:

1. A user hits a protected host through the **NGINX ingress controller**.
2. The ingress `auth-url` annotation issues an internal **`auth_request`** sub-request to **oauth2-proxy**.
3. If there is no valid session, oauth2-proxy redirects the browser (via the `auth-signin` annotation) to **Keycloak** to complete the **OIDC Authorization Code flow**.
4. Keycloak authenticates the user and returns an authorization code; oauth2-proxy exchanges it for **ID/access tokens**, validates them, and sets an encrypted session cookie.
5. On subsequent requests the `auth_request` succeeds, and NGINX forwards the request to the **upstream app**, optionally injecting identity headers (`X-Auth-Request-User`, `X-Auth-Request-Email`).

> The diagram above is rendered from the editable source at [`docs/architecture.drawio`](docs/architecture.drawio) — open it with [draw.io / diagrams.net](https://app.diagrams.net) to modify.

## Tech Stack

| Layer | Technology | Role |
|-------|-----------|------|
| Identity Provider | [Keycloak](https://www.keycloak.org/) | OIDC/OAuth2 IdP, realm & client management, MFA, federation |
| Edge auth gateway | [oauth2-proxy](https://oauth2-proxy.github.io/oauth2-proxy/) | OIDC relying party; handles login redirect & session cookie |
| Ingress | [ingress-nginx](https://kubernetes.github.io/ingress-nginx/) | Edge routing + `auth_request` enforcement via annotations |
| Packaging | [Helm](https://helm.sh/) | Versioned, repeatable deploys with chart dependencies |
| Platform | [Kubernetes](https://kubernetes.io/) 1.27+ | Orchestration |
| Database | [PostgreSQL](https://www.postgresql.org/) | Keycloak persistence (Bitnami subchart) |
| Protocol | [OpenID Connect](https://openid.net/connect/) | Authentication standard on top of OAuth2 |
| TLS | [cert-manager](https://cert-manager.io/) *(optional)* | Automated certificate issuance |

## Repository Structure

```text
keycloak-nginx-k8s/
├── README.md
├── LICENSE
├── install.sh                       # one-shot installer helper
├── .gitignore
├── .github/
│   └── workflows/
│       └── ci.yml                   # lint + template both charts, kubeconform raw yaml
├── helm/
│   ├── keycloak/
│   │   ├── Chart.yaml               # depends on bitnami/keycloak
│   │   ├── values.yaml              # admin secret ref, postgres, ingress TLS, realm import
│   │   └── templates/
│   │       └── keycloak-realm.yaml  # ConfigMap: demo realm + OIDC client
│   └── nginx/
│       ├── Chart.yaml               # depends on ingress-nginx
│       ├── values.yaml              # ingress-nginx config + oauth2-proxy values
│       └── templates/
│           ├── oauth2-proxy.yaml    # Deployment + Service + Secret for oauth2-proxy
│           └── ingress.yaml         # protected ingress w/ auth-url & auth-signin
├── k8s/
│   └── sample-app.yaml              # protected demo workload (no auth code)
└── docs/
    ├── oidc-flow.md                 # OIDC Authorization Code flow walkthrough
    └── architecture.drawio          # editable architecture diagram source
```

## Prerequisites

- A running **Kubernetes cluster** (v1.27+), with `kubectl` configured.
- **Helm** v3.12+.
- **ingress-nginx** — installed by `helm/nginx`, or already present in the cluster.
- A **DNS / hosts entry** for the demo hostnames pointing at your ingress IP, e.g.:
  ```text
  <INGRESS_IP>  keycloak.example.com  app.example.com  auth.example.com
  ```
- **cert-manager** *(optional)* for automatic TLS. Without it, supply your own TLS secret or use the self-signed defaults.

## Quickstart

```bash
# 1. Add the upstream Helm repos
helm repo add bitnami https://charts.bitnami.com/bitnami
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx
helm repo add oauth2-proxy https://oauth2-proxy.github.io/manifests
helm repo update

# 2. Build chart dependencies (pulls the subcharts into charts/)
helm dependency build helm/keycloak
helm dependency build helm/nginx

# 3. Create the Keycloak admin secret (never commit real creds!)
kubectl create namespace sso
kubectl -n sso create secret generic keycloak-admin \
  --from-literal=admin-password="$(openssl rand -base64 24)"

# 4. Install Keycloak (imports the demo realm + OIDC client on first boot)
helm upgrade --install keycloak helm/keycloak -n sso --wait

# 5. Create the oauth2-proxy client secret + cookie secret
kubectl -n sso create secret generic oauth2-proxy \
  --from-literal=client-secret="demo-client-secret-change-me" \
  --from-literal=cookie-secret="$(openssl rand -base64 32 | head -c 32 | base64)"

# 6. Install ingress-nginx + oauth2-proxy + the protected ingress
helm upgrade --install nginx helm/nginx -n sso --wait

# 7. Deploy the sample protected app
kubectl apply -n sso -f k8s/sample-app.yaml

# 8. Browse to https://app.example.com — you are redirected to Keycloak.
#    Log in as the seeded demo user, then land on the protected app.
```

> A scripted version of all the above lives in [`install.sh`](install.sh). Run `./install.sh` to provision everything in one go.

**Seeded demo credentials** (from the imported realm — change before any real use):

| Field | Value |
|-------|-------|
| Realm | `demo` |
| Client ID | `oauth2-proxy` |
| Demo user | `demo-user` / `demo-password` |

## OIDC Flow

The full Authorization Code flow — every redirect, token exchange, and `auth_request` round-trip — is documented in [`docs/oidc-flow.md`](docs/oidc-flow.md).

## CI/CD

The [`ci.yml`](.github/workflows/ci.yml) GitHub Actions workflow runs on every push and pull request to `main`:

- Checks out the repo (`actions/checkout@v4`).
- Sets up Helm (`azure/setup-helm@v4`).
- Runs `helm dependency build`, then **`helm lint`** and **`helm template`** for both `helm/keycloak` and `helm/nginx`.
- Validates any raw Kubernetes manifests under `k8s/` with **kubeconform**.

This guarantees the charts always render and the manifests stay schema-valid before they ever reach a cluster.

## License

Released under the [MIT License](LICENSE).

## Author

**Surya** — DevSecOps + AI Infrastructure Engineer

- Email: [suryaanandan1995@gmail.com](mailto:suryaanandan1995@gmail.com)
- LinkedIn: [https://www.linkedin.com/in/surya-devsecops/](https://www.linkedin.com/in/surya-devsecops/)
