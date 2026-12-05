#!/usr/bin/env bash
# Fails quickly, with a clear message, when this machine can't use the cluster in $KUBECONFIG. The Deploy
# workflow runs it before Helm, which would otherwise wait up to its 10-minute timeout first. It tells a cluster
# that GitHub's runners can't reach apart from a KUBECONFIG secret the cluster doesn't accept.
set -uo pipefail
if error=$(kubectl version --request-timeout=20s 2>&1 >/dev/null); then
  exit 0
fi
server=$(kubectl config view --minify -o 'jsonpath={.clusters[0].cluster.server}' 2>/dev/null)
server=${server:-(no address in the kubeconfig)}

# "::error::" shows the message as an error on the workflow run's page.
case $error in
  *Unauthorized* | *orbidden*)
    echo "::error::The cluster at $server rejected the KUBECONFIG secret's login. Its token may have been deleted or replaced. See \"Get a new KUBECONFIG secret\" in AGENTS.md." ;;
  *x509* | *certificate*)
    echo "::error::The cluster at $server has a different certificate than the KUBECONFIG secret expects. Check that the secret is for this cluster, or get a new one (see AGENTS.md)." ;;
  *"error loading config"* | *"yaml:"* | *"json:"* | *"no configuration has been provided"* | *"invalid configuration"*)
    echo "::error::kubectl couldn't use the KUBECONFIG secret. Check that it was pasted whole, from its first line (apiVersion) to its last (current-context)." ;;
  *)
    echo "::error::Can't reach the cluster at $server from this runner. If its API is private, use a self-hosted runner (see the comment in deploy.yaml)." ;;
esac
# kubectl's own message, for the details. It holds no secrets.
echo "kubectl said: $error"
exit 1
