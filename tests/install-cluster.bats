setup() {
  load helpers
  load_lib
  use_stubs
}

@test "check_tools names the package for a missing htpasswd" {
  stub kubectl; stub helm; stub openssl
  run check_tools
  [ "$status" -eq 1 ]
  [[ "$output" == *"✓ kubectl"* ]]
  [[ "$output" == *"✗ htpasswd"*"apache2-utils"*"httpd-tools"* ]]
}

@test "check_tools passes without gh, and says it's optional" {
  stub kubectl; stub helm; stub openssl; stub htpasswd
  run check_tools
  [ "$status" -eq 0 ]
  [[ "$output" == *"- gh isn't installed"*"optional"* ]]
}

@test "check_tools shows who gh is signed in as" {
  stub kubectl; stub helm; stub openssl; stub htpasswd
  stub_output gh "api user" "your-github-user"
  run check_tools
  [ "$status" -eq 0 ]
  [[ "$output" == *"✓ gh (signed in as your-github-user)"* ]]
}

@test "show_cluster prints the context, address and version" {
  stub_cluster
  run show_cluster
  [ "$status" -eq 0 ]
  [ "${lines[1]}" = "  Context:  my-cluster" ]
  [ "${lines[2]}" = "  Address:  https://203.0.113.10:6443" ]
  [ "${lines[3]}" = "  Version:  v1.33.4" ]
  [ "${lines[4]}" = "  GitHub's runners must be able to reach this address for the Deploy workflow to work." ]
}

@test "show_cluster points at the kubeconfig docs when kubectl can't connect" {
  stub_fail kubectl "version"
  stub_cluster
  run show_cluster
  [ "$status" -eq 1 ]
  [[ "$output" == *"https://metrino.github.io/metrino/deployment.html#getting-a-kubeconfig"* ]]
}

@test "create_trino_secrets skips a Secret that already exists" {
  stub_output kubectl "get secret trino-password" "secret/trino-password"
  stub_cluster
  run create_trino_secrets ns app
  [ "$status" -eq 0 ]
  [[ "$output" == *"✓ trino-password (already exists)"* ]]
  ! grep -q "create secret generic trino-password" "$CALLS"
  grep -q "kubectl create secret generic trino-internal-secret -n ns" "$CALLS"
  grep -q "kubectl create secret generic trino-tls -n ns" "$CALLS"
  [[ "$output" == *"✓ trino-tls (valid for 825 days)"* ]]
}

@test "no password is passed as an argument" {
  stub_cluster
  run create_trino_secrets ns app
  [ "$status" -eq 0 ]
  grep -q "kubectl create secret generic trino-password" "$CALLS"
  ! grep -q PASSWORDVALUE "$CALLS"
}

@test "the certificate covers Trino's Service in the namespace" {
  stub_cluster
  run create_trino_secrets ns app
  [ "$status" -eq 0 ]
  grep "^openssl req" "$CALLS" | grep -q "DNS:app-trino.ns.svc.cluster.local"
  grep "^openssl req" "$CALLS" | grep -q -- "-days 825"
}

@test "the generated files are removed afterwards" {
  stub_cluster
  export TMPDIR=$BATS_TEST_TMPDIR/tmp
  mkdir -p "$TMPDIR"
  run create_trino_secrets ns app
  [ "$status" -eq 0 ]
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "create_web_secret sends the client secret on stdin" {
  stub_cluster
  run create_web_secret ns my-client-id <<< "CLIENTSECRET"
  [ "$status" -eq 0 ]
  [[ "$output" == *"✓ web-oauth2-proxy"* ]]
  grep -q "create secret generic web-oauth2-proxy -n ns" "$CALLS"
  ! grep -q CLIENTSECRET "$CALLS"
  [[ "$output" != *CLIENTSECRET* ]]
  grep -qx CLIENTSECRET "$BATS_TEST_TMPDIR"/stdin.kubectl.*
}

@test "create_web_secret skips an existing Secret" {
  stub_output kubectl "get secret web-oauth2-proxy" "secret/web-oauth2-proxy"
  stub_cluster
  run create_web_secret ns my-client-id <<< "CLIENTSECRET"
  [ "$status" -eq 0 ]
  [[ "$output" == *"✓ web-oauth2-proxy (already exists)"* ]]
  ! grep -q "create secret generic web-oauth2-proxy" "$CALLS"
}

@test "create_ci_access applies the account in the chosen namespace" {
  stub_cluster
  run create_ci_access my-ns
  [ "$status" -eq 0 ]
  grep -q "kubectl apply -f -" "$CALLS"
  applied=$(cat "$BATS_TEST_TMPDIR"/stdin.kubectl.*)
  [[ "$applied" == *"name: github-deployer"* ]]
  [[ "$applied" == *"kind: RoleBinding"* ]]
  [[ "$applied" == *"type: kubernetes.io/service-account-token"* ]]
  ! grep -q "namespace:" <<< "$(grep 'namespace:' <<< "$applied" | grep -v 'namespace: my-ns$')"
}

@test "ci_kubeconfig uses only the token and the embedded CA" {
  stub_cluster
  stub_output kubectl "config view" $'users:\n- name: me\n  user:\n    exec:\n      command: gke-gcloud-auth-plugin\nclusters:\n- cluster:\n    certificate-authority: /home/me/ca.crt'
  run ci_kubeconfig ns
  [ "$status" -eq 0 ]
  [[ "$output" == *"token: TOKENVALUE"* ]]
  [[ "$output" == *"certificate-authority-data: Q0FEQVRB"* ]]
  [[ "$output" == *"server: https://203.0.113.10:6443"* ]]
  [[ "$output" == *"namespace: ns"* ]]
  [[ "$output" != *"exec:"* ]]
  [[ "$output" != *"certificate-authority:"* ]]
  [[ "$output" != *"/home/me"* ]]
}

@test "ci_kubeconfig gives up when the token never appears" {
  stub_output kubectl "get secret github-deployer-token" ""
  stub_cluster
  CI_TOKEN_TRIES=2 run ci_kubeconfig ns
  [ "$status" -eq 1 ]
  [[ "$output" == *"The github-deployer token wasn't created after 30 seconds"* ]]
}

@test "store_kubeconfig_secret sends the file to gh on stdin" {
  stub gh
  echo "KUBECONFIGBODY" > "$BATS_TEST_TMPDIR/kc"
  run store_kubeconfig_secret "$BATS_TEST_TMPDIR/kc"
  [ "$status" -eq 0 ]
  grep -qx "gh secret set KUBECONFIG" "$CALLS"
}
