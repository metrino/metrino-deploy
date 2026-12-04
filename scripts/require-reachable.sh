#!/usr/bin/env bash
# Fails quickly, with a clear message, when this machine can't reach the cluster in $KUBECONFIG. The Deploy
# workflow runs it before Helm, which would otherwise wait up to its 10-minute timeout first.
set -uo pipefail
if kubectl version --request-timeout=20s >/dev/null 2>&1; then
  exit 0
fi
server=$(kubectl config view --minify -o 'jsonpath={.clusters[0].cluster.server}' 2>/dev/null)
# "::error::" shows the message as an error on the workflow run's page.
echo "::error::Can't reach the cluster at ${server:-(no address in the kubeconfig)} from this runner. If its API is private, use a self-hosted runner (see the comment in deploy.yaml)."
exit 1
