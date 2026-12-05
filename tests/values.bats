# The template's own values.yaml.

@test "the empty-sections check names a section left empty" {
  run scripts/check-empty-sections.sh tests/fixtures/empty-section-values.yaml
  [ "$status" -eq 1 ]
  [[ "$output" == *"empty-section-values.yaml: trino is empty"* ]]
  [[ "$output" != *ingress* ]]
}

@test "the empty-sections check passes values.yaml and the examples" {
  run scripts/check-empty-sections.sh values.yaml examples/connector-values.yaml
  [ "$status" -eq 0 ]
}

@test "the checks refuse a yq that isn't mikefarah's" {
  load helpers
  use_stubs
  stub_output yq "--version" "yq 3.4.3"
  run scripts/check-values-lists.sh tests/fixtures/chart-values.yaml tests/fixtures/drifted-values.yaml
  [ "$status" -eq 2 ]
  [[ "$output" == *"mikefarah"* ]]
  run scripts/check-empty-sections.sh tests/fixtures/empty-section-values.yaml
  [ "$status" -eq 2 ]
  [[ "$output" == *"mikefarah"* ]]
}

@test "the checks fail when yq fails, instead of passing" {
  load helpers
  use_stubs
  stub_output yq "--version" "yq (https://github.com/mikefarah/yq/) version v4.44.3"
  stub_fail yq ""
  run scripts/check-values-lists.sh tests/fixtures/chart-values.yaml tests/fixtures/drifted-values.yaml
  [ "$status" -eq 2 ]
  [[ "$output" == *"yq failed"* ]]
  run scripts/check-empty-sections.sh tests/fixtures/empty-section-values.yaml
  [ "$status" -eq 2 ]
  [[ "$output" == *"yq failed"* ]]
}

@test "scripts check out with LF line endings, so they run in WSL from a Windows checkout" {
  [ "$(git -C "$BATS_TEST_DIRNAME/.." check-attr eol -- install.sh | sed 's/.*: //')" = lf ]
  [ "$(git -C "$BATS_TEST_DIRNAME/.." check-attr eol -- scripts/install-lib.sh | sed 's/.*: //')" = lf ]
}
