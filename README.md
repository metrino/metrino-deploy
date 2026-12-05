# Metrino deploy template

Your own deployment of [Metrino](https://metrino.github.io/metrino/): Metabase dashboards on top of Trino, where
each person only sees the data their Metabase groups are allowed to read.

This is a template. Click **Use this template** to get your own private copy, with everything you need to install
Metrino on your Kubernetes cluster and keep it running from GitHub.

## What you get

- **A private repo in one click.** "Use this template" makes a private copy that isn't linked to this one, so your
  settings and access rules stay yours.
- **Setup in a few commands.** Write your names at the top of the `justfile`, then run its setup recipes once
  to create the passwords and certificate Metrino needs. Running one again never replaces what it made.
- **Deploys from GitHub's Actions tab.** Run the Deploy workflow when you're ready. Nothing deploys by itself.
- **Checks on every pull request,** so a typo in your settings fails there instead of in a deploy.
- **Access rules with tests.** `rules/rules.rego` says which Metabase groups can read which data, and
  `rules/rules_test.rego` says what those rules promise.
- **One-line upgrades.** Change `metrino_version` in the `justfile` and run the Deploy workflow.
- **Custom connectors, if you need them.** An example image for installing a Trino connector plugin that isn't
  built in.

## Quick start

1. Click **Use this template** > **Create a new repository**, and choose **Private**.
2. Clone it:
   ```
   git clone https://github.com/<your-github-user>/<your-repo>.git
   cd <your-repo>
   ```
3. Set the names at the top of the `justfile` (the defaults work), and your web addresses in `values.yaml`.
4. Run the setup recipes, once:
   ```
   just create-namespace
   just create-login-secrets
   just create-shared-secret
   just create-tls-secret
   ```
   and `just create-web-secret <client-id>` if you turned on the web panel.
5. [Let GitHub log in to your cluster](https://metrino.github.io/metrino/deployment.html#let-github-log-in-to-your-cluster):
   replace the Deploy workflow's "Log in to your cluster" step with your cloud provider's login actions.
6. Commit and push, then run the Deploy workflow from your repo's **Actions** tab (**Deploy** > **Run
   workflow**).

Then point your web addresses at the cluster and
[set up Metabase](https://metrino.github.io/metrino/metabase-setup.html): its first admin account, its
connection to Trino, the API key, and your people and groups.

## Requirements

- A Kubernetes cluster whose API GitHub's runners can reach, and a [kubeconfig](https://metrino.github.io/metrino/deployment.html#getting-a-kubeconfig)
  for it: the file that tells `kubectl` which cluster to use. Your cloud provider has a guide:
  - [AWS Elastic Kubernetes Service](https://docs.aws.amazon.com/eks/latest/userguide/create-kubeconfig.html)
  - [Google Kubernetes Engine](https://docs.cloud.google.com/kubernetes-engine/docs/how-to/cluster-access-for-kubectl)
  - [Azure Kubernetes Service](https://learn.microsoft.com/en-us/azure/aks/learn/quick-kubernetes-deploy-cli#connect-to-the-cluster)

  If your IT team runs the cluster, ask them for one.
- [`kubectl`](https://kubernetes.io/docs/tasks/tools/), [`helm`](https://helm.sh/docs/intro/install/), `openssl`,
  `htpasswd` (in the `apache2-utils` package on Debian/Ubuntu, `httpd-tools` on Fedora/RHEL), and
  [`just`](https://just.systems). On Windows, use [WSL](https://learn.microsoft.com/en-us/windows/wsl/install).

## Try agentic development

You don't need to know Kubernetes to run this. Open the repo in an AI coding agent such as
[Claude Code](https://claude.com/claude-code). It reads [`AGENTS.md`](AGENTS.md), which tells it what Metrino
is, how this repo works and what it must never do (like committing a password), so it can walk you through
setup and changes, like adding a data source or giving a group access to a table. It asks before running
anything that changes your cluster, and you review what it does in a pull request, like any other change.

## Learn more

- [Deploying Metrino](https://metrino.github.io/metrino/deployment.html), including how to do it without this
  template
- [All of the chart's settings](https://metrino.github.io/metrino/helm.html), for `values.yaml`
- [Metrino on GitHub](https://github.com/metrino/metrino)
