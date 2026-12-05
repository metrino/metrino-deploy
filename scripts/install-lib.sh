# shellcheck shell=bash
# Functions for install.sh. Sourced, never run on its own. tests/ tests each one with fake kubectl, helm and
# gh commands.
#
# Settings that more than one tool reads live on lines that end with a marker comment, like
#   host: ""  # install.sh: metabase-host
# in values.yaml and .github/workflows/deploy.yaml. read_marked and set_marked find a line by its marker, so
# the rest of the file, comments included, stays as the person wrote it, with no yq needed.

# shellcheck disable=SC2034 # used by install.sh
DOCS_URL=https://metrino.github.io/metrino/deployment.html

# The line number of FILE's line ending with "# install.sh: KEY". Fails, naming both, if there isn't one.
_marked_line() {
  local file=$1 key=$2 line
  line=$(grep -n -m 1 -E "# install\.sh: ${key}[[:space:]]*\$" "$file" | cut -d: -f1) || true
  if [ -z "$line" ]; then
    echo "$file has no \"# install.sh: $key\" line. Put it back (see the template's copy of this file)." >&2
    return 1
  fi
  echo "$line"
}

# read_marked FILE KEY: prints the value on the marked line, without surrounding quotes.
read_marked() {
  local file=$1 key=$2 line
  line=$(_marked_line "$file" "$key") || return 1
  # The value is between the first ": " and the marker comment.
  sed -n "${line}p" "$file" | sed -E -e 's/^[^:]*:[[:space:]]*//' -e 's/[[:space:]]*# install\.sh: .*$//' \
    -e 's/^"(.*)"$/\1/' -e "s/^'(.*)'\$/\\1/"
}

# set_marked FILE KEY VALUE: replaces the marked line's value with VALUE, written as-is, so callers quote
# strings ('"metrino"') and pass booleans bare (true). Leaves every other line alone.
set_marked() {
  local file=$1 key=$2 value=$3 line tmp
  line=$(_marked_line "$file" "$key") || return 1
  tmp=$(mktemp "$file.XXXXXX")
  # awk takes the value from the environment, so slashes and ampersands in it need no escaping.
  VALUE=$value awk -v n="$line" -v key="$key" '
    NR == n {
      colon = index($0, ":")
      print substr($0, 1, colon) " " ENVIRON["VALUE"] "  # install.sh: " key
      next
    }
    { print }
  ' "$file" > "$tmp"
  # Copy back over the original rather than moving, so the file keeps its permissions.
  cat "$tmp" > "$file"
  rm -f "$tmp"
}

# valid_app_name NAME: lowercase letters, digits and hyphens, starting with a letter and not ending with a
# hyphen, at most 40 characters. The chart names things after it, the longest being
# <app>-prometheus-pushgateway, and Kubernetes allows 63.
valid_app_name() {
  local name=$1
  [ "${#name}" -le 40 ] && [[ $name =~ ^[a-z]([-a-z0-9]*[a-z0-9])?$ ]]
}

# trino_host APP: the name of Trino's Service, which its certificate must match. The Trino chart drops the
# app name when it's "trino" itself.
trino_host() {
  if [ "$1" = trino ]; then echo trino; else echo "$1-trino"; fi
}

# installed_names WORKFLOW: prints "<release> <namespace>" when install.sh has written both into the Deploy
# workflow, which it does as its very last step. Prints nothing otherwise.
installed_names() {
  local release namespace
  release=$(read_marked "$1" release-name) || return 1
  namespace=$(read_marked "$1" namespace) || return 1
  if [ -n "$release" ] && [ -n "$namespace" ]; then
    echo "$release $namespace"
  fi
}

# The template repo's top folder, so the functions below find deploy/ wherever they're run from.
INSTALL_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

