#!/usr/bin/env bats

# Execute the actual copyable snippets in a separate consumer project.
setup() {
  REPO_ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
  load "$REPO_ROOT/test/bats/plugins/bats-support/load"
  load "$REPO_ROOT/test/bats/plugins/bats-assert/load"
  cd "$BATS_TEST_TMPDIR" || return 1
  mkdir scripts
  # shellcheck disable=SC2016 # Literal Markdown fences delimit the examples.
  awk '
    /^## / { section = $0; block = 0 }
    /^```bash$/ { block++; active = 1; next }
    /^```makefile$/ { makefile = 1; next }
    /^```$/ { active = makefile = 0; next }
    active && section == "## Load libsh in scripts" && block == 1 { print >"scripts/libsh.sh" }
    active && section == "## Load libsh in scripts" && block == 2 { print >"scripts/config-test.sh" }
    active && section == "## Use extensions" && block == 2 { print >"preview.sh" }
    makefile { print >"Makefile" }
  ' "$REPO_ROOT/docs/USAGE.md"
  export LIBSH_DIR="$REPO_ROOT/lib"
}

@test "documented loader resolves a physical directory even when the path contains spaces" {
  ln -s "$LIBSH_DIR" 'managed lib'
  export LIBSH_DIR="$PWD/managed lib"
  run bash scripts/config-test.sh
  assert_success
  assert_output --partial 'INFO: Configuration loaded'
  assert_line 'Run make help to list targets.'
  run bash -eu -c 'source scripts/libsh.sh; printf "%s\n" "$LIB_DIR"'
  assert_success
  assert_output "$REPO_ROOT/lib"
}

@test "documented loader stops with the expected version on discovery, source or capability failure" {
  mkdir broken
  printf 'return 1\n' >broken/lib.sh
  local path
  for path in '' "$PWD/missing" "$PWD/broken"; do
    run env LIBSH_DIR="$path" bash scripts/config-test.sh
    assert_failure 1
    assert_output --partial 'libsh 0.8.0'
    refute_output --partial 'Configuration loaded'
  done

  printf 'return 0\n' >broken/lib.sh
  run env LIBSH_DIR="$PWD/broken" bash scripts/config-test.sh
  assert_failure 1
  assert_output --partial 'lib::log::print_info'
  assert_output --partial 'libsh 0.8.0'
}

@test "documented Makefile routes each intent and works without libsh" {
  cat >>Makefile <<'MAKE'
all:
	$(call log_success,"Built 100%")
	$(call log_notice,"Check settings")
	$(call log_attention,"Build failed")
MAKE
  run bash -c 'make -s help all 2>errors'
  assert_success
  assert_output --partial 'INFO: Available targets'
  assert_output --partial 'SUCCESS: Built 100%'
  assert_output --partial 'NOTICE: Check settings'
  [[ $(cat errors) == *'ERROR: Build failed' ]]

  local path
  mkdir incomplete
  printf 'return 0\n' >incomplete/lib.sh
  for path in '' "$PWD/missing" "$PWD/incomplete"; do
    run env LIBSH_DIR="$path" bash -c 'make -s help all 2>errors'
    assert_success
    assert_output $'Available targets\nmake help    Show this list\nBuilt 100%\nCheck settings'
    assert_equal "$(cat errors)" 'Build failed'
  done
}

@test "documented release preview loads the addon and leaves a clean checkout untouched" {
  printf 'VERSION := 0.1.0\n' >Makefile
  run bash -eu -c 'source scripts/libsh.sh; version=0.2.0; source preview.sh'
  assert_success
  assert_output --partial 'VERSION := 0.2.0'
  assert_output --partial 'dist/CHECKSUMS_SHA256.txt'
  [[ ! -e dist && $(cat Makefile) == 'VERSION := 0.1.0' ]]
}
