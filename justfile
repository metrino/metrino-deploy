# Shortcuts for working on this deployment, if you have just (https://just.systems). Everything here can also be
# done without it: install.sh does the setup, and the Deploy workflow does the deploys.
#
# The app name, namespace and Metrino version come from .github/workflows/deploy.yaml, so these always match what
# the Deploy workflow deploys. Set METRINO_CHART to use a different chart: a local chart package (.tgz) or
# folder, such as one built from a Metrino checkout with `helm package`.

set shell := ["bash", "-euo", "pipefail", "-c"]

# Loaded at the top of each recipe: the install script's helpers, and the chart to use.
prelude := '''
set -euo pipefail
source scripts/install-lib.sh
workflow=.github/workflows/deploy.yaml
chart=${METRINO_CHART:-oci://ghcr.io/metrino/metrino/charts/metrino}
if [ -e "$chart" ]; then
  version_args=()
else
  version_args=(--version "$(read_marked "$workflow" metrino-version)")
fi
# Sets release and namespace to the names install.sh wrote, or stops if it hasn't run yet.
require_names() {
  release=$(read_marked "$workflow" release-name)
  namespace=$(read_marked "$workflow" namespace)
  if [ -z "$release" ] || [ -z "$namespace" ]; then
    echo "The app name and namespace aren't set in $workflow yet. Run ./install.sh first." >&2
    exit 1
  fi
}
'''

yq_image := "mikefarah/yq:4.44.3"
opa_image := "openpolicyagent/opa:1.21.2-static"

# Your deployment's names. Set them once, before running the setup recipes below. Changing them after the first
# deploy installs a second copy of Metrino instead of renaming the first.
# app names Metrino's parts in the cluster: lowercase letters, digits and hyphens, at most 40 characters.
app := "metrino"
# The namespace: a separate area of the cluster that holds all of Metrino's parts.
namespace := "metrino"

default:
	@just --list

# Loaded by the setup recipes.
setup_prelude := '''
set -euo pipefail
source scripts/setup-lib.sh
'''

# [setup, run once] Creates the namespace set at the top of this file.
create-namespace:
	#!/usr/bin/env bash
	{{setup_prelude}}
	create_namespace "{{namespace}}"

# [setup, run once] Creates trino-password: the passwords Metabase and Prometheus use to connect to Trino.
create-login-secrets:
	#!/usr/bin/env bash
	{{setup_prelude}}
	create_login_secrets "{{namespace}}"

# [setup, run once] Creates trino-internal-secret, which Trino's nodes use to trust each other.
create-shared-secret:
	#!/usr/bin/env bash
	{{setup_prelude}}
	create_shared_secret "{{namespace}}"

# [setup, run once] Creates trino-tls, Trino's HTTPS certificate (lasts 825 days; see renew-tls).
create-tls-secret:
	#!/usr/bin/env bash
	{{setup_prelude}}
	create_tls_secret "{{namespace}}" "{{app}}"

# [setup, run once] Creates the web frontend's Google sign-in Secret. Asks for the client secret, hidden.
create-web-secret client-id:
	#!/usr/bin/env bash
	{{setup_prelude}}
	printf 'Google client secret (hidden): ' >&2
	read -rs secret || true
	echo >&2
	printf '%s\n' "$secret" | create_web_secret "{{namespace}}" "{{client-id}}"

# First-time setup: creates the namespace, Secrets and CI access, and fills in your settings.
install:
	./install.sh

# Runs the same checks as the check workflow: no empty sections and the chart's list entries in values.yaml and
# examples/, rendering the chart with your settings, and the tests for your access rules. Uses docker for yq
# and opa if they aren't installed.
test:
	#!/usr/bin/env bash
	{{prelude}}
	# Unpack the chart, for its values.yaml and its access policy's tests.
	rm -rf .cache/chart && mkdir -p .cache/chart
	if [ -f "$chart" ]; then
	  tar -xzf "$chart" -C .cache/chart
	elif [ -d "$chart" ]; then
	  cp -r "$chart" .cache/chart/metrino
	else
	  helm pull "$chart" "${version_args[@]}" --untar --untardir .cache/chart
	fi

	echo "Checking values.yaml and examples/ for empty sections, and for the chart's list entries..."
	files=(values.yaml)
	shopt -s nullglob
	files+=(examples/*.yaml)
	checks="scripts/check-empty-sections.sh $(printf '%q ' "${files[@]}")"
	checks+=" && scripts/check-values-lists.sh .cache/chart/metrino/values.yaml $(printf '%q ' "${files[@]}")"
	if command -v yq >/dev/null; then
	  sh -c "$checks"
	else
	  docker run --rm -v "$PWD:/workdir:ro" --entrypoint sh {{yq_image}} -c "$checks"
	fi

	echo "Rendering the chart with values.yaml and rules/rules.rego..."
	# Any names do for checking that it renders.
	helm template metrino "$chart" "${version_args[@]}" -n metrino -f values.yaml \
	  --set-file accessPolicy.rules=rules/rules.rego > /dev/null
	for file in "${files[@]:1}"; do
	  helm template metrino "$chart" "${version_args[@]}" -n metrino -f values.yaml -f "$file" \
	    --set-file accessPolicy.rules=rules/rules.rego > /dev/null
	done

	echo "Testing the access rules..."
	if command -v opa >/dev/null; then
	  opa test .cache/chart/metrino/opa rules
	else
	  docker run --rm -v "$PWD/.cache/chart/metrino/opa:/policy:ro" -v "$PWD/rules:/rules:ro" {{opa_image}} \
	    test /policy /rules
	fi

# Shows what the chart renders with your settings, without changing anything.
template:
	#!/usr/bin/env bash
	{{prelude}}
	require_names
	helm template "$release" "$chart" "${version_args[@]}" -n "$namespace" -f values.yaml \
	  --set-file accessPolicy.rules=rules/rules.rego

# Changes the live deployment! The same thing the Deploy workflow does, run from your own machine, for when
# GitHub's runners can't reach your cluster.
upgrade:
	#!/usr/bin/env bash
	{{prelude}}
	require_names
	helm upgrade --install "$release" "$chart" "${version_args[@]}" -n "$namespace" -f values.yaml \
	  --set-file accessPolicy.rules=rules/rules.rego --wait --timeout 10m

# Creates or replaces the Metabase API key Secret. Asks for the key without showing it. Everything picks up the
# new key within about a minute, without a restart.
rotate-api-key:
	#!/usr/bin/env bash
	{{prelude}}
	require_names
	read -rsp "Metabase API key (hidden): " key
	echo
	printf '%s' "$key" | kubectl create secret generic metabase-api-key -n "$namespace" \
	  --from-file=api-key=/dev/stdin --dry-run=client -o yaml | kubectl apply -f -

# Replaces Trino's certificate, which lasts 825 days, and restarts what uses it.
renew-tls:
	#!/usr/bin/env bash
	{{prelude}}
	require_names
	kubectl delete secret trino-tls -n "$namespace" --ignore-not-found
	# Creates only what's missing, which is now just trino-tls.
	create_trino_secrets "$namespace" "$release"
	kubectl rollout restart "deployment/$(trino_host "$release")-coordinator" -n "$namespace"
	kubectl rollout restart deployment/metabase-deployment -n "$namespace"
	if kubectl get "deployment/$release-prometheus-server" -n "$namespace" >/dev/null 2>&1; then
	  kubectl rollout restart "deployment/$release-prometheus-server" -n "$namespace"
	fi
