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
