# shellcheck shell=bash
# Functions for the justfile's setup recipes, the ones you run once when first installing. Sourced, never run on
# its own; tests/setup.bats tests each one with fake kubectl and openssl commands.
#
# Each one skips what already exists, so running a recipe again never replaces a working password or
# certificate. Secret values reach kubectl in files or on stdin, never as command-line arguments, which other
# users of the machine could see.

# valid_app_name NAME: lowercase letters, digits and hyphens, starting with a letter and not ending with a
# hyphen, at most 40 characters. The chart names things after it, the longest being
# <app>-prometheus-pushgateway, and Kubernetes allows 63.
valid_app_name() {
  local name=$1
  [ "${#name}" -le 40 ] && [[ $name =~ ^[a-z]([-a-z0-9]*[a-z0-9])?$ ]]
}

# valid_namespace NAME: lowercase letters, digits and hyphens, not starting or ending with a hyphen, at most 63
# characters.
valid_namespace() {
  local name=$1
  [ "${#name}" -le 63 ] && [[ $name =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]]
}

# trino_host APP: the name of Trino's Service, which its certificate must match. The Trino chart drops the app
# name when it's "trino" itself.
trino_host() {
  if [ "$1" = trino ]; then echo trino; else echo "$1-trino"; fi
}

# secret_exists NS NAME
secret_exists() {
  kubectl get secret "$2" -n "$1" >/dev/null 2>&1
}

_skip() {
  echo "  - $1 already exists in $2, skipping."
}

# create_namespace NS
create_namespace() {
  local ns=$1
  if kubectl get namespace "$ns" >/dev/null 2>&1; then
    echo "  - namespace $ns already exists, skipping."
    return 0
  fi
  kubectl create namespace "$ns" >/dev/null
  echo "  ✓ namespace $ns"
}

# create_login_secrets NS: the trino-password Secret, with passwords for Trino's metabase and prometheus
# accounts and the password file Trino checks them against. Runs in a subshell, which removes its files on exit.
create_login_secrets() (
  set -euo pipefail
  local ns=$1 dir
  if secret_exists "$ns" trino-password; then _skip trino-password "$ns"; return 0; fi
  dir=$(umask 077 && mktemp -d)
  trap 'rm -rf "$dir"' EXIT
  printf '%s' "$(openssl rand -base64 24)" > "$dir/metabase"
  printf '%s' "$(openssl rand -base64 24)" > "$dir/prometheus"
  htpasswd -i -B -C 10 -c "$dir/password.db" metabase < "$dir/metabase" 2>/dev/null
  htpasswd -i -B -C 10 "$dir/password.db" prometheus < "$dir/prometheus" 2>/dev/null
  kubectl create secret generic trino-password -n "$ns" --from-file=metabase="$dir/metabase" \
    --from-file=prometheus="$dir/prometheus" --from-file=password.db="$dir/password.db" >/dev/null
  echo "  ✓ trino-password"
)

# create_shared_secret NS: the trino-internal-secret Secret, which Trino's nodes use to trust each other.
create_shared_secret() (
  set -euo pipefail
  local ns=$1 dir
  if secret_exists "$ns" trino-internal-secret; then _skip trino-internal-secret "$ns"; return 0; fi
  dir=$(umask 077 && mktemp -d)
  trap 'rm -rf "$dir"' EXIT
  printf '%s' "$(openssl rand -base64 24)" > "$dir/shared"
  kubectl create secret generic trino-internal-secret -n "$ns" \
    --from-file=INTERNAL_SHARED_SECRET="$dir/shared" >/dev/null
  echo "  ✓ trino-internal-secret"
)

# create_tls_secret NS APP: the trino-tls Secret, a self-signed certificate for Trino's HTTPS, valid for
# Trino's Service in NS.
create_tls_secret() (
  set -euo pipefail
  local ns=$1 app=$2 dir host
  if secret_exists "$ns" trino-tls; then _skip trino-tls "$ns"; return 0; fi
  dir=$(umask 077 && mktemp -d)
  trap 'rm -rf "$dir"' EXIT
  host=$(trino_host "$app")
  openssl req -x509 -newkey rsa:2048 -nodes -days 825 -subj "/CN=trino" \
    -addext "subjectAltName=DNS:$host,DNS:$host.$ns,DNS:$host.$ns.svc,DNS:$host.$ns.svc.cluster.local,DNS:localhost" \
    -keyout "$dir/trino.key" -out "$dir/trino.crt" 2>/dev/null
  cat "$dir/trino.key" "$dir/trino.crt" > "$dir/trino.pem"
  kubectl create secret generic trino-tls -n "$ns" --from-file=trino.pem="$dir/trino.pem" \
    --from-file=trino.crt="$dir/trino.crt" >/dev/null
  echo "  ✓ trino-tls (valid for 825 days)"
)

# create_web_secret NS CLIENT_ID: the web frontend's Google sign-in Secret. Reads the client secret from stdin.
create_web_secret() (
  set -euo pipefail
  local ns=$1 client_id=$2 dir secret
  if secret_exists "$ns" web-oauth2-proxy; then _skip web-oauth2-proxy "$ns"; return 0; fi
  IFS= read -r secret || true
  if [ -z "$secret" ]; then
    echo "The client secret is empty. Run it again and paste the secret from the Google Cloud console." >&2
    return 1
  fi
  dir=$(umask 077 && mktemp -d)
  trap 'rm -rf "$dir"' EXIT
  printf '%s' "$(openssl rand -base64 32 | tr -- '+/' '-_')" > "$dir/cookie"
  printf '%s' "$secret" | kubectl create secret generic web-oauth2-proxy -n "$ns" \
    --from-literal=client-id="$client_id" --from-file=client-secret=/dev/stdin \
    --from-file=cookie-secret="$dir/cookie" >/dev/null
  echo "  ✓ web-oauth2-proxy"
)
