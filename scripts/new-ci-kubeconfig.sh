#!/usr/bin/env bash
# Replaces the Deploy workflow's login, if the KUBECONFIG secret leaked or was deleted. It deletes the
# github-deployer account's token, which stops the old KUBECONFIG secret from working, creates a new one, and
# stores a new kubeconfig as the KUBECONFIG secret with gh. Changes the cluster and the repo's secrets.
#
# Usage: scripts/new-ci-kubeconfig.sh NAMESPACE   Needs kubectl, and gh signed in with admin rights on the repo.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=scripts/install-lib.sh
source scripts/install-lib.sh

namespace=${1:?Usage: scripts/new-ci-kubeconfig.sh NAMESPACE}
repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
work=$(umask 077 && mktemp -d)
trap 'rm -rf "$work"' EXIT

kubectl delete secret github-deployer-token -n "$namespace" --ignore-not-found >/dev/null
create_ci_access "$namespace"
(umask 077 && ci_kubeconfig "$namespace" > "$work/kubeconfig")
store_kubeconfig_secret "$work/kubeconfig" "$repo"
echo "  ✓ KUBECONFIG secret in $repo"
