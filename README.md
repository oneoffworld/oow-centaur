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
| `helm/values.pong.yaml` | Centaur values: env secret source, bundled ParadeDB, console, Slack (Athena), and toolServer + repoCache enabled |
| `k8s/slackbot-ingress/` | GCE Ingress + Google-managed cert + NEG Service exposing `slackbotv2` publicly at `https://athena.oneoff.world` |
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
- **The turn rides in `execute`'s `input_lines`**, not `/messages` — each line is
  a JSON codex app-server turn (`{type:"user", thread_key, message:{role,content}}`).
  `/messages` only persists context. See `scripts/pong-smoke.sh`.
- The api-rs runtime image has **no `curl`**; drive it via `kubectl port-forward`.

### Slack integration (Athena)

- `slackbotv2` runs in **HTTP Events API mode** (not Socket Mode), so it needs a
  public HTTPS endpoint. We expose it with a **GCE Ingress + a Google-managed
  cert** (built-in GKE add-ons, no cert-manager) on a reserved global static IP,
  pointed at by an `A` record `athena.oneoff.world` (GoDaddy DNS). See
  `k8s/slackbot-ingress/`. Request URL: `https://athena.oneoff.world/api/slack/events`.
- The bot's Service is `ClusterIP`; the ingress backend is a separate NEG-backed
  Service with a `BackendConfig` health-checking `/health:3001` (the GCE default
  `/` probe 404s and marks the backend unhealthy).
- Slack `app_mention` only fires when the bot is **in the channel** — invite it
  first. DMs additionally require App Home → Messages Tab enabled.
- Secrets `SLACK_BOT_TOKEN`, `SLACK_SIGNING_SECRET`, `SLACKBOT_API_KEY` live in
  `centaur-infra-env` (the bot reuses `SLACKBOT_API_KEY` as `CENTAUR_API_KEY`).

### toolServer needs repoCache (api-rs has no `git`)

- Enabling `toolServer` makes api-rs resolve the tools repo. The **api-rs image
  ships without `git`**, so if it has to clone the repo itself it dies at startup
  with a bare `Error: Io(Os { code: 2, ... NotFound })`. api-rs only skips its own
  clone when `KUBERNETES_TOOLS_REPO_CACHE_PATH` is set — which the chart sets
  **only when `repoCache.enabled=true`**. So `toolServer` ⇒ enable `repoCache`
  (a git-capable DaemonSet that clones into a hostPath; hence GKE Standard, not
  Autopilot). Pin `toolServer.ref` to the images' commit.
- **pg_dsn uniqueness collision** — api-rs seeds a `pg_dsn` secret per tool into
  iron-control, which enforces `uniqueness(database, scope: namespace)`. Stale
  rows from a prior attempt (same `database`, different `foreign_id`) make the
  re-seed 422 with "database has already been taken" and crash-loop api-rs. Clear
  them before re-enabling:
  `kubectl exec deploy/centaur-centaur-console -- bin/rails runner "PgDsnSecret.where(foreign_id: ['pg-company-context-dsn']).destroy_all"`.

## Not committed

`.vendor/` (upstream source, kubeconfig, API key), `*.tfvars`, Terraform state,
and any `*.key`/`*.pem`/`.env` are gitignored. Cluster secrets live only in the
Kubernetes `centaur-infra-env` secret, never in git.
