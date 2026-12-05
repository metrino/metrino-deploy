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
