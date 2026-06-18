# oow-centaur

Infrastructure-as-code and helper scripts to run [Centaur](https://github.com/paradigmxyz/centaur)
— a self-hosted control plane for coding-agent CLIs in isolated Kubernetes sandboxes —
on **GKE**, as a spike toward an always-on "IT infra junior dev" agent.

This repo contains only our deployment glue. The Centaur source/images are upstream
(`ghcr.io/paradigmxyz/centaur/*`) and are **not** vendored here.

## Layout

| Path | What |
|------|------|
| `terraform/` | GKE Standard cluster + VPC + node pool (`terraform.tfvars` is gitignored; see `terraform.tfvars.example`) |
| `helm/values.pong.yaml` | Minimal Centaur values for a PONG smoke (env secret source, bundled ParadeDB, console enabled) |
| `scripts/bootstrap-infra-secret.sh` | Create the `centaur-infra-env` secret + firewall CA (reads `OPENAI_API_KEY` from env) |
| `scripts/gen-kubeconfig.sh` / `adc-exec-cred.sh` | Generate a kubeconfig that authenticates to GKE via Application Default Credentials |
| `scripts/pong-smoke.sh` | End-to-end smoke test: drives a real codex turn and verifies a `PONG` reply |

## Quick start

```bash
# 1. Provision the cluster
cd terraform && cp terraform.tfvars.example terraform.tfvars   # fill in project/region
terraform init && terraform apply

# 2. Kubeconfig via ADC
gcloud auth application-default login
bash scripts/gen-kubeconfig.sh
export KUBECONFIG=.vendor/kubeconfig

# 3. Secrets (OPENAI_API_KEY must be funded)
export OPENAI_API_KEY=sk-...
NAMESPACE=centaur bash scripts/bootstrap-infra-secret.sh

# 4. Deploy + verify
helm dependency build .vendor/centaur/contrib/chart
helm upgrade --install centaur .vendor/centaur/contrib/chart -n centaur --create-namespace -f helm/values.pong.yaml
bash scripts/pong-smoke.sh
```

## Gotchas discovered (pinned to upstream commit `f1de2c9`)

These cost real time; documented so the next person doesn't repeat them:

- **Postgres won't `initdb` on a GKE PD** — the volume root has a `lost+found`
  dir, so set `postgres.persistence.subPath: pgdata` (already in the values).
- **`iron-proxy` requires `iron-control` (console)** at this commit — api-rs
  fails fast without `IRON_CONTROL_URL`/`API_KEY`. The chart's "falls back to
  static proxy config" note is stale. Enable `console` and provide the
  `IRON_CONTROL_*` secrets (`bootstrap-k8s-secrets.sh` tops them up).
- **pg_dsn uniqueness collision** — two bundled tools (`company_context` + a
  readonly DSN) both register database `centaur`; iron-control rejects the
  second. For a no-tools smoke, disable `toolServer`/`repoCache`.
- **The turn rides in `execute`'s `input_lines`**, not `/messages` — each line is
  a JSON codex app-server turn (`{type:"user", thread_key, message:{role,content}}`).
  `/messages` only persists context. See `scripts/pong-smoke.sh`.
- The api-rs runtime image has **no `curl`**; drive it via `kubectl port-forward`.

## Not committed

`.vendor/` (upstream source, kubeconfig, API key), `*.tfvars`, Terraform state,
and any `*.key`/`*.pem`/`.env` are gitignored. Cluster secrets live only in the
Kubernetes `centaur-infra-env` secret, never in git.
