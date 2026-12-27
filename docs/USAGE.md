# `libsh` Usage

Use libsh in Bash scripts and GNU Make recipes on Linux or macOS. Read the
[security policy][security] before installing or sharing diagnostics.

- [Install a pinned release][install]
- [Load libsh in scripts][loader]
- [Log from Make][make]
- [Try core operations][core]
- [Use extensions][addons]
- [Troubleshoot and recover][recovery]

## Install a pinned release

Use Bash 4.0 or newer, including on macOS. Put that Bash first on `PATH`.
Installation needs curl, tar, gzip, standard file utilities and either
`sha256sum` or `shasum`. Run these commands in Bash as a regular user from
a trusted [libsh checkout][readme]. This example pins the core APIs to 0.8.0.

```bash
bash bin/install --version 0.8.0 --no-modify-profile
export PATH="$HOME/.local/bin:$PATH"
LIBSH_DIR=$(libman path)
export LIBSH_DIR
bash -c 'source "$LIBSH_DIR/lib.sh" && lib::log::print_success "Core loaded"'
```

Expect a UTC timestamp and `SUCCESS: Core loaded`. The manager and library
persist under `$HOME/.local`. Use the printed paths for a custom or root
installation. Add the exports to your shell configuration to reuse them.
The [installer guide][manager] covers custom paths and automatic rc setup.

For a local test from this checkout, skip installation and run
`export LIBSH_DIR="$PWD/lib"`. For CI and containers, install once during
setup and export the path explicitly. Do not call `libman` at script runtime.

## Load libsh in scripts

Copy this block to `scripts/libsh.sh` in the consuming project. Set the
expected version to match the installation pin in CI and document it in
`docs/CONTRIBUTING.md`. The loader checks capabilities so it also works
against a checkout. Only source it in scripts where exiting on failure is safe.

```bash
# shellcheck shell=bash
# Resolve one physical release so a concurrent update cannot mix modules.
LIBSH_EXPECTED_VERSION=0.8.0
if [[ -z ${LIBSH_DIR:-} || ! -r $LIBSH_DIR/lib.sh ]]; then
  printf 'Set LIBSH_DIR to the directory containing lib.sh from libsh %s.\n' "$LIBSH_EXPECTED_VERSION" >&2
  exit 1
fi
# shellcheck source=/dev/null
if ! LIB_DIR=$(CDPATH='' cd -P -- "$LIBSH_DIR" && pwd) || ! source "$LIB_DIR/lib.sh"; then
  printf 'Could not load libsh %s from %s.\n' "$LIBSH_EXPECTED_VERSION" "$LIBSH_DIR" >&2
  exit 1
fi

#######################################
# Stop before work begins if a required function is absent.
# Globals:
#   LIB_DIR, LIBSH_EXPECTED_VERSION (read)
# Arguments:
#   1+ - Function names used by this script
# Outputs:
#   Missing function and expected release to stderr.
# Returns:
#   0 on success. Exits 1 for a missing function.
#######################################
function libsh::require() {
  local required
  for required in "$@"; do
    if ! declare -F -- "$required" >/dev/null; then
      printf 'Missing %s in %s. Install libsh %s.\n' "$required" "$LIB_DIR" "$LIBSH_EXPECTED_VERSION" >&2
      exit 1
    fi
  done
}
```

Start each script beside the loader with the following lines. List the
functions the script uses before invoking them. This example prints one
status line followed by an instruction in the terminal’s own text color.

```bash
#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=scripts/libsh.sh
source "$(dirname -- "${BASH_SOURCE[0]}")/libsh.sh"
libsh::require lib::log::print_info lib::log::plain
lib::log::print_info 'Configuration loaded'
lib::log::plain 'Run make help to list targets.'
```

When adding options, use the [option parser][options] and end the script with
`<domain>_<verb>::main "$@"`. Set `LIBSH_DEBUG=1` for debug output and set
`NO_COLOR=1` to disable colored labels. See the [logging reference][logging]
for output streams and file logging.

## Log from Make

Copy this block into a GNU Makefile at the project root alongside `scripts/`.
Use a real tab before each recipe line. Pass one shell-quoted argument as in
`help`. For dynamic text use a quoted shell variable such as `"$$MESSAGE"`.
A subshell contains loader exits so `make help` still works before installation.

<!-- Make requires a literal tab at the beginning of each recipe. -->
<!-- markdownlint-disable MD010 -->

