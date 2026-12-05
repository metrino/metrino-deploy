# The justfile's names and its day-to-day recipes, run in a copy of the repo against fake commands.

setup() {
  load helpers
  copy_repo
  use_stubs
  cd "$REPO"
}

# The three Secrets the chart needs, as present.
secrets_exist() {
  local name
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
  secrets_exist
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

@test "values.yaml has no install.sh marker comments" {
  ! grep -q "# install.sh:" values.yaml
}
