# The shape of the Deploy workflow: it runs only when someone starts it, holds no credentials, and stops at the
# login step until the person replaces it. Needs yq (tests/run.sh provides it).

deploy=.github/workflows/deploy.yaml
docs_link=https://metrino.github.io/metrino/deployment.html#let-github-log-in-to-your-cluster

# step_index NAME-OR-RUN: the index of the first deploy step whose name or run is exactly the argument.
step_index() {
  yq ".jobs.deploy.steps | to_entries | map(select(.value.name == \"$1\" or .value.run == \"$1\")) | .[0].key" "$deploy"
}

@test "Deploy runs only when someone starts it" {
  [ "$(yq '.on | keys | join(",")' "$deploy")" = workflow_dispatch ]
}

@test "Deploy asks for no OIDC token in the template" {
  [ "$(yq '[.. | select(tag == "!!map" and has("id-token"))] | length' "$deploy")" = 0 ]
}

@test "the login step fails with a link to the docs until it's replaced" {
  run yq '.jobs.deploy.steps[] | select(.name == "Log in to your cluster") | .run' "$deploy"
  [[ "$output" == *"exit 1"* ]]
  [[ "$output" == *"$docs_link"* ]]
}

@test "the steps go: log in, check the cluster, just deploy (last)" {
  login=$(step_index "Log in to your cluster")
  reachable=$(step_index "scripts/require-reachable.sh")
  [ "$login" != null ] && [ "$reachable" != null ]
  [ "$login" -lt "$reachable" ]
  [ "$(yq '.jobs.deploy.steps[-1].run' "$deploy")" = "just deploy" ]
}

@test "Deploy uses no secrets and keeps no names of its own" {
  ! grep -v '^ *#' "$deploy" | grep -q 'secrets\.'
  ! grep -qE 'RELEASE_NAME|NAMESPACE|METRINO_VERSION' "$deploy"
}

@test "nothing refers to the removed install script or CI account" {
  cd "$BATS_TEST_DIRNAME/.."
  run bash -c "git ls-files -co --exclude-standard | grep -v -e '^tests/workflows.bats$' -e '^\.cache/' \
    | xargs grep -lE 'install\.sh|install-lib|ci-access|new-ci-kubeconfig|github-deployer|read_marked' || true"
  # xargs exits 123 when any grep finds nothing, so check the list of files (and any error) instead.
  [ -z "$output" ] || { echo "Still mentioned in: $output"; false; }
}

@test "the template-tests job installs just before running the tests, which call it" {
  check=.github/workflows/check.yaml
  setup=$(yq '.jobs.template-tests.steps | to_entries | map(select(.value.uses // "" | test("^extractions/setup-just@"))) | .[0].key' "$check")
  tests=$(yq '.jobs.template-tests.steps | to_entries | map(select(.value.run == "tests/run.sh")) | .[0].key' "$check")
  [ "$setup" != null ] && [ "$tests" != null ] && [ "$setup" -lt "$tests" ]
}
