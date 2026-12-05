setup() {
  load helpers
  use_stubs
}

@test "names the address and the self-hosted runner option when the cluster can't be reached" {
  stub_fail kubectl "version"
  stub_output kubectl "jsonpath={.clusters[0].cluster.server}" "https://10.0.0.5:6443"
  run "$BATS_TEST_DIRNAME/../scripts/require-reachable.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Can't reach the cluster at https://10.0.0.5:6443 from this runner. If its API is private, use a self-hosted runner (see the comment in deploy.yaml)."* ]]
  grep -q "kubectl version --request-timeout=20s" "$CALLS"
}

@test "passes when the cluster answers" {
  stub_output kubectl "version" "Server Version: v1.33.4"
  run "$BATS_TEST_DIRNAME/../scripts/require-reachable.sh"
  [ "$status" -eq 0 ]
}

@test "a rejected login points at the login step, not a self-hosted runner" {
  stub_exec kubectl "version" 'echo "error: You must be logged in to the server (Unauthorized)" >&2; exit 1'
  stub_output kubectl "jsonpath={.clusters[0].cluster.server}" "https://203.0.113.10:6443"
  run "$BATS_TEST_DIRNAME/../scripts/require-reachable.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *'rejected the login. Check the "Log in to your cluster" step'* ]]
  [[ "$output" != *"AGENTS.md"* ]]
  [[ "$output" != *"KUBECONFIG"* ]]
  [[ "$output" != *"self-hosted runner"* ]]
  [[ "$output" == *"Unauthorized"* ]]
}

@test "a certificate mismatch says so" {
  stub_exec kubectl "version" 'echo "Unable to connect to the server: tls: failed to verify certificate: x509: certificate signed by unknown authority" >&2; exit 1'
  stub_output kubectl "jsonpath={.clusters[0].cluster.server}" "https://203.0.113.10:6443"
  run "$BATS_TEST_DIRNAME/../scripts/require-reachable.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"certificate"*'"Log in to your cluster" step'* ]]
  [[ "$output" != *"KUBECONFIG"* ]]
  [[ "$output" != *"self-hosted runner"* ]]
}

@test "an unreadable kubeconfig says to check the login step" {
  stub_exec kubectl "version" 'echo "error: error loading config file \"/tmp/kubeconfig\": yaml: line 3: mapping values are not allowed in this context" >&2; exit 1'
  run "$BATS_TEST_DIRNAME/../scripts/require-reachable.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"kubectl couldn't read the login"*'"Log in to your cluster" step'* ]]
  [[ "$output" != *"KUBECONFIG"* ]]
  [[ "$output" != *"self-hosted runner"* ]]
}

@test "a timeout points at the self-hosted runner option" {
  stub_exec kubectl "version" 'echo "Unable to connect to the server: dial tcp 10.0.0.5:6443: i/o timeout" >&2; exit 1'
  stub_output kubectl "jsonpath={.clusters[0].cluster.server}" "https://10.0.0.5:6443"
  run "$BATS_TEST_DIRNAME/../scripts/require-reachable.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Can't reach the cluster at https://10.0.0.5:6443"*"self-hosted runner"* ]]
  [[ "$output" == *"i/o timeout"* ]]
}

@test "no kubeconfig at all points at the login step, not a self-hosted runner" {
  stub_exec kubectl "version" 'echo "The connection to the server localhost:8080 was refused - did you specify the right host or port?" >&2; exit 1'
  run "$BATS_TEST_DIRNAME/../scripts/require-reachable.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"\"Log in to your cluster\" step didn't set up a kubeconfig"* ]] || { echo "$output"; false; }
  [[ "$output" == *"aws eks update-kubeconfig"* ]]
  [[ "$output" != *"self-hosted runner"* ]]
}
