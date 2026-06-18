#!/usr/bin/env bash
# Generate a kubeconfig for the new GKE cluster that authenticates via ADC
# (using scripts/adc-exec-cred.sh), avoiding the need for `gcloud auth login`.
# Reads cluster endpoint + CA from terraform outputs. Writes a gitignored
# kubeconfig and prints the KUBECONFIG export line.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TFDIR="$ROOT/terraform"
KUBECONFIG_OUT="$ROOT/.vendor/kubeconfig"
CRED_PLUGIN="$ROOT/scripts/adc-exec-cred.sh"

ENDPOINT="$(terraform -chdir="$TFDIR" output -raw cluster_endpoint)"
CA="$(terraform -chdir="$TFDIR" output -raw cluster_ca_certificate)"

mkdir -p "$(dirname "$KUBECONFIG_OUT")"
cat > "$KUBECONFIG_OUT" <<EOF
apiVersion: v1
kind: Config
clusters:
- name: centaur
  cluster:
    server: ${ENDPOINT}
    certificate-authority-data: ${CA}
contexts:
- name: centaur
  context:
    cluster: centaur
    user: centaur-adc
current-context: centaur
users:
- name: centaur-adc
  user:
    exec:
      apiVersion: client.authentication.k8s.io/v1beta1
      command: ${CRED_PLUGIN}
      interactiveMode: Never
EOF

echo "Wrote $KUBECONFIG_OUT"
echo "export KUBECONFIG=$KUBECONFIG_OUT"
