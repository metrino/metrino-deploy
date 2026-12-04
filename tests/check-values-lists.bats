setup() {
  load helpers
}

@test "passes when the lists repeat the chart's entries" {
  run scripts/check-values-lists.sh tests/fixtures/chart-values.yaml tests/fixtures/good-values.yaml
  [ "$status" -eq 0 ]
}

@test "names the missing entry" {
  run scripts/check-values-lists.sh tests/fixtures/chart-values.yaml tests/fixtures/drifted-values.yaml
  [ "$status" -eq 1 ]
  [[ "$output" == *"the metabase-api-key entry in .trino.coordinator.additionalVolumes is missing or differs"* ]]
}

@test "a file that doesn't set the lists passes" {
  run scripts/check-values-lists.sh tests/fixtures/chart-values.yaml /dev/null
  [ "$status" -eq 0 ]
}
