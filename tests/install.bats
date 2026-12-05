# install.sh, run in a copy of the repo against fake kubectl, helm, openssl, htpasswd and gh. Answers are
# piped in, one per line, in the order the script asks:
#   install on this cluster?, namespace, app name, Metabase address, web frontend?,
#   [web address, client ID, client secret,] go ahead?

setup() {
  load helpers
  REPO=$BATS_TEST_TMPDIR/repo
  mkdir -p "$REPO/.github/workflows"
  cp -r "$BATS_TEST_DIRNAME/../install.sh" "$BATS_TEST_DIRNAME/../scripts" "$BATS_TEST_DIRNAME/../deploy" \
    "$BATS_TEST_DIRNAME/../values.yaml" "$REPO/"
  cp "$BATS_TEST_DIRNAME/../.github/workflows/deploy.yaml" "$REPO/.github/workflows/deploy.yaml"
  WORKFLOW=$REPO/.github/workflows/deploy.yaml
  VALUES=$REPO/values.yaml
  use_stubs
  load_lib
}

# install ANSWERS...: runs install.sh with each answer on its own line.
install() {
  run bash -c 'printf "%s\n" "$@" | "$0/install.sh"' "$REPO" "$@"
}

marker() { read_marked "$1" "$2"; }

@test "already installed: says so and runs nothing" {
  set_marked "$WORKFLOW" release-name '"metrino"'
  set_marked "$WORKFLOW" namespace '"data"'
  stub_cluster
  install
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$output" = "Metrino is already installed as metrino in namespace data.
To change its settings, edit values.yaml and run the Deploy workflow from the Actions tab." ]
  [ ! -s "$CALLS" ]
}

@test "defaults: names the namespace and app metrino and turns on the ingress" {
  stub_cluster
  install "" "" "" "metabase.example.org" "n" ""
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(marker "$WORKFLOW" release-name)" = metrino ]
  [ "$(marker "$WORKFLOW" namespace)" = metrino ]
  [ "$(marker "$VALUES" metabase-host)" = metabase.example.org ]
  [ "$(marker "$VALUES" metabase-ingress-enabled)" = true ]
  [ "$(marker "$VALUES" web-enabled)" = false ]
  grep -qx "kubectl create namespace metrino" "$CALLS"
  grep -q "kubectl create secret generic trino-tls -n metrino" "$CALLS"
  grep "^openssl req" "$CALLS" | grep -q "DNS:metrino-trino.metrino.svc.cluster.local"
  [[ "$output" == *"Done! Next steps:"* ]]
  [[ "$output" == *"Point metabase.example.org at the address from:"* ]]
  [[ "$output" == *"#create-the-metabase-api-key"* ]]
}

@test "shows the steps in order" {
  stub_cluster
  install "" "" "" "metabase.example.org" "n" ""
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "${lines[0]}" = "Metrino install" ]
  local previous=0 step at
  for step in "Checking tools" "Checking your cluster" "Install Metrino on this cluster" "Namespace" "App name" \
    "Metabase web address" "Set up the web frontend" "This will:" "Go ahead" "  ✓ namespace" "  ✓ trino-password" \
    "  ✓ github-deployer" "  ! Add this kubeconfig" "  ✓ values.yaml" "  ✓ .github/workflows/deploy.yaml" "Done!"; do
    at=$(grep -nF -m 1 -- "$step" <<< "$output" | cut -d: -f1)
    [ -n "$at" ] || { echo "missing: $step"; return 1; }
    [ "$at" -gt "$previous" ] || { echo "out of order: $step"; return 1; }
    previous=$at
  done
}

@test "declining to use this cluster changes nothing" {
  stub_cluster
  install "n"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  ! grep -qE "kubectl (create|apply)" "$CALLS"
}

@test "declining the summary changes nothing" {
  stub_cluster
  install "" "" "" "metabase.example.org" "n" "n"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  ! grep -qE "kubectl (create|apply)" "$CALLS"
  [ -z "$(marker "$WORKFLOW" release-name)" ]
  [ -z "$(marker "$WORKFLOW" namespace)" ]
  [ "$(marker "$VALUES" metabase-host)" = "" ]
}

@test "an invalid app name is explained and asked again" {
  stub_cluster
  install "" "" "My_App" "my-app" "metabase.example.org" "n" ""
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"lowercase letters, digits and hyphens"* ]]
  [ "$(marker "$WORKFLOW" release-name)" = my-app ]
  grep "^openssl req" "$CALLS" | grep -q "DNS:my-app-trino.metrino.svc.cluster.local"
}

@test "a blank Metabase address leaves the ingress off and shows port-forward" {
  stub_cluster
  install "" "" "" "" "n" ""
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(marker "$VALUES" metabase-ingress-enabled)" = false ]
  [[ "$output" == *"kubectl port-forward -n metrino service/metrino-metabase-service 3000:80"* ]]
}

