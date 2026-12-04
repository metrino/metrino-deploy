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
