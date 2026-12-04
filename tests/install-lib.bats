setup() {
  load helpers
  load_lib
}

@test "reads and writes a marked value, leaving the rest of the file alone" {
  printf 'a: 1\nhost: ""  # install.sh: metabase-host\nb: 2\n' > "$BATS_TEST_TMPDIR/v.yaml"
  set_marked "$BATS_TEST_TMPDIR/v.yaml" metabase-host '"m.example.org"'
  run read_marked "$BATS_TEST_TMPDIR/v.yaml" metabase-host
  [ "$output" = "m.example.org" ]
  [ "$(sed -n 1p "$BATS_TEST_TMPDIR/v.yaml")" = "a: 1" ]
  [ "$(sed -n 2p "$BATS_TEST_TMPDIR/v.yaml")" = 'host: "m.example.org"  # install.sh: metabase-host' ]
  [ "$(sed -n 3p "$BATS_TEST_TMPDIR/v.yaml")" = "b: 2" ]
}

@test "keeps indentation, and writes values with slashes and ampersands as-is" {
  printf '  metabaseLinkUrl: ""  # install.sh: metabase-link-url\n' > "$BATS_TEST_TMPDIR/v.yaml"
  set_marked "$BATS_TEST_TMPDIR/v.yaml" metabase-link-url '"https://m.example.org/a?b=1&c=2"'
  [ "$(cat "$BATS_TEST_TMPDIR/v.yaml")" = '  metabaseLinkUrl: "https://m.example.org/a?b=1&c=2"  # install.sh: metabase-link-url' ]
}

@test "reads bare values" {
  printf '  enabled: false  # install.sh: web-enabled\n' > "$BATS_TEST_TMPDIR/v.yaml"
  [ "$(read_marked "$BATS_TEST_TMPDIR/v.yaml" web-enabled)" = false ]
  set_marked "$BATS_TEST_TMPDIR/v.yaml" web-enabled true
  [ "$(read_marked "$BATS_TEST_TMPDIR/v.yaml" web-enabled)" = true ]
}

@test "a missing marker names the file and key" {
  echo 'a: 1' > "$BATS_TEST_TMPDIR/v.yaml"
  run set_marked "$BATS_TEST_TMPDIR/v.yaml" web-host '"x"'
  [ "$status" -eq 1 ]
  [[ "$output" == *"$BATS_TEST_TMPDIR/v.yaml has no \"# install.sh: web-host\" line"* ]]
  run read_marked "$BATS_TEST_TMPDIR/v.yaml" web-host
  [ "$status" -eq 1 ]
  [[ "$output" == *'has no "# install.sh: web-host" line'* ]]
}

@test "a key that's only the start of another key doesn't match" {
  printf 'host: "a"  # install.sh: web-host-extra\n' > "$BATS_TEST_TMPDIR/v.yaml"
  run read_marked "$BATS_TEST_TMPDIR/v.yaml" web-host
  [ "$status" -eq 1 ]
}

@test "app names" {
  valid_app_name metrino
  valid_app_name my-app-2
  valid_app_name "$(printf 'a%.0s' {1..40})"
  ! valid_app_name My-App
  ! valid_app_name My_App
  ! valid_app_name -bad
  ! valid_app_name bad-
  ! valid_app_name 2bad
  ! valid_app_name ""
  ! valid_app_name "$(printf 'a%.0s' {1..41})"
}

@test "trino host" {
  [ "$(trino_host trino)" = trino ]
  [ "$(trino_host metrino)" = metrino-trino ]
}

@test "installed only when both names are set" {
  printf 'RELEASE_NAME: ""  # install.sh: release-name\nNAMESPACE: "ns"  # install.sh: namespace\n' > "$BATS_TEST_TMPDIR/w.yaml"
  [ -z "$(installed_names "$BATS_TEST_TMPDIR/w.yaml")" ]
  set_marked "$BATS_TEST_TMPDIR/w.yaml" release-name '"app"'
  [ "$(installed_names "$BATS_TEST_TMPDIR/w.yaml")" = "app ns" ]
}

@test "docs url" {
  [ "$DOCS_URL" = https://metrino.github.io/metrino/deployment.html ]
}