```makefile
SHELL := /usr/bin/env bash

define log
@( . ./scripts/libsh.sh 2>/dev/null && libsh::require lib::log::$(1) 2>/dev/null && \
  lib::log::$(1) $(2) ) || printf '%s\n' $(2) $(3)
endef

log_info = $(call log,print_info,$(1))
log_success = $(call log,print_success,$(1))
log_notice = $(call log,print_notice,$(1))
log_attention = $(call log,print_error,$(1),>&2)

.PHONY: help
help:
	$(call log_info,"Available targets")
	@printf '%s\n' 'make help    Show this list'
```

<!-- markdownlint-enable MD010 -->

With libsh, the first line has a timestamp and an `INFO` label. With a missing
or incompatible library, both lines are plain. `log_attention` writes failures
to stderr in both modes. Keep the failing command’s exit status separate from
logging.

## Try core operations

Keep calculations in bytes and format only for display. In a script that has
sourced the loader, these calls print `2097.152` and `2.00 MiB`.

```bash
libsh::require lib::data::bytes_from lib::data::bytes_to lib::data::bytes_format
bytes=$(lib::data::bytes_from 2 MiB)
lib::data::bytes_to "$bytes" KB 3
lib::data::bytes_format "$bytes"
```

Try an edit against a disposable configuration file. Editing uses POSIX extended regular expressions with sed-style
replacement text. No match is an error. Default edits replace the file; `--in-place` retains the existing file object
and can work in a nonwritable parent directory, but an interrupted write can leave partial contents.

```bash
libsh::require lib::fs::file_replace_content

config=$(mktemp /tmp/libsh-example.XXXXXXXX)
printf 'workers=2\n' >"$config"
lib::fs::file_replace_content "$config" '^workers=[0-9]+$' 'workers=4'
cat "$config" # workers=4

lib::fs::file_replace_content "$config" '^workers=[0-9]+$' 'workers=8' --in-place
cat "$config" # workers=8
rm -- "$config"
```

Operational scripts run from a checkout and have their own command dependencies. Inspect help and check prerequisites
before invoking them. This archive example requires `pv` for a real build. Use `--dry-run` to preview supported state-changing operations.

```shell
./scripts/archive-create.sh --help
./scripts/archive-create.sh --check-prerequisites
./scripts/archive-create.sh --sources ./docs --output-dir /tmp/libsh-archives --dry-run
```

## Use extensions

Install addons at setup time. For example, `libman extension-add git` adds the
Git extension at the installed core version. Confirm the selection with
`libman extensions`. After sourcing `scripts/libsh.sh`, load only what you use.

```bash
libsh::require lib::load_extensions
lib::load_extensions git
libsh::require ext::git::remote_exists
ext::git::remote_exists '^origin$'
```

In a checkout with that remote, this prints `origin`. The [API reference][api]
lists addon dependencies and return values.

### Prepare release files

Use a checkout or pin a release that includes the [release extension][release]
and install it with `libman extension-add release`. The 0.8.0 example pin above
covers core only. Set `version` from semantic-release. Preview from the project
root after loading the script preamble.

```bash
libsh::require lib::load_extensions
lib::load_extensions release
libsh::require ext::release::validate_version ext::release::write_version ext::release::write_checksums
ext::release::validate_version "$version"
ext::release::write_version Makefile "$version" makefile --dry-run
ext::release::write_checksums dist --dry-run
```

For a collection, use `galaxy.yml "$version" yaml` as the writer arguments.
Preview checks the version field and reports the manifest path even before
`dist/` exists. To prepare files, remove `--dry-run` and build the tarballs
between the two writes. The helpers replace the version line and the manifest.
Verify inside `dist/` with `sha256sum -c CHECKSUMS_SHA256.txt` or
`shasum -a 256 -c CHECKSUMS_SHA256.txt`. Signing and publishing stay with the
caller.

## Troubleshoot and recover

- **Missing libsh or function** - Check `libman status` and `libman path` in
  the setup shell. Correct `LIBSH_DIR`, reinstall the project pin with
  `libman install VERSION` and add any required extensions.
- **Unexpected version after an update** - Check `$LIBSH_LOADED_VERSION`
  in the consuming Bash process. A checkout reports `development`.
  Start a fresh process to load a changed installation. To roll back, install
  the previous pinned version with a compatible addon selection.
- **Interrupted installation** - A failed download leaves the active release
  intact. Check for a running manager before clearing a stale lock. See the
  [management guide][management] for lock paths, backups and uninstall effects.

<!-- File references -->

[install]: #install-a-pinned-release
[loader]: #load-libsh-in-scripts
[make]: #log-from-make
[core]: #try-core-operations
[addons]: #use-extensions
[recovery]: #troubleshoot-and-recover
[readme]: ../README.md
[security]: SECURITY.md
[manager]: ../bin/README.md
[management]: ../bin/README.md#manage-an-installation
[api]: API.md
[logging]: API.md#logging
[options]: API.md#options
[release]: API.md#release-extension
