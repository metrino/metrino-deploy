# The justfile's names and its day-to-day recipes, run in a copy of the repo against fake commands.

setup() {
  load helpers
  copy_repo
  use_stubs
  cd "$REPO"
}

# The three Secrets the chart needs, as present, with trino-tls made for APP in NS (default metrino, metrino).
secrets_exist() {
  local app=${1:-metrino} ns=${2:-metrino} name
  stub_output kubectl "jsonpath={.data.trino" "Q0VSVA=="
  stub_output openssl "x509" "            X509v3 Subject Alternative Name: "$'\n'"                DNS:$app-trino, DNS:$app-trino.$ns.svc.cluster.local, DNS:localhost"
  for name in trino-password trino-internal-secret trino-tls; do
    stub_output kubectl "get secret $name" "secret/$name"
  done
}

@test "just deploy installs the pinned chart with the justfile's names" {
  secrets_exist
  stub_cluster
  run just deploy
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  grep -q "^helm upgrade --install metrino oci://ghcr.io/metrino/metrino/charts/metrino --version 0.1.0 -n metrino -f values.yaml --set-file accessPolicy.rules=rules/rules.rego --wait --timeout 10m$" "$CALLS"
}

@test "changing the names at the top of the justfile changes what's deployed" {
  sed -i 's/^app := .*/app := "data"/; s/^namespace := .*/namespace := "analytics"/' justfile
  secrets_exist data analytics
  stub_cluster
  run just deploy
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  grep -q "^helm upgrade --install data .* -n analytics " "$CALLS"
  grep -q "kubectl get secret trino-tls -n analytics" "$CALLS"
}

@test "just deploy stops before Helm when a Secret is missing, naming the recipe that makes it" {
  stub_output kubectl "get secret trino-password" "secret/trino-password"
  stub_output kubectl "get secret trino-internal-secret" "secret/trino-internal-secret"
  stub_cluster
  run just deploy
  [ "$status" -ne 0 ]
  [[ "$output" == *"trino-tls"*"just create-tls-secret"* ]]
  [[ "$output" != *"just create-login-secrets"* ]]
  ! grep -q "^helm" "$CALLS"
}

@test "an invalid app name stops every recipe that uses it, before kubectl or helm" {
  sed -i 's/^app := .*/app := "My_App"/' justfile
  stub_cluster
  local recipe
  for recipe in deploy create-namespace create-tls-secret template; do
    run just "$recipe"
    [ "$status" -ne 0 ] || { echo "$recipe passed"; false; }
    [[ "$output" == *"app in the justfile must be lowercase letters, digits and hyphens"* ]] || { echo "$recipe: $output"; false; }
  done
  [ ! -s "$CALLS" ]
}

@test "an invalid namespace stops the recipes too" {
  sed -i 's/^namespace := .*/namespace := "-data"/' justfile
  stub_cluster
  run just create-namespace
  [ "$status" -ne 0 ]
  [[ "$output" == *"namespace in the justfile must be"* ]]
  [ ! -s "$CALLS" ]
}

@test "just template renders with the justfile's names" {
  stub_cluster
  run just template
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  grep -q "^helm template metrino oci://ghcr.io/metrino/metrino/charts/metrino --version 0.1.0 -n metrino -f values.yaml" "$CALLS"
}

@test "just deploy shows kubectl's error, not 'run the setup recipes', when it can't read the Secrets" {
  stub_exec kubectl "get secret" 'echo "Error from server (Forbidden): secrets \"trino-password\" is forbidden" >&2; exit 1'
  stub_cluster
  run just deploy
  [ "$status" -ne 0 ]
  [[ "$output" == *"Forbidden"* ]]
  [[ "$output" == *'"Log in to your cluster"'* ]]
  [[ "$output" != *"Run the setup recipes"* ]]
  ! grep -q "^helm" "$CALLS"
}

@test "just deploy stops when trino-tls was made for a different app name" {
  secrets_exist metrino metrino
  stub_cluster
  sed -i 's/^app := .*/app := "data"/' justfile
  run just deploy
  [ "$status" -ne 0 ]
  [[ "$output" == *"trino-tls"*"data-trino.metrino.svc.cluster.local"* ]] || { echo "$output"; false; }
  [[ "$output" == *"kubectl delete secret trino-tls -n metrino"*"just create-tls-secret"* ]]
  ! grep -q "^helm" "$CALLS"
}

@test "just rotate-api-key refuses an empty key and changes nothing" {
  stub_cluster
  run bash -c 'echo "" | just rotate-api-key'
  [ "$status" -ne 0 ]
  [[ "$output" == *"The API key is empty."* ]]
  ! grep -q "^kubectl" "$CALLS"
}

@test "just rotate-api-key stores the key without passing it as an argument" {
  stub_cluster
  run bash -c 'echo APIKEYVALUE | just rotate-api-key'
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  grep -q "create secret generic metabase-api-key -n metrino" "$CALLS"
  ! grep -q APIKEYVALUE "$CALLS"
}

@test "just lists the setup recipes in the order they're run, each with a whole sentence" {
  run just
  [ "$status" -eq 0 ]
  order=$(grep -oE '^ +create-[a-z-]+' <<< "$output" | tr -d ' ' | tr '\n' ' ')
  [ "$order" = "create-namespace create-login-secrets create-shared-secret create-tls-secret create-web-secret " ] || { echo "$order"; false; }
  # A description that starts lowercase is the end of a sentence cut off by just, which shows one line.
  ! grep -E '# [a-z]' <<< "$output" || { echo "cut-off descriptions above"; false; }
}
