# Agent instructions

Read this first. It's for AI coding agents helping someone deploy and run Metrino from this repo. `CLAUDE.md`
imports it, so Claude Code follows it too.

The person you're helping is most likely a data analyst: comfortable with data and SQL, but new to Kubernetes
and Helm. Explain what you're doing in plain words, and say what each Kubernetes term means the first time it
comes up.

## What Metrino is

Metrino puts [Metabase](https://www.metabase.com/) dashboards on top of [Trino](https://trino.io/), a query
engine that connects to the organization's data sources (databases, APIs) and queries them all with SQL. Each
person sees only the data their Metabase groups are allowed to read, enforced inside Trino, so it holds for every
question, dashboard and SQL query.

It's installed on a Kubernetes cluster (a set of machines that run apps in containers) as a Helm chart (a
packaged app for Kubernetes). The chart runs:

- **Metabase,** and a PostgreSQL database for Metabase's own data.
- **Trino,** with the data sources configured as "catalogs".
- **The access policy,** run by OPA (Open Policy Agent) next to Trino: Metrino's policy plus this repo's
  `rules/rules.rego`, which says which Metabase groups can read what.
- **A reverse proxy** in Metabase's pod, which tells Trino which person is running each query, and a **group
  sync**, which copies Metabase's groups to Trino.
- Optionally, **the web frontend** (docs for users and admin pages, behind Google sign-in) and **Prometheus**
  (performance numbers).

Metrino's docs: https://metrino.github.io/metrino/. The chart's settings:
https://metrino.github.io/metrino/helm.html. Its source: https://github.com/metrino/metrino.

## What this repo is

This repo holds one deployment of Metrino: its settings, its access rules, and the GitHub Actions that deploy
it. It doesn't contain Metrino itself; it installs the published chart, at the version pinned in the Deploy
workflow.

| File | What it does |
|---|---|
| `values.yaml` | The deployment's settings for the chart: web addresses, data sources, optional parts. |
| `rules/rules.rego` | Who can read what, by Metabase group. |
| `rules/rules_test.rego` | Tests stating what the rules promise. |
| `install.sh` | One-time setup: creates the namespace, Secrets and CI access, and fills in names and addresses. |
| `scripts/install-lib.sh` | The functions `install.sh` and the `justfile` use. |
| `deploy/ci-access.yaml` | The `github-deployer` account the Deploy workflow uses, limited to one namespace. |
| `.github/workflows/deploy.yaml` | Deploys, when a person runs it. Holds the app name, namespace and Metrino version. |
| `.github/workflows/check.yaml` | Checks on every pull request and push. Needs no cluster access. |
| `justfile` | Shortcuts: `just test`, `just template`, `just upgrade`, `just rotate-api-key`, `just renew-tls`. |
| `scripts/check-values-lists.sh` | Checks the lists Helm can't merge (see the rules below). |
| `scripts/check-empty-sections.sh` | Checks no section of a values file is left empty, which would remove the chart's settings under it. |
| `scripts/require-reachable.sh` | Stops the Deploy workflow early, saying why, when it can't use the cluster. |
| `scripts/new-ci-kubeconfig.sh` | Replaces the Deploy workflow's login, if the `KUBECONFIG` secret leaked or was lost. |
| `connectors/example/` | An optional image that installs a Trino connector plugin. |
| `examples/connector-values.yaml` | The settings that use that image. |
| `templates/build-connector-image.yaml` | Builds the connector images. Kept out of `.github/workflows/` so it never runs unless moved there. |
| `tests/` | Tests for the template itself (`tests/run.sh`). The check workflow runs them only in `metrino/metrino-deploy`. |

Lines ending in `# install.sh: <key>` in `values.yaml` and `deploy.yaml` are read and written by `install.sh`
and the `justfile`. Change their values freely, but keep the comment.

## First-time setup

Walk the person through these in order. Check each one before moving on.

1. **Make the repo private,** if it isn't (Settings > General > Danger Zone > Change visibility). Settings and
   access rules shouldn't be public.