# check_tools: a line for each tool install.sh needs, with where to get the missing ones. gh is optional.
# Fails if a required tool is missing. Sets GH_USER when gh is installed and signed in.
check_tools() {
  local missing=0 tool
  GH_USER=
  echo "Checking tools..."
  for tool in kubectl helm openssl htpasswd; do
    if command -v "$tool" >/dev/null; then
      echo "  ✓ $tool"
      continue
    fi
    missing=1
    case $tool in
      kubectl) echo "  ✗ kubectl: install it from https://kubernetes.io/docs/tasks/tools/" ;;
      helm) echo "  ✗ helm: install it from https://helm.sh/docs/intro/install/" ;;
      openssl) echo "  ✗ openssl: install it with your package manager (https://www.openssl.org/)" ;;
      htpasswd) echo "  ✗ htpasswd: it's in the apache2-utils package on Debian/Ubuntu and httpd-tools on Fedora/RHEL" ;;
    esac
  done
  if ! command -v gh >/dev/null; then
    echo "  - gh isn't installed. It's optional: with it, this script stores the Deploy workflow's login in"
    echo "    GitHub for you (https://cli.github.com)."
  elif GH_USER=$(gh api user --jq .login 2>/dev/null) && [ -n "$GH_USER" ]; then
    echo "  ✓ gh (signed in as $GH_USER)"
  else
    GH_USER=
    echo "  - gh isn't signed in (run: gh auth login). It's optional: signed in, this script stores the Deploy"
    echo "    workflow's login in GitHub for you."
  fi
  if [ "$missing" = 1 ]; then
    echo "Install the missing tools, then run this again."
    return 1
  fi
}

# show_cluster: shows which cluster kubectl is connected to. Fails, pointing at the docs, when it can't connect.
show_cluster() {
  local version
  echo "Checking your cluster..."
  version=$(kubectl version --request-timeout=20s 2>/dev/null | sed -n 's/^Server Version: //p') || version=
  if [ -z "$version" ]; then
    echo "  kubectl can't connect to a cluster. You need a kubeconfig file for your cluster first:"
    echo "    $DOCS_URL#getting-a-kubeconfig"
    return 1
  fi
  echo "  Context:  $(kubectl config current-context)"
  echo "  Address:  $(kubectl config view --minify -o 'jsonpath={.clusters[0].cluster.server}')"
  echo "  Version:  $version"
  echo "  GitHub's runners must be able to reach this address for the Deploy workflow to work."
}

# secret_exists NS NAME
secret_exists() {
  kubectl get secret "$2" -n "$1" >/dev/null 2>&1
}

# create_trino_secrets NS APP: Trino's passwords, the secret its nodes share, and its HTTPS certificate, the same
# as the Manual installation steps in the docs. Skips any that already exist. The passwords go to kubectl in
# files, never as arguments, and the files are removed when it's done. Runs in a subshell for that cleanup.
create_trino_secrets() (
  set -euo pipefail
  local ns=$1 app=$2 dir host
  dir=$(mktemp -d)
  trap 'rm -rf "$dir"' EXIT

  if secret_exists "$ns" trino-password; then
    echo "  ✓ trino-password (already exists)"
  else
    printf '%s' "$(openssl rand -base64 24)" > "$dir/metabase"
    printf '%s' "$(openssl rand -base64 24)" > "$dir/prometheus"
    htpasswd -i -B -C 10 -c "$dir/password.db" metabase < "$dir/metabase" 2>/dev/null
    htpasswd -i -B -C 10 "$dir/password.db" prometheus < "$dir/prometheus" 2>/dev/null
    kubectl create secret generic trino-password -n "$ns" --from-file=metabase="$dir/metabase" \
      --from-file=prometheus="$dir/prometheus" --from-file=password.db="$dir/password.db" >/dev/null
    echo "  ✓ trino-password"
  fi

  if secret_exists "$ns" trino-internal-secret; then
    echo "  ✓ trino-internal-secret (already exists)"
  else
    printf '%s' "$(openssl rand -base64 24)" > "$dir/shared"
    kubectl create secret generic trino-internal-secret -n "$ns" \
      --from-file=INTERNAL_SHARED_SECRET="$dir/shared" >/dev/null
    echo "  ✓ trino-internal-secret"
  fi

  if secret_exists "$ns" trino-tls; then
    echo "  ✓ trino-tls (already exists)"
  else
    host=$(trino_host "$app")
    openssl req -x509 -newkey rsa:2048 -nodes -days 825 -subj "/CN=trino" \
      -addext "subjectAltName=DNS:$host,DNS:$host.$ns,DNS:$host.$ns.svc,DNS:$host.$ns.svc.cluster.local,DNS:localhost" \
      -keyout "$dir/trino.key" -out "$dir/trino.crt" 2>/dev/null
    cat "$dir/trino.key" "$dir/trino.crt" > "$dir/trino.pem"
    kubectl create secret generic trino-tls -n "$ns" --from-file=trino.pem="$dir/trino.pem" \
      --from-file=trino.crt="$dir/trino.crt" >/dev/null
    echo "  ✓ trino-tls (valid for 825 days)"
  fi
)

