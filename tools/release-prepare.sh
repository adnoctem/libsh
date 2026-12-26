#!/usr/bin/env bash
#
# Prepare a libsh release: sync the Makefile's VERSION, rebuild dist/, and
# write dist/CHECKSUMS_SHA256.txt. Invoked by @semantic-release/exec's
# prepareCmd (see .releaserc) with the version it resolved from Conventional
# Commits, before the release commit and GitHub release are created.

set -euo pipefail

# Mitigate potential path issues depending on where you're running the script from
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)

ROOT_DIR="$(dirname "$SCRIPT_DIR")"
LIB_DIR="$ROOT_DIR/lib"
MAKEFILE="$ROOT_DIR/Makefile"
DIST_DIR="$ROOT_DIR/dist"

# shellcheck source=lib/lib.sh
. "$LIB_DIR/lib.sh"
lib::load_extensions release

# -------------------------
#   Flag spec
# -------------------------

# shellcheck disable=SC2034 # read by the dynamically loaded option parser
OPTS=(
  ",--version:version:1:required"
  "-h,--help:help:0:optional"
  ",--dry-run:dry_run:0:optional"
  ",--check-version:check_version:0:optional"
  ",--check-prerequisites:check_prerequisites:0:optional"
)

# shellcheck disable=SC2034 # read by the dynamically loaded option parser
declare -A OPTS_HELP=(
  [version]="Semantic version to release, e.g. '0.6.0' (matches \${nextRelease.version})"
  [check_version]="Validate the proposed pre-1.0 version without changing files"
  [dry_run]="Print the steps that would run, without touching the Makefile or dist/"
  [check_prerequisites]="Check that the required packages are installed, then exit"
  [help]="Show this help message and exit"
)

declare -A OPTS_VALUES=()

#######################################
# Check if the prerequisites for the
# script are installed.
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   One line per prerequisite to stdout.
# Returns:
#   0 if all prerequisites were found, 1 otherwise.
#######################################
function release_prepare::prerequisites() {
  local prerequisite
  local prerequisites=(sed grep make tar mktemp mv rm rmdir stat readlink cp chmod cmp tr cat tail head uname)
  if lib::os::is_executable sha256sum; then
    prerequisites+=(sha256sum)
  else
    prerequisites+=(shasum)
  fi

  for prerequisite in "${prerequisites[@]}"; do
    if ! lib::os::is_executable "${prerequisite}"; then
      lib::log::print_error "Could not find package '${prerequisite}' in system PATH. Please install '${prerequisite}' to proceed!"
      return 1
    fi

    lib::log::print_info "Found package '${prerequisite}' in system PATH."
  done

  lib::log::print_success "Found all prerequisites: '${prerequisites[*]}' in system PATH. Ready to proceed!"
  return 0
}

#######################################
# Rebuild dist/ via 'make clean build'.
# Globals:
#   ROOT_DIR (read)
# Arguments:
#   1 - "1" for a dry run, "" otherwise
# Outputs:
#   Build progress to stdout and errors to stderr.
# Returns:
#   0 on success, otherwise the return value of 'make'.
#######################################
function release_prepare::build() {
  local dry_run=${1}

  if [[ $dry_run == "1" ]]; then
    lib::log::print_notice "[dry-run] Would run 'make clean build' in $ROOT_DIR"
    return 0
  fi

  lib::log::print_info "Rebuilding dist/ ..."
  make -C "$ROOT_DIR" clean build || return 1
  lib::log::print_success "Finished rebuilding dist/"
}

# --------------------------------
#   MAIN
# --------------------------------

#######################################
# Parse the flags, then sync the Makefile version, rebuild dist/, and
# write the checksum file.
# Globals:
#   OPTS, OPTS_HELP (read)
#   OPTS_VALUES (written by lib::opt::parse)
# Arguments:
#   1+ - The script's original "$@"
# Outputs:
#   Help and operation progress to stdout; errors to stderr.
# Returns:
#   0 on success, 1 on a usage or version error.
#######################################
function release_prepare::main() {
  local arg version dry_run
  local -a preview=()

  # --check-prerequisites answers on its own, before the parser can reject
  # the run for the required flags a prerequisite check has no use for.
  for arg in "$@"; do
    if [[ $arg == "--check-prerequisites" ]]; then
      release_prepare::prerequisites
      return $?
    fi
  done

  lib::opt::parse "$@" || return 1
  [[ ${OPTS_VALUES[help]:-} != 1 ]] || return 0

  version="${OPTS_VALUES[version]}"
  dry_run="${OPTS_VALUES[dry_run]:-}"

  # libsh has always accepted the entire 0.x series.
  ext::release::validate_version "$version" --allow-zero-minor || return 1

  if [[ ${OPTS_VALUES[check_version]:-} == 1 ]]; then
    return 0
  fi

  if [[ $dry_run == 1 ]]; then
    preview=(--dry-run)
  fi
  ext::release::write_version "$MAKEFILE" "$version" makefile ${preview[@]+"${preview[@]}"} || return 1
  release_prepare::build "$dry_run" || return 1
  ext::release::write_checksums "$DIST_DIR" ${preview[@]+"${preview[@]}"} || return 1

  lib::log::print_success "Release prepare complete for version $version."
}

release_prepare::main "$@"