2. **Install the tools:** `kubectl` (https://kubernetes.io/docs/tasks/tools/), `helm`
   (https://helm.sh/docs/intro/install/), `openssl`, and `htpasswd` (the `apache2-utils` package on
   Debian/Ubuntu, `httpd-tools` on Fedora/RHEL, already on macOS). Optional: `gh`
   (https://cli.github.com, signed in with `gh auth login`) so the install script can store the Deploy
   workflow's login for them, and `just` (https://just.systems). On Windows, use WSL.
3. **Get a kubeconfig,** the file that tells `kubectl` which cluster to use and how to log in:
   https://metrino.github.io/metrino/deployment.html#getting-a-kubeconfig. `kubectl version` should show a
   "Server Version".
4. **Run `./install.sh`** and help them answer its questions. Ask before running it: it changes the cluster.
   Then commit and push `values.yaml` and `.github/workflows/deploy.yaml`.
5. **Check the `KUBECONFIG` secret** is set: `gh secret list`, or Settings > Secrets and variables > Actions.
6. **DNS and ingress:** the web addresses they chose need DNS records pointing at the cluster's ingress
   controller (the part of the cluster that routes web addresses to apps). Whoever manages the cluster can
   help; `kubectl get ingress -n <namespace>` shows the address once deployed.
7. **Deploy:** the Actions tab > Deploy > Run workflow. Watch the pods start with
   `kubectl get pods -n <namespace>`; every pod should reach `Running` within a few minutes.
8. **Create the Metabase API key,** once they've finished Metabase's setup in the browser:
   https://metrino.github.io/metrino/deployment.html#create-the-metabase-api-key. Then `just rotate-api-key`
   (or the `kubectl` command in the docs) stores it. Until then, queries through Metabase fail and nobody is in
   any group.

## How deploys work

- Deploys are manual: a person runs the Deploy workflow from the Actions tab. Merging to `main` doesn't deploy.
- The check workflow runs on every pull request and push: the empty-section and list checks, a test render of
  the chart, and the rules tests. `just test` runs the same checks locally (it needs `helm`, and uses docker for `yq` and `opa`
  when they aren't installed).
- `just upgrade` does what the Deploy workflow does, from the person's own machine. It changes the live
  deployment; use it only when GitHub can't reach the cluster, and ask first.

## Common changes

- **Add a data source:** a catalog under `trino.catalogs` in `values.yaml` (there's a commented example), with
  its password in a Secret, never in the file. Then give a group access to it in `rules/rules.rego`.
- **Change who can read what:** edit `rules/rules.rego` and update `rules/rules_test.rego` to match. A change
  that lets a group see more should change a test too, so it's visible in review. Run `just test`.
- **Upgrade Metrino:** change `METRINO_VERSION` in `.github/workflows/deploy.yaml`, run `just test` (the
  lists in `examples/` and any copied into `values.yaml` may need the new chart's entries), then deploy.
- **Rotate the Metabase API key:** `just rotate-api-key`. **Renew Trino's certificate** (it lasts 825 days):
  `just renew-tls`.
- **Get a new KUBECONFIG secret** (if it leaked or was deleted): `install.sh` won't run again once installed.
  After asking, run `scripts/new-ci-kubeconfig.sh <namespace>`. It deletes the old token, which stops the old
  secret from working, makes a new one and stores it with `gh` (which needs admin rights on the repo).

## Rules for agents

- **Never commit or print secrets:** kubeconfigs, tokens, passwords, certificates, API keys or OAuth client
  secrets. Pass them to `kubectl` on stdin or from a file, not as command-line arguments. `.gitignore` covers
  the usual file names; check `git status` before committing anyway.
- **Ask before changing the cluster:** `install.sh`, `scripts/new-ci-kubeconfig.sh`, `just upgrade`, `just rotate-api-key`, `just renew-tls`,
  `helm install/upgrade/uninstall`, and `kubectl create/apply/delete/edit/patch`. Reading (`kubectl get`,
  `describe`, `logs`) is fine.
- **Keep the chart's entries in the lists Helm can't merge.** Helm replaces lists instead of merging them, so a
  values file that sets `trino.initContainers.coordinator`, `trino.coordinator.additionalVolumes` or
  `trino.coordinator.additionalVolumeMounts` must repeat the chart's own entries exactly, and
  `trino.envFrom` must keep `trino-internal-secret`. Leaving one out quietly breaks the group sync. Run
  `just test` (or let the check workflow run) after editing them.
- **Don't move `templates/build-connector-image.yaml` into `.github/workflows/`** unless the person asks for a
  connector image.
- **Don't add a `push` or `pull_request` trigger to the Deploy workflow** unless the person asks for automatic
  deploys. Pull requests must never get cluster access.
- **Explain Kubernetes terms in plain words** the first time they come up (namespace, Secret, pod, ingress,
  values file, kubeconfig).
- **Don't leave a section empty.** Commenting out everything under a key like `trino:` but not the key itself
  makes it empty, and Helm then removes all of the chart's settings under it. `just test` catches it.
- **Keep wording generic** in files you write: "your organization", `example.org`.

## Moving to passwordless login

By default the Deploy workflow logs in with the `KUBECONFIG` secret: a token for the `github-deployer` account
that doesn't expire and can change Metrino's namespace and read its Secrets. Once the person knows which cloud
provider runs their cluster, suggest moving to the provider's passwordless login (OIDC): GitHub proves to the
provider which repo and workflow is asking, and no long-lived token is stored anywhere.

Each needs `id-token: write` under the workflow's `permissions`, an identity on the provider's side that trusts
this repo, and that identity given `edit` rights in Metrino's namespace only:

- **AWS (EKS):** [`aws-actions/configure-aws-credentials`](https://github.com/aws-actions/configure-aws-credentials)
  with an IAM role, then `aws eks update-kubeconfig --name <cluster> --region <region>`. Map the role to the
  namespace with an EKS access entry.
- **Google Cloud (GKE):** [`google-github-actions/auth`](https://github.com/google-github-actions/auth) with
  Workload Identity Federation, then
  [`google-github-actions/get-gke-credentials`](https://github.com/google-github-actions/get-gke-credentials).
- **Azure (AKS):** [`azure/login`](https://github.com/Azure/login) with a federated credential, then
  [`azure/aks-set-context`](https://github.com/Azure/aks-set-context).

Replace the "Log in to the cluster" step in `.github/workflows/deploy.yaml` with those (its comment has the same
pointers), run a deploy to check it, then delete the `KUBECONFIG` secret and the old account:
`kubectl delete -f deploy/ci-access.yaml -n <namespace>`.

If the cluster's API isn't reachable from the internet, GitHub's hosted runners can't deploy at all; the Deploy
workflow fails early saying so. The fix is a self-hosted runner inside their network
(https://docs.github.com/actions/hosting-your-own-runners), with `runs-on` set to its label.

## Keeping up to date

Repos made from the template don't receive its later changes. What changes most is Metrino itself, which is one
line: `METRINO_VERSION` in `.github/workflows/deploy.yaml`. Check https://github.com/metrino/metrino/releases
for new versions and what changed in the chart's settings.

The actions in the workflows, and the Helm version, are pinned. [Renovate](https://docs.renovatebot.com/) can
keep them and `METRINO_VERSION` up to date with pull requests, using a regex manager for the
`METRINO_VERSION` line. It isn't set up here; suggest it if the person wants it.
