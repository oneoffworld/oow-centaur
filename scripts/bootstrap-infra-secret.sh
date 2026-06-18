#!/usr/bin/env bash
# Create the centaur-infra-env Secret + firewall CA for an env-secret-source
# deploy (no 1Password). Idempotent: leaves existing secrets untouched.
#
# Required env:
#   OPENAI_API_KEY   real OpenAI key; iron-proxy injects it on the OpenAI call
#                    that produces "PONG" (default Codex harness, api_key mode).
# Optional env:
#   NAMESPACE        target namespace (default: centaur)
set -euo pipefail

NAMESPACE="${NAMESPACE:-centaur}"

die() { echo "FATAL: $*" >&2; exit 1; }
command -v kubectl >/dev/null || die "kubectl not found"
command -v openssl >/dev/null || die "openssl not found"
[[ -n "${OPENAI_API_KEY:-}" ]] || die "OPENAI_API_KEY is required in the environment"

rand_hex() { openssl rand -hex 32 | tr -d '\n'; }

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f - >/dev/null

if kubectl -n "$NAMESPACE" get secret centaur-infra-env >/dev/null 2>&1; then
  echo "Secret centaur-infra-env already exists in $NAMESPACE; leaving unchanged"
else
  POSTGRES_PASSWORD="$(rand_hex)"
  DATABASE_URL="postgresql://tempo:${POSTGRES_PASSWORD}@centaur-centaur-postgres:5432/ai_v2"
  kubectl -n "$NAMESPACE" create secret generic centaur-infra-env \
    --from-literal=IRON_MANAGEMENT_API_KEY="$(rand_hex)" \
    --from-literal=IRON_BROKER_TOKEN="$(rand_hex)" \
    --from-literal=SANDBOX_SIGNING_KEY="$(rand_hex)" \
    --from-literal=POSTGRES_PASSWORD="$POSTGRES_PASSWORD" \
    --from-literal=DATABASE_URL="$DATABASE_URL" \
    --from-literal=OPENAI_API_KEY="$OPENAI_API_KEY" >/dev/null
  echo "Created Secret centaur-infra-env in $NAMESPACE"
fi

if kubectl -n "$NAMESPACE" get secret centaur-firewall-ca >/dev/null 2>&1 \
  && kubectl -n "$NAMESPACE" get secret centaur-firewall-ca-key >/dev/null 2>&1; then
  echo "Firewall CA Secrets already exist in $NAMESPACE; leaving unchanged"
else
  TMPDIR="$(mktemp -d)"; trap 'rm -rf "$TMPDIR"' EXIT
  openssl genrsa -out "$TMPDIR/ca-key.pem" 4096 >/dev/null 2>&1
  openssl req -x509 -new -nodes -key "$TMPDIR/ca-key.pem" -sha256 -days 3650 \
    -subj "/CN=centaur iron-proxy CA" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign" \
    -out "$TMPDIR/ca-cert.pem" >/dev/null 2>&1
  kubectl -n "$NAMESPACE" create secret generic centaur-firewall-ca \
    --from-file=ca-cert.pem="$TMPDIR/ca-cert.pem" >/dev/null
  kubectl -n "$NAMESPACE" create secret generic centaur-firewall-ca-key \
    --from-file=ca-cert.pem="$TMPDIR/ca-cert.pem" \
    --from-file=ca-key.pem="$TMPDIR/ca-key.pem" >/dev/null
  echo "Created firewall CA Secrets in $NAMESPACE"
fi
