# Everything for setting up and deploying Metrino from this repo. Install just from https://just.systems, then
# run `just` to list the recipes.
#
# Recipes marked [setup, run once] are for the first install only. Run them in order, after setting the names
# below. Running one again skips what it already created, so it never replaces a working password.
#
# The Deploy workflow runs `just deploy`, so it always uses the names and Metrino version set here. Set
# METRINO_CHART to use a different chart: a local chart package (.tgz) or folder, such as one built from a
# Metrino checkout with `helm package`.

set shell := ["bash", "-euo", "pipefail", "-c"]

# Your deployment's names. Set them once, before running the setup recipes below. Changing them after the first
# deploy installs a second copy of Metrino instead of renaming the first.
# app names Metrino's parts in the cluster: lowercase letters, digits and hyphens, at most 40 characters.
app := "metrino"
# The namespace: a separate area of the cluster that holds all of Metrino's parts.
namespace := "metrino"
# The Metrino version to deploy. To upgrade, change it to a newer version from
# https://github.com/metrino/metrino/releases and run the Deploy workflow.
metrino_version := "0.1.0"

yq_image := "mikefarah/yq:4.44.3"
opa_image := "openpolicyagent/opa:1.21.2-static"

# Loaded at the top of each recipe: the setup functions, and the chart to use.
prelude := '''
set -euo pipefail
source scripts/setup-lib.sh
chart=${METRINO_CHART:-oci://ghcr.io/metrino/metrino/charts/metrino}
if [ -e "$chart" ]; then
  version_args=()
else
  version_args=(--version "''' + metrino_version + '''")
fi
'''

default:
	@just --list

# Stops, explaining the rule, when a name at the top of this file isn't one Kubernetes accepts.
_check-names:
	#!/usr/bin/env bash
	{{prelude}}
	if ! valid_app_name "{{app}}"; then
	  echo "app in the justfile must be lowercase letters, digits and hyphens, start with a letter, and be at most 40 characters." >&2
	  exit 1
	fi
	if ! valid_namespace "{{namespace}}"; then
	  echo "namespace in the justfile must be lowercase letters, digits and hyphens, not start or end with a hyphen, and be at most 63 characters." >&2
	  exit 1
	fi

# [setup, run once] Creates the namespace set at the top of this file.
create-namespace: _check-names
	#!/usr/bin/env bash
	{{prelude}}
	create_namespace "{{namespace}}"

# [setup, run once] Creates trino-password: the passwords Metabase and Prometheus use to connect to Trino.
create-login-secrets: _check-names
	#!/usr/bin/env bash
	{{prelude}}
	create_login_secrets "{{namespace}}"

# [setup, run once] Creates trino-internal-secret, which Trino's nodes use to trust each other.
create-shared-secret: _check-names
	#!/usr/bin/env bash
	{{prelude}}
	create_shared_secret "{{namespace}}"

# [setup, run once] Creates trino-tls, Trino's HTTPS certificate (lasts 825 days; see renew-tls).
create-tls-secret: _check-names
	#!/usr/bin/env bash
	{{prelude}}
	create_tls_secret "{{namespace}}" "{{app}}"

# [setup, run once] Creates the web frontend's Google sign-in Secret. Asks for the client secret, hidden.
create-web-secret client-id: _check-names
	#!/usr/bin/env bash
	{{prelude}}
	printf 'Google client secret (hidden): ' >&2
	read -rs secret || true
	echo >&2
	printf '%s\n' "$secret" | create_web_secret "{{namespace}}" "{{client-id}}"

# Runs the same checks as the check workflow: no empty sections and the chart's list entries in values.yaml and
# examples/, rendering the chart with your settings, and the tests for your access rules. Uses docker for yq
# and opa if they aren't installed.
test: _check-names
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
	helm template "{{app}}" "$chart" "${version_args[@]}" -n "{{namespace}}" -f values.yaml \
	  --set-file accessPolicy.rules=rules/rules.rego > /dev/null
	for file in "${files[@]:1}"; do
	  helm template "{{app}}" "$chart" "${version_args[@]}" -n "{{namespace}}" -f values.yaml -f "$file" \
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
template: _check-names
	#!/usr/bin/env bash
	{{prelude}}
	helm template "{{app}}" "$chart" "${version_args[@]}" -n "{{namespace}}" -f values.yaml \
	  --set-file accessPolicy.rules=rules/rules.rego

# Installs or upgrades Metrino with your settings. This is what the Deploy workflow runs; run from your own
# machine, it changes the live deployment too.
deploy: _check-names
	#!/usr/bin/env bash
	{{prelude}}
	# Trino and Metabase wait forever for these, so check first, and say which setup recipe makes each.
	missing=()
	for item in trino-password:create-login-secrets trino-internal-secret:create-shared-secret \
	  trino-tls:create-tls-secret; do
	  secret_exists "{{namespace}}" "${item%%:*}" || missing+=("$item")
	done
	if [ ${#missing[@]} -gt 0 ]; then
	  echo "These Secrets aren't in the namespace {{namespace}} yet. Run the setup recipes first:" >&2
	  for item in "${missing[@]}"; do
	    echo "  ${item%%:*}: just ${item#*:}" >&2
	  done
	  exit 1
	fi
	helm upgrade --install "{{app}}" "$chart" "${version_args[@]}" -n "{{namespace}}" -f values.yaml \
	  --set-file accessPolicy.rules=rules/rules.rego --wait --timeout 10m

# Creates or replaces the Metabase API key Secret. Asks for the key without showing it. Everything picks up the
# new key within about a minute, without a restart.
rotate-api-key: _check-names
	#!/usr/bin/env bash
	{{prelude}}
	printf 'Metabase API key (hidden): ' >&2
	read -rs key || true
	echo >&2
	printf '%s' "$key" | kubectl create secret generic metabase-api-key -n "{{namespace}}" \
	  --from-file=api-key=/dev/stdin --dry-run=client -o yaml | kubectl apply -f -

# Replaces Trino's certificate, which lasts 825 days, and restarts what uses it.
renew-tls: _check-names
	#!/usr/bin/env bash
	{{prelude}}
	kubectl delete secret trino-tls -n "{{namespace}}" --ignore-not-found
	create_tls_secret "{{namespace}}" "{{app}}"
	kubectl rollout restart "deployment/$(trino_host "{{app}}")-coordinator" -n "{{namespace}}"
	kubectl rollout restart deployment/metabase-deployment -n "{{namespace}}"
	if kubectl get "deployment/{{app}}-prometheus-server" -n "{{namespace}}" >/dev/null 2>&1; then
	  kubectl rollout restart "deployment/{{app}}-prometheus-server" -n "{{namespace}}"
	fi
