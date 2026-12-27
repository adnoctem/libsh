#!/usr/bin/env bats

setup() {
  REPO_ROOT=${REPO_ROOT:-$(cd "$BATS_TEST_DIRNAME/../.." && pwd)}
  load "$REPO_ROOT/test/bats/plugins/bats-support/load"
  load "$REPO_ROOT/test/bats/plugins/bats-assert/load"
  source "$REPO_ROOT/lib/lib.sh"
  lib::load_extensions release
  cd "$BATS_TEST_TMPDIR" || return 1
}

@test "release policy accepts bare 0.x from 0.1.0 and requires opt-in for 0.0.x" {
  local version
  for version in 0.1.0 0.11.1234567890123456789012345; do
    run ext::release::validate_version "$version"
    assert_success
    assert_output ''
  done
  for version in 0.0.0 0.0.7; do
    run ext::release::validate_version "$version" --dry-run
    assert_failure 1
    ext::release::validate_version "$version" --allow-zero-minor
  done
  for version in '' 0.1 v0.2.0 1.0.0 0.01.0 0.1.02 0.1.0-rc 0.1.0+build; do
    run ext::release::validate_version "$version" --allow-zero-minor --dry-run
    assert_failure 1
  done
}

@test "release helpers reject invalid invocations without writing" {
  run ext::release::validate_version
  assert_failure 2
  run ext::release::validate_version 0.2.0 --unknown
  assert_failure 2
  run ext::release::write_version Makefile 0.2.0 other
  assert_failure 2
  run ext::release::write_version Makefile 0.2.0 makefile --unknown
  assert_failure 2
  run ext::release::write_checksums ''
  assert_failure 2
  run ext::release::write_checksums . --unknown
  assert_failure 2
  [[ ! -e Makefile && ! -e CHECKSUMS_SHA256.txt ]]
}

@test "write_version replaces only the top-level assignment and supports previews" {
  printf 'VERSION := 0.1.0\nOTHER := 0.1.0\n' >Makefile
  printf 'version: 0.1.0\n  version: nested\n' >'collection data'
  ext::release::write_version Makefile 0.2.0 makefile --dry-run
  assert_equal "$(head -1 Makefile)" 'VERSION := 0.1.0'
  ext::release::write_version Makefile 0.2.0 makefile
  assert_equal "$(cat Makefile)" $'VERSION := 0.2.0\nOTHER := 0.1.0'
  ext::release::write_version 'collection data' 1.2.3 yaml
  assert_equal "$(cat 'collection data')" $'version: 1.2.3\n  version: nested'
}

@test "write_version refuses duplicate or missing fields and unsafe input" {
  printf 'version: 0.1.0\nversion: 0.2.0\n' >galaxy.yml
  cp galaxy.yml original
  run ext::release::write_version galaxy.yml 0.3.0 yaml
  assert_failure 1
  run ext::release::write_version galaxy.yml 0.3.0 makefile --dry-run
  assert_failure 1
  run ext::release::write_version galaxy.yml '0.3.0/&' yaml
  assert_failure 2
  cmp original galaxy.yml
}

@test "write_version detects a silent failure to edit the file" {
  printf 'version: 0x2x0\n' >galaxy.yml
  # shellcheck disable=SC2329 # Simulate a successful editor that did nothing.
  lib::fs::file_replace_content() { return 0; }
  run ext::release::write_version galaxy.yml 0.2.0 yaml
  assert_failure 1
  assert_output --partial 'verify'
}

@test "write_checksums lists sorted relative tarballs and preserves shell state" {
  mkdir -p 'out dir/tmp'
  printf first >'out dir/-one.tar.gz'
  printf second >'out dir/two files.tar.gz'
  touch 'out dir/tmp/skip.tar.gz' 'out dir/skip.zip'
  run bash -c '
    set -eu
    source "$1/lib/lib.sh"
    lib::load_extensions release
    set -f
    shopt -s failglob
    trap ":" EXIT
    before=$(pwd; shopt -p; trap -p)
    ext::release::write_checksums "out dir"
    [[ $before == "$(pwd; shopt -p; trap -p)" ]]
  ' _ "$REPO_ROOT"
  assert_success

  cd 'out dir'
  assert_equal "$(cut -c67- CHECKSUMS_SHA256.txt)" $'-one.tar.gz\ntwo files.tar.gz'
  if command -v sha256sum >/dev/null; then
    sha256sum -c CHECKSUMS_SHA256.txt
  else
    shasum -a 256 -c CHECKSUMS_SHA256.txt
  fi
}

@test "write_checksums applies the caller's umask on creation and replacement" {
  touch test.tar.gz
  local mask expected
  local -a mode=(stat -c %a)
  if [[ $(uname -s) == Darwin ]]; then
    mode=(stat -f %Lp)
  fi

  for mask in 0022 0002 0027 0077 0222; do
    umask "$mask"
    ext::release::write_checksums .
    printf -v expected '%o' "$((0666 & ~mask))"
    assert_equal "$("${mode[@]}" CHECKSUMS_SHA256.txt)" "$expected"
    assert_equal "$(umask)" "$mask"
  done
}

@test "write_checksums previews before a build and refuses empty or missing output" {
  ext::release::write_checksums missing --dry-run
  [[ ! -e missing ]]
  run ext::release::write_checksums missing
  assert_failure 1
  run ext::release::write_checksums .
  assert_failure 1
  [[ ! -e CHECKSUMS_SHA256.txt ]]
}

@test "write_checksums preserves a previous manifest on dry run or backend failure" {
  touch test.tar.gz
  printf old >CHECKSUMS_SHA256.txt
  ext::release::write_checksums . --dry-run
  assert_equal "$(cat CHECKSUMS_SHA256.txt)" old
  # shellcheck disable=SC2329 # A partial checksum stream must never be published.
  sha256sum() {
    printf partial
    return 7
  }
  run ext::release::write_checksums .
  assert_failure 1
  assert_equal "$(cat CHECKSUMS_SHA256.txt)" old
  assert_equal "$(find . -name '.CHECKSUMS*')" ''
}

@test "write_checksums falls back to shasum and treats a dash as a directory name" {
  mkdir ./-
  printf example >./-/example.tar.gz
  # shellcheck disable=SC2329 # Simulate macOS without GNU coreutils.
  lib::os::is_executable() { [[ $1 != sha256sum ]]; }
  # shellcheck disable=SC2329 # Verify shasum's argument order.
  shasum() {
    [[ $* == '-a 256 -- example.tar.gz' ]] || return 1
    printf 'fixture digest\n'
  }
  ext::release::write_checksums -
  assert_equal "$(cat ./-/CHECKSUMS_SHA256.txt)" 'fixture digest'
}
