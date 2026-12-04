# Shared setup for the template's own tests. tests/run.sh puts bats and yq on PATH.

# Sources the install script's function library.
load_lib() {
  # shellcheck source=scripts/install-lib.sh
  source "$BATS_TEST_DIRNAME/../scripts/install-lib.sh"
}
