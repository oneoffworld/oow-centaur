#!/usr/bin/env bash
# kubectl client-go exec credential plugin that wraps an Application Default
# Credentials access token as an ExecCredential. Lets kubectl/helm authenticate
# to GKE using ADC (gcloud auth application-default login) without a separate
# `gcloud auth login` CLI account. Tokens auto-refresh on each invocation.
set -euo pipefail
TOKEN="$(gcloud auth application-default print-access-token)"
printf '{"apiVersion":"client.authentication.k8s.io/v1beta1","kind":"ExecCredential","status":{"token":"%s"}}\n' "$TOKEN"
