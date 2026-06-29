#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# install.sh — provision the full Keycloak + NGINX OIDC SSO stack.
#
# Idempotent helper that wires together everything described in the README
# Quickstart. Override defaults via environment variables, e.g.:
#
#   NAMESPACE=sso KEYCLOAK_HOST=keycloak.example.com ./install.sh
#
# Requires: kubectl, helm, openssl.
# ---------------------------------------------------------------------------
set -euo pipefail

# --- Config (override via env) ---------------------------------------------
NAMESPACE="${NAMESPACE:-sso}"
KEYCLOAK_RELEASE="${KEYCLOAK_RELEASE:-keycloak}"
NGINX_RELEASE="${NGINX_RELEASE:-nginx}"
CLIENT_SECRET="${CLIENT_SECRET:-demo-client-secret-change-me}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

log() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

# --- Preflight -------------------------------------------------------------
for bin in kubectl helm openssl; do
  command -v "$bin" >/dev/null 2>&1 || die "'$bin' is required but not on PATH."
done

# --- 1. Helm repos ---------------------------------------------------------
log "Adding/updating Helm repositories"
helm repo add bitnami https://charts.bitnami.com/bitnami >/dev/null 2>&1 || true
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx >/dev/null 2>&1 || true
helm repo add oauth2-proxy https://oauth2-proxy.github.io/manifests >/dev/null 2>&1 || true
helm repo update >/dev/null

# --- 2. Chart dependencies -------------------------------------------------
log "Building chart dependencies"
helm dependency build "${SCRIPT_DIR}/helm/keycloak"
helm dependency build "${SCRIPT_DIR}/helm/nginx"

# --- 3. Namespace ----------------------------------------------------------
log "Ensuring namespace '${NAMESPACE}' exists"
kubectl get namespace "${NAMESPACE}" >/dev/null 2>&1 || kubectl create namespace "${NAMESPACE}"

# --- 4. Secrets ------------------------------------------------------------
log "Creating Keycloak admin secret (if absent)"
if ! kubectl -n "${NAMESPACE}" get secret keycloak-admin >/dev/null 2>&1; then
  kubectl -n "${NAMESPACE}" create secret generic keycloak-admin \
    --from-literal=admin-password="$(openssl rand -base64 24)"
fi

log "Creating oauth2-proxy secret (if absent)"
if ! kubectl -n "${NAMESPACE}" get secret oauth2-proxy >/dev/null 2>&1; then
  COOKIE_SECRET="$(openssl rand -base64 32 | head -c 32 | base64)"
  kubectl -n "${NAMESPACE}" create secret generic oauth2-proxy \
    --from-literal=client-secret="${CLIENT_SECRET}" \
    --from-literal=cookie-secret="${COOKIE_SECRET}"
fi

# --- 5. Install Keycloak ---------------------------------------------------
log "Installing/upgrading Keycloak (imports demo realm on first boot)"
helm upgrade --install "${KEYCLOAK_RELEASE}" "${SCRIPT_DIR}/helm/keycloak" \
  --namespace "${NAMESPACE}" --wait --timeout 10m

# --- 6. Install NGINX + oauth2-proxy + protected ingress -------------------
log "Installing/upgrading ingress-nginx + oauth2-proxy"
helm upgrade --install "${NGINX_RELEASE}" "${SCRIPT_DIR}/helm/nginx" \
  --namespace "${NAMESPACE}" --wait --timeout 10m

# --- 7. Deploy the sample protected app ------------------------------------
log "Deploying sample protected app"
kubectl apply -n "${NAMESPACE}" -f "${SCRIPT_DIR}/k8s/sample-app.yaml"

log "Done. Browse to https://app.example.com (ensure DNS/hosts points at the ingress)."
log "Log in with the seeded demo user: demo-user / demo-password (CHANGE for real use)."
