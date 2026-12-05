# The run-once setup functions (scripts/setup-lib.sh) and the justfile recipes that call them.

setup() {
  load helpers
  load_setup_lib
  copy_repo
  use_stubs
}

@test "create_namespace creates a missing namespace" {
  stub_cluster
  run create_namespace ns
  [ "$status" -eq 0 ]
  [ "$output" = "  ✓ namespace ns" ]
  grep -qx "kubectl create namespace ns" "$CALLS"
}

@test "create_namespace skips an existing namespace" {
  stub_output kubectl "get namespace ns" "namespace/ns"
  stub_cluster
  run create_namespace ns
  [ "$status" -eq 0 ]
  [ "$output" = "  - namespace ns already exists, skipping." ]
  ! grep -q "create namespace" "$CALLS"
}

@test "create_login_secrets passes no password as an argument" {
  stub_cluster
  run create_login_secrets ns
  [ "$status" -eq 0 ]
  [ "$output" = "  ✓ trino-password" ]
  grep -q "kubectl create secret generic trino-password -n ns" "$CALLS"
  ! grep -q PASSWORDVALUE "$CALLS"
}

@test "create_shared_secret passes no secret as an argument" {
  stub_cluster
  run create_shared_secret ns
  [ "$status" -eq 0 ]
  [ "$output" = "  ✓ trino-internal-secret" ]
  grep -q "kubectl create secret generic trino-internal-secret -n ns" "$CALLS"
  ! grep -q PASSWORDVALUE "$CALLS"
}

@test "create_tls_secret covers Trino's Service and lasts 825 days" {
  stub_cluster
  run create_tls_secret ns app
  [ "$status" -eq 0 ]
  [ "$output" = "  ✓ trino-tls (valid for 825 days)" ]
  grep "^openssl req" "$CALLS" | grep -q "DNS:app-trino.ns.svc.cluster.local"
  grep "^openssl req" "$CALLS" | grep -q -- "-days 825"
  grep -q "kubectl create secret generic trino-tls -n ns" "$CALLS"
}

@test "the generated files are removed afterwards" {
  stub_cluster
  export TMPDIR=$BATS_TEST_TMPDIR/tmp
  mkdir -p "$TMPDIR"
  create_login_secrets ns
  create_shared_secret ns
  create_tls_secret ns app
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "each Secret function skips its Secret when it exists" {
  local fn name
  for fn in create_login_secrets:trino-password create_shared_secret:trino-internal-secret \
    create_tls_secret:trino-tls create_web_secret:web-oauth2-proxy; do
    name=${fn#*:}
    rm -rf "$STUB_DIR" "$BATS_TEST_TMPDIR/stubs"; mkdir -p "$STUB_DIR" "$BATS_TEST_TMPDIR/stubs"; : > "$CALLS"
    stub_output kubectl "get secret $name" "secret/$name"
    stub_cluster
    run "${fn%%:*}" ns app <<< "CLIENTSECRET"
    [ "$status" -eq 0 ] || { echo "$fn: $output"; false; }
    [ "$output" = "  - $name already exists in ns, skipping." ] || { echo "$fn: $output"; false; }
    ! grep -q "create secret generic $name" "$CALLS"
  done
}

@test "create_web_secret sends the client secret on stdin" {
  stub_cluster
  run create_web_secret ns my-client-id <<< "CLIENTSECRET"
  [ "$status" -eq 0 ]
  [ "$output" = "  ✓ web-oauth2-proxy" ]
  grep -q "create secret generic web-oauth2-proxy -n ns" "$CALLS"
  ! grep -q CLIENTSECRET "$CALLS"
  grep -qx CLIENTSECRET "$BATS_TEST_TMPDIR"/stdin.kubectl.*
}

@test "create_web_secret refuses an empty client secret" {
  stub_cluster
  run create_web_secret ns my-client-id <<< ""
  [ "$status" -eq 1 ]
  [[ "$output" == *"The client secret is empty."* ]]
  ! grep -q "create secret" "$CALLS"
}

@test "names" {
  valid_namespace metrino
  valid_namespace 2-data
  ! valid_namespace Metrino
  ! valid_namespace -x
  ! valid_namespace "$(printf 'a%.0s' {1..64})"
  valid_app_name metrino
  ! valid_app_name My_App
  [ "$(trino_host trino)" = trino ]
  [ "$(trino_host metrino)" = metrino-trino ]
}

@test "just create-tls-secret uses the justfile's names" {
  stub_cluster
  cd "$REPO"
  run just create-tls-secret
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  grep "^openssl req" "$CALLS" | grep -q "DNS:metrino-trino.metrino.svc.cluster.local"
}

@test "just create-web-secret asks for the client secret without passing it as an argument" {
  stub_cluster
  cd "$REPO"
  run bash -c 'echo CLIENTSECRET | just create-web-secret my-client-id'
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"Google client secret (hidden):"* ]]
  ! grep -q CLIENTSECRET "$CALLS"
  grep -q "create secret generic web-oauth2-proxy -n metrino --from-literal=client-id=my-client-id" "$CALLS"
}

@test "just --list marks the five setup recipes, and only those" {
  cd "$BATS_TEST_DIRNAME/.."
  run just --list
  [ "$status" -eq 0 ]
  [ "$(grep -c '\[setup, run once\]' <<< "$output")" -eq 5 ]
  local recipe
  for recipe in create-namespace create-login-secrets create-shared-secret create-tls-secret create-web-secret; do
    grep -E "^ +$recipe( |$).*\[setup, run once\]" <<< "$output" || { echo "not marked: $recipe"; false; }
  done
}

@test "create_login_secrets stops, saying where to get htpasswd, when it isn't installed" {
  stub_cluster
  rm "$STUB_DIR/htpasswd"
  run create_login_secrets ns
  [ "$status" -ne 0 ]
  [[ "$output" == *"htpasswd"*"apache2-utils"* ]] || { echo "$output"; false; }
  ! grep -q "create secret" "$CALLS"
}

@test "a failing openssl stops the Secret functions before they create anything" {
  local fn
  for fn in create_login_secrets create_shared_secret create_web_secret; do
    rm -rf "$STUB_DIR" "$BATS_TEST_TMPDIR/stubs"; mkdir -p "$STUB_DIR" "$BATS_TEST_TMPDIR/stubs"; : > "$CALLS"
    stub_fail openssl "rand"
    stub_cluster
    run "$fn" ns my-client-id <<< "CLIENTSECRET"
    [ "$status" -ne 0 ] || { echo "$fn passed: $output"; false; }
    ! grep -q "create secret" "$CALLS" || { echo "$fn created a Secret"; false; }
  done
}

@test "app names up to 40 characters are accepted, and longer or malformed ones refused" {
  valid_app_name "a$(printf 'b%.0s' {1..39})"
  ! valid_app_name "a$(printf 'b%.0s' {1..40})"
  ! valid_app_name 2bad
  ! valid_app_name bad-
  ! valid_app_name ""
}