@test "a namespace with things in it needs confirming, and declining stops" {
  stub_output kubectl "get namespace metrino" "namespace/metrino"
  stub_output kubectl "get all -n metrino" "pod/something-1234"
  stub_cluster
  install "" "" "n"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"already has things in it"* ]]
  ! grep -qE "kubectl (create|apply)" "$CALLS"
}

@test "an empty namespace that exists is used without creating it" {
  stub_output kubectl "get namespace metrino" "namespace/metrino"
  stub_output kubectl "get all -n metrino" ""
  stub_cluster
  install "" "" "" "metabase.example.org" "n" ""
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  ! grep -qx "kubectl create namespace metrino" "$CALLS"
  [[ "$output" == *"✓ namespace metrino (already exists)"* ]]
}

@test "web frontend: shows where to get credentials and keeps the secret hidden" {
  stub_cluster
  install "" "" "" "metabase.example.org" "y" "metrino.example.org" "my-client-id" "CLIENTSECRET" ""
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"https://metrino.example.org/oauth2/callback"* ]]
  [[ "$output" == *"https://metrino.github.io/metrino/deployment.html#create-the-web-frontend-s-secret"* ]]
  [[ "$output" != *CLIENTSECRET* ]]
  ! grep -q CLIENTSECRET "$CALLS"
  grep -q "create secret generic web-oauth2-proxy -n metrino" "$CALLS"
  grep -qx CLIENTSECRET "$BATS_TEST_TMPDIR"/stdin.kubectl.*
  [ "$(marker "$VALUES" web-enabled)" = true ]
  [ "$(marker "$VALUES" web-host)" = metrino.example.org ]
  [ "$(marker "$VALUES" metabase-link-url)" = https://metabase.example.org ]
  [[ "$output" == *"Point metabase.example.org and metrino.example.org at the address from:"* ]]
}

@test "a failed step leaves the install unmarked, so it can run again" {
  stub_fail kubectl "create secret generic trino-tls"
  stub_cluster
  install "" "" "" "metabase.example.org" "n" ""
  [ "$status" -ne 0 ]
  [ -z "$(marker "$WORKFLOW" release-name)" ]
  [ -z "$(marker "$WORKFLOW" namespace)" ]
  [[ "$output" == *"run ./install.sh again"* ]]
}

@test "a missing marker line stops it before it changes the cluster" {
  sed -i '/# install.sh: web-host/d' "$VALUES"
  stub_cluster
  install "" "" "" "metabase.example.org" "n" ""
  [ "$status" -ne 0 ]
  [[ "$output" == *'values.yaml has no "# install.sh: web-host" line'* ]]
  ! grep -qE "kubectl (create|apply)" "$CALLS"
}

@test "a missing marker in the workflow stops it before anything else" {
  sed -i '/# install.sh: namespace/d' "$WORKFLOW"
  stub_cluster
  install
  [ "$status" -ne 0 ]
  [[ "$output" == *'deploy.yaml has no "# install.sh: namespace" line'* ]]
  [ ! -s "$CALLS" ]
}

@test "without gh, prints the kubeconfig once with where to put it" {
  stub_cluster
  install "" "" "" "metabase.example.org" "n" ""
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"Settings > Secrets and variables > Actions > New repository secret"* ]]
  [[ "$output" == *"KUBECONFIG"* ]]
  [ "$(grep -c "token: TOKENVALUE" <<< "$output")" -eq 1 ]
  ! grep -q "gh secret set" "$CALLS"
}

@test "with gh signed in, stores the kubeconfig without printing it" {
  stub_output gh "api user" "your-github-user"
  stub_output gh "repo view" "your-github-user/metrino-deploy"
  stub_cluster
  install "" "" "" "metabase.example.org" "n" ""
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"store its kubeconfig as the KUBECONFIG secret in your-github-user/metrino-deploy"* ]]
  [[ "$output" == *"✓ KUBECONFIG secret"* ]]
  [[ "$output" != *TOKENVALUE* ]]
  grep -qx "gh secret set KUBECONFIG --repo your-github-user/metrino-deploy" "$CALLS"
}

@test "running out of answers stops instead of taking defaults" {
  stub_cluster
  install "" ""
  [ "$status" -ne 0 ]
  ! grep -qE "kubectl (create|apply)" "$CALLS"
}

@test "when gh can't store the secret, shows the kubeconfig instead and finishes" {
  stub_output gh "api user" "your-github-user"
  stub_output gh "repo view" "your-github-user/metrino-deploy"
  stub_fail gh "secret set"
  stub_cluster
  install "" "" "" "metabase.example.org" "n" ""
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"couldn't store it"* ]]
  [[ "$output" == *"Settings > Secrets and variables > Actions > New repository secret"* ]]
  [ "$(grep -c "token: TOKENVALUE" <<< "$output")" -eq 1 ]
  [ "$(marker "$WORKFLOW" release-name)" = metrino ]
}
