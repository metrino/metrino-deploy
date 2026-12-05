#!/usr/bin/env bash
# First-time setup for this Metrino deployment. Run it once, from the repo's top folder: ./install.sh
#
# It checks your tools and which cluster kubectl is connected to, asks a few questions (Enter takes the default
# in brackets), shows what it will do, and only then:
#   - creates the namespace, Trino's Secrets and, if you want the web frontend, its sign-in Secret
#   - creates the account the Deploy workflow uses (deploy/ci-access.yaml) and stores its login in GitHub
#   - fills in your web addresses in values.yaml, and the app name and namespace in the Deploy workflow
#
# Running it again after it finishes only tells you it's already installed. If it stops partway, fix the problem
# and run it again: it skips what it already created.
#
# Answers are read from standard input, so they can also be piped in, one per line.
set -euo pipefail
cd "$(dirname "$0")"
# shellcheck source=scripts/install-lib.sh
source scripts/install-lib.sh

WORKFLOW=.github/workflows/deploy.yaml
VALUES=values.yaml

# ---- Answers -------------------------------------------------------------------------------------------------

# These functions set the caller's variable by name (printf -v), so each uses its own local names: a local with
# the same name as the caller's variable would hide it.

# _read_answer VAR: reads one line into VAR. When the answers are piped in, also prints the answer, so the output
# reads the same as a session typed by hand. Stops at the end of the input rather than guessing.
_read_answer() {
  local __line
  if ! IFS= read -r __line; then
    echo
    echo "No answer given (end of input). Nothing was changed after this point." >&2
    exit 1
  fi
  [ -t 0 ] || echo "$__line"
  printf -v "$1" '%s' "$__line"
}

# ask VAR PROMPT [DEFAULT]: Enter takes DEFAULT.
ask() {
  local _var=$1 _prompt=$2 _default=${3-} __ask
  if [ -n "$_default" ]; then printf '%s [%s]: ' "$_prompt" "$_default"; else printf '%s: ' "$_prompt"; fi
  _read_answer __ask
  printf -v "$_var" '%s' "${__ask:-$_default}"
}

# ask_secret VAR PROMPT: doesn't show what's typed, and never prints it.
ask_secret() {
  local __secret
  printf '%s (hidden): ' "$2"
  if ! IFS= read -rs __secret; then
    echo
    echo "No answer given (end of input). Nothing was changed after this point." >&2
    exit 1
  fi
  echo
  printf -v "$1" '%s' "$__secret"
}

# yes_no QUESTION DEFAULT: DEFAULT is Y or N. Succeeds for yes.
yes_no() {
  local __yn
  while true; do
    if [ "$2" = Y ]; then printf '%s [Y/n] ' "$1"; else printf '%s [y/N] ' "$1"; fi
    _read_answer __yn
    case ${__yn:-$2} in
      [Yy] | [Yy][Ee][Ss]) return 0 ;;
      [Nn] | [Nn][Oo]) return 1 ;;
      *) echo "  Please answer y or n." ;;
    esac
  done
}

# A web address without https:// or a path, such as metabase.example.org.
valid_host() {
  [[ $1 =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)+$ ]]
}

# ask_host VAR PROMPT REQUIRED: asks until it gets a valid address, or a blank one when REQUIRED is no.
ask_host() {
  local _var=$1 __host
  while true; do
    ask __host "$2"
    __host=$(tr '[:upper:]' '[:lower:]' <<< "$__host")
    if [ -z "$__host" ] && [ "$3" = no ]; then break; fi
    if valid_host "$__host"; then break; fi
    echo "  Enter just the address, like metabase.example.org, without https:// or a path."
  done
  printf -v "$_var" '%s' "$__host"
}

# ---- Already installed? --------------------------------------------------------------------------------------

# The Deploy workflow gets the app name and namespace as the very last step, so they mark a finished install.
names=$(installed_names "$WORKFLOW")
if [ -n "$names" ]; then
  read -r release namespace <<< "$names"
  echo "Metrino is already installed as $release in namespace $namespace."
  echo "To change its settings, edit values.yaml and run the Deploy workflow from the Actions tab."
  exit 0