# create_web_secret NS CLIENT_ID: the web frontend's Google sign-in Secret. Reads the client secret from stdin,
# so it never appears in an argument. Skips it if it already exists.
create_web_secret() (
  set -euo pipefail
  local ns=$1 client_id=$2 dir
  if secret_exists "$ns" web-oauth2-proxy; then
    echo "  ✓ web-oauth2-proxy (already exists)"
    return 0
  fi
  dir=$(mktemp -d)
  trap 'rm -rf "$dir"' EXIT
  printf '%s' "$(openssl rand -base64 32 | tr -- '+/' '-_')" > "$dir/cookie"
  kubectl create secret generic web-oauth2-proxy -n "$ns" --from-literal=client-id="$client_id" \
    --from-file=client-secret=/dev/stdin --from-file=cookie-secret="$dir/cookie" >/dev/null
  echo "  ✓ web-oauth2-proxy"
)

# create_ci_access NS: the Deploy workflow's account (deploy/ci-access.yaml), in namespace NS. The file names a
# namespace only for the binding's subject, which must match NS.
create_ci_access() {
  local ns=$1 manifest
  manifest=$(sed -E "s/^([[:space:]]*namespace:).*/\\1 $ns/" "$INSTALL_ROOT/deploy/ci-access.yaml") || return 1
  kubectl apply -n "$ns" -f - <<< "$manifest" >/dev/null || return 1
  echo "  ✓ github-deployer"
}

# ci_kubeconfig NS: prints a kubeconfig for the github-deployer account: the cluster's address and certificate
# authority from your current kubeconfig, and the account's token. Nothing else from your kubeconfig is
# copied, so it works without your cloud provider's login tools. Waits up to 30 seconds for Kubernetes to fill
# in the token.
ci_kubeconfig() {
  local ns=$1 server ca token='' tries=${CI_TOKEN_TRIES:-30} i
  server=$(kubectl config view --minify --flatten -o 'jsonpath={.clusters[0].cluster.server}')
  ca=$(kubectl config view --minify --flatten -o 'jsonpath={.clusters[0].cluster.certificate-authority-data}')
  for ((i = 1; i <= tries; i++)); do
    token=$(kubectl get secret github-deployer-token -n "$ns" -o 'jsonpath={.data.token}' 2>/dev/null) || token=
    [ -n "$token" ] && break
    [ "$i" -lt "$tries" ] && sleep 1
  done
  if [ -z "$token" ]; then
    echo "The github-deployer token wasn't created after 30 seconds. Check it with:" >&2
    echo "  kubectl describe secret github-deployer-token -n $ns" >&2
    return 1
  fi
  token=$(base64 --decode <<< "$token")
  cat <<KUBECONFIG
apiVersion: v1
kind: Config
clusters:
  - name: metrino
    cluster:
      server: $server
KUBECONFIG
  if [ -n "$ca" ]; then
    echo "      certificate-authority-data: $ca"
  fi
  cat <<KUBECONFIG
users:
  - name: github-deployer
    user:
      token: $token
contexts:
  - name: github-deployer
    context:
      cluster: metrino
      user: github-deployer
      namespace: $ns
current-context: github-deployer
KUBECONFIG
}

# store_kubeconfig_secret FILE REPO: saves FILE as the KUBECONFIG secret in the GitHub repo REPO (owner/name).
store_kubeconfig_secret() {
  gh secret set KUBECONFIG --repo "$2" < "$1" >/dev/null
}
