#!/usr/bin/env bash
# Fails quickly, with a clear message, when this machine can't use the cluster. The Deploy workflow runs it
# after logging in and before Helm, which would otherwise wait up to its 10-minute timeout first. It tells a
# cluster that GitHub's runners can't reach apart from a login the cluster doesn't accept.
set -uo pipefail
if error=$(kubectl version --request-timeout=20s 2>&1 >/dev/null); then
  exit 0
fi
server=$(kubectl config view --minify -o 'jsonpath={.clusters[0].cluster.server}' 2>/dev/null)
shown=${server:-(no address in the kubeconfig)}

# "::error::" shows the message as an error on the workflow run's page.
case $error in
  *Unauthorized* | *orbidden*)
    echo "::error::The cluster at $shown rejected the login. Check the \"Log in to your cluster\" step, and that the identity it logs in as has access to Metrino's namespace." ;;
  *x509* | *certificate*)
    echo "::error::The cluster at $shown has a different certificate than the login expects. Check that the \"Log in to your cluster\" step logs in to this cluster." ;;
  *"error loading config"* | *"yaml:"* | *"json:"* | *"no configuration has been provided"* | *"invalid configuration"*)
    echo "::error::kubectl couldn't read the login. Check that the \"Log in to your cluster\" step sets up a kubeconfig." ;;
  *)
    if [ -z "$server" ]; then
      echo "::error::The \"Log in to your cluster\" step didn't set up a kubeconfig, so kubectl doesn't know which cluster to use. Most providers need a second step for it after logging in, such as aws eks update-kubeconfig, google-github-actions/get-gke-credentials or azure/aks-set-context."
    else
      echo "::error::Can't reach the cluster at $shown from this runner. If its API is private, use a self-hosted runner (see the comment in deploy.yaml)."
    fi ;;
esac
# kubectl's own message, for the details. It holds no secrets.
echo "kubectl said: $error"
exit 1
