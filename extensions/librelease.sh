# shellcheck shell=bash

# Prepare local release inputs and assets. The caller selects the version,
# builds the archives and decides whether to sign or publish them.

#######################################
# Enforce the pre-1.0 release policy without calculating a version.
# Globals:
#   None
# Arguments:
#   1 - Bare version without a leading v, prerelease or build metadata
#   2+ - Optional --allow-zero-minor to include 0.0.x and --dry-run
# Outputs:
#   Errors to stderr. Validation is read-only even without --dry-run.
# Returns:
#   0 accepted, 1 rejected, 2 invalid invocation.
#######################################
function ext::release::validate_version() {
  if [[ $# == 0 ]]; then
    lib::log::print_error 'validate_version requires a version.'
    return 2
  fi
  local version=$1
  shift
  # shellcheck disable=SC2034 # Read by the option parser.
  local -a OPTS=(
    ',--allow-zero-minor:allow_zero:0:optional'
    ',--dry-run:dry_run:0:optional'
  )
  # shellcheck disable=SC2034 # Read by the option parser.
  local -A OPTS_HELP=() OPTS_VALUES=()
  lib::opt::parse ${1+"$@"} || return 2

  if ! lib::core::semver_validate "$version" || [[ $version == *[-+]* ]]; then
    lib::log::print_error "Invalid version '$version'. Expected a bare SemVer core."
    return 1
  fi
  if [[ $version != 0.* ]]; then
    lib::log::print_error "Refusing '$version' because only 0.x releases are enabled."
    return 1
  fi
  if [[ $version == 0.0.* && ${OPTS_VALUES[allow_zero]:-0} != 1 ]]; then
    lib::log::print_error "Refusing '$version'. The first release is 0.1.0."
    return 1
  fi
  return 0
}

#######################################
# Replace exactly one top-level assignment and verify the literal result.
# Policy is separate so callers can also stamp versions beyond 0.x.
# Globals:
#   None
# Arguments:
#   1 - Regular text file
#   2 - Bare SemVer core
#   3 - Assignment format (makefile or yaml)
#   4 - Optional --dry-run to check the assignment without editing
# Outputs:
#   Progress to stdout, errors to stderr.
# Returns:
#   0 verified or previewed, 1 file or verification failure, 2 bad arguments.
# Dependencies:
#   grep and the lib::fs::file_replace_content dependencies.
#######################################
function ext::release::write_version() {
  if [[ $# -lt 3 || $# -gt 4 || ($# == 4 && $4 != --dry-run) ]]; then
    lib::log::print_error 'Expected FILE VERSION makefile|yaml [--dry-run].'
    return 2
  fi
  local file=$1 version=$2 pattern line count
  if [[ -z $file || $file == - ]] || ! lib::core::semver_validate "$version" \
    || [[ $version == *[-+]* ]]; then
    lib::log::print_error 'Expected a file and a bare SemVer core.'
    return 2
  fi

  case $3 in
    makefile)
      pattern='^VERSION[[:blank:]]*:='
      line="VERSION := $version"
      ;;
    yaml)
      pattern='^version:'
      line="version: $version"
      ;;
    *)
      lib::log::print_error 'Expected makefile or yaml.'
      return 2
      ;;
  esac

  if [[ ! -f $file || -L $file ]] \
    || ! count=$(LC_ALL=C grep -Ec -- "$pattern" "$file") || [[ $count != 1 ]]; then
    lib::log::print_error "Expected exactly one top-level $3 version in $file."
    return 1
  fi
  if [[ $# == 4 ]]; then
    lib::log::print_notice "[dry-run] Would set '$line' in $file"
    return
  fi

  lib::fs::file_replace_content "$file" "$pattern.*" "$line" -n || return 1
  if ! grep -Fxq -- "$line" "$file"; then
    lib::log::print_error "Could not verify '$line' in $file."
    return 1
  fi
  lib::log::print_success "Set '$line' in $file"
}

#######################################
# Publish a manifest only after hashing all top-level tarballs succeeds.
# Globals:
#   PATH (read). Directory, glob settings and traps stay in a subshell.
# Arguments:
#   1 - Directory containing the release archives
#   2 - Optional --dry-run to preview before the build creates the directory
# Outputs:
#   CHECKSUMS_SHA256.txt in the directory. Progress to stdout, errors to stderr.
# Returns:
#   0 written or previewed, 1 missing archives or I/O failure, 2 bad arguments.
# Dependencies:
#   sha256sum or shasum, mktemp, mv, rm and rmdir.
#######################################
function ext::release::write_checksums() {
  if [[ -z ${1:-} || $# -gt 2 || ($# == 2 && $2 != --dry-run) ]]; then
    lib::log::print_error 'Expected DIRECTORY [--dry-run].'
    return 2
  fi
  local directory=$1 manifest=CHECKSUMS_SHA256.txt
  [[ $directory != - ]] || directory=./-
  if [[ $# == 2 ]]; then
    lib::log::print_notice "[dry-run] Would write $directory/$manifest for *.tar.gz"
    return
  fi

  (
    # A relative name lets recipients verify beside the downloaded archives.
    export LC_ALL=C
    unset CDPATH GLOBIGNORE GLOBSORT
    set +f
    shopt -u failglob nocaseglob
    shopt -s nullglob dotglob
    cd -- "$directory" || return 1
    local -a archives=(*.tar.gz) checksum=(sha256sum)
    local archive temporary
    if [[ ${#archives[@]} == 0 ]]; then
      lib::log::print_error "No *.tar.gz archives found in $directory."
      return 1
    fi
    for archive in "${archives[@]}"; do
      if [[ ! -f $archive || -L $archive ]]; then
        lib::log::print_error "Expected a regular archive at $archive."
        return 1
      fi
    done

    if ! lib::os::is_executable sha256sum; then
      checksum=(shasum -a 256)
    fi
    [[ ! -d $manifest ]] || return 1
    # Stage beside the target for atomic rename. Creating the file via
    # redirection inside a private directory honors the caller's umask.
    temporary=$(umask 077 && mktemp -d "./.$manifest.XXXXXXXX") || return 1
    trap 'rm -f -- "$temporary/$manifest"; rmdir -- "$temporary"' EXIT
    "${checksum[@]}" -- "${archives[@]}" >"$temporary/$manifest" || return 1
    mv -f -- "$temporary/$manifest" "$manifest" || return 1
  ) || {
    lib::log::print_error "Could not write $directory/$manifest."
    return 1
  }
  lib::log::print_success "Checksums written to $directory/$manifest"
}