fi

# From here on, a failure leaves the install unfinished; say how to carry on. Also removes the temporary files.
work=
on_exit() {
  local status=$?
  if [ -n "$work" ]; then rm -rf "$work"; fi
  if [ "$status" -ne 0 ]; then
    echo
    echo "Setup stopped before finishing. Fix the problem above, then run ./install.sh again;"
    echo "it skips anything it already created."
  fi
}
trap on_exit EXIT

echo "Metrino install"
echo

# ---- Tools and cluster ---------------------------------------------------------------------------------------

check_tools
echo
show_cluster
if ! yes_no "Install Metrino on this cluster?" Y; then
  echo "Nothing was changed. Point kubectl at the right cluster, then run this again."
  exit 0
fi
echo

# ---- Questions -----------------------------------------------------------------------------------------------

namespace_exists=no
while true; do
  ask namespace "Namespace" metrino
  if ! [[ $namespace =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || [ "${#namespace}" -gt 63 ]; then
    echo "  Namespaces use lowercase letters, digits and hyphens, and don't start or end with a hyphen."
    continue
  fi
  if kubectl get namespace "$namespace" >/dev/null 2>&1; then
    namespace_exists=yes
    if [ -n "$(kubectl get all -n "$namespace" -o name 2>/dev/null)" ]; then
      echo "  The namespace $namespace already has things in it. Metrino can share it, but it's simpler on its own."
      if ! yes_no "  Use $namespace anyway?" N; then
        echo "Nothing was changed. Run this again and choose another namespace."
        exit 0
      fi
    fi
  fi
  break
done

while true; do
  ask release "App name" metrino
  if valid_app_name "$release"; then break; fi
  echo "  App names use lowercase letters, digits and hyphens, start with a letter, don't end with a hyphen,"
  echo "  and are at most 40 characters."
done

ask_host metabase_host "Metabase web address, e.g. metabase.example.org (blank for none yet)" no
echo

web=no
web_host=
if yes_no "Set up the web frontend (docs and admin site, with Google sign-in)?" N; then
  web=yes
  ask_host web_host "Web frontend address, e.g. metrino.example.org" yes
  echo "  You need a Google OAuth client. Here's where to get one:"
  echo "    $DOCS_URL#create-the-web-frontend-s-secret"
  echo "  Add this as its authorized redirect URI:"
  echo "    https://$web_host/oauth2/callback"
  client_id=
  while [ -z "$client_id" ]; do ask client_id "Google client ID"; done
  client_secret=
  while [ -z "$client_secret" ]; do ask_secret client_secret "Google client secret"; done
fi

# Every line this script fills in must still be there, before anything changes.
for key in metabase-ingress-enabled metabase-host web-enabled web-host metabase-link-url; do
  read_marked "$VALUES" "$key" >/dev/null
done
for key in release-name namespace; do
  read_marked "$WORKFLOW" "$key" >/dev/null
done

# Where the Deploy workflow's login goes: straight into GitHub with gh, or shown for you to add.
github_repo=
if [ -n "${GH_USER:-}" ]; then
  github_repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null) || github_repo=
fi

# ---- Summary -------------------------------------------------------------------------------------------------

echo
echo "This will:"
if [ "$namespace_exists" = yes ]; then
  echo "  - use the existing namespace $namespace"
else
  echo "  - create the namespace $namespace"
fi
echo "  - create Trino's Secrets: trino-password, trino-internal-secret, trino-tls"
[ "$web" = yes ] && echo "  - create the web-oauth2-proxy Secret"
echo "  - create a github-deployer account that the Deploy workflow uses"
if [ -n "$github_repo" ]; then
  echo "  - store its kubeconfig as the KUBECONFIG secret in $github_repo"
else
  echo "  - show its kubeconfig, for you to add to GitHub as the KUBECONFIG secret"
fi
if [ -n "$metabase_host" ] && [ "$web" = yes ]; then
  echo "  - set the Metabase and web frontend addresses in values.yaml"
elif [ -n "$metabase_host" ]; then
  echo "  - set the Metabase address in values.yaml"
elif [ "$web" = yes ]; then
  echo "  - set the web frontend address in values.yaml"
fi
echo "  - set the app name and namespace in $WORKFLOW"
if ! yes_no "Go ahead?" Y; then
  echo "Nothing was changed."
  exit 0
fi
echo

# ---- Changes -------------------------------------------------------------------------------------------------

# Temporary files (the Deploy workflow's kubeconfig) live here, readable only by you, and go when this ends.
work=$(umask 077 && mktemp -d)

if [ "$namespace_exists" = yes ]; then
  echo "  ✓ namespace $namespace (already exists)"
else
  kubectl create namespace "$namespace" >/dev/null
  echo "  ✓ namespace $namespace"
fi
create_trino_secrets "$namespace" "$release"
if [ "$web" = yes ]; then
  printf '%s' "$client_secret" | create_web_secret "$namespace" "$client_id"
fi
create_ci_access "$namespace"

(umask 077 && ci_kubeconfig "$namespace" > "$work/kubeconfig")
stored=no
if [ -n "$github_repo" ]; then
  if store_kubeconfig_secret "$work/kubeconfig" "$github_repo"; then
    stored=yes
    echo "  ✓ KUBECONFIG secret"
  else
    # Storing a repo secret needs admin rights on the repo, which an organization's repo may not give you.
    echo "  ! gh couldn't store it in $github_repo (you may need admin rights on the repo). Ask a repo admin to"
    echo "    add it, or add it yourself if you can."
  fi
fi
if [ "$stored" = no ]; then
  echo "  ! Add this kubeconfig to GitHub yourself, as a secret named KUBECONFIG, in your repo's"
  echo "    Settings > Secrets and variables > Actions > New repository secret"
  echo "    It's a password for your cluster: don't commit it, or save or share it anywhere else."
  echo "    It's only shown this once. To get a new one, delete the KUBECONFIG secret and see AGENTS.md."
  echo "----- copy from the next line -----"
  cat "$work/kubeconfig"
  echo "----- to the line before this one -----"
fi

if [ -n "$metabase_host" ]; then
  set_marked "$VALUES" metabase-ingress-enabled true
  set_marked "$VALUES" metabase-host "\"$metabase_host\""
  set_marked "$VALUES" metabase-link-url "\"https://$metabase_host\""
fi
if [ "$web" = yes ]; then
  set_marked "$VALUES" web-enabled true
  set_marked "$VALUES" web-host "\"$web_host\""
fi
echo "  ✓ values.yaml"

# Last, because these mark the install as finished.
set_marked "$WORKFLOW" namespace "\"$namespace\""
set_marked "$WORKFLOW" release-name "\"$release\""
echo "  ✓ $WORKFLOW"

# ---- Next steps ----------------------------------------------------------------------------------------------

hosts=
[ -n "$metabase_host" ] && hosts=$metabase_host
[ -n "$web_host" ] && hosts=${hosts:+$hosts and }$web_host
step=3

echo
echo "Done! Next steps:"
echo "  1. Commit and push the changes:"
echo "       git add values.yaml $WORKFLOW"
echo "       git commit -m \"Install Metrino\" && git push"
echo "  2. Run the Deploy workflow from your repo's Actions tab."
if [ -n "$hosts" ]; then
  echo "  $step. Point $hosts at the address from:"
  echo "       kubectl get ingress -n $namespace"
  step=$((step + 1))
fi
if [ -z "$metabase_host" ]; then
  echo "  $step. Metabase has no web address yet. To open it from this computer, run:"
  echo "       kubectl port-forward -n $namespace service/$release-metabase-service 3000:80"
  echo "     and go to http://localhost:3000. To give it one later, set ingress in values.yaml."
  step=$((step + 1))
fi
echo "  $step. Open Metabase, finish its setup, and create an API key:"
echo "       $DOCS_URL#create-the-metabase-api-key"
