# Upgrading `libsh`

On Linux and macOS, libsh v0.9.0 requires Bash 4.0 or later as the first Bash on `PATH`.

## Before you upgrade

1. Commit the consuming project's scripts and installation configuration. Keep a copy of the old pin, extension selection and any shell startup files the installer might change.
2. Read the sections you cross from oldest to newest. Change the version in the installation step and `LIBSH_EXPECTED_VERSION` in [`scripts/libsh.sh`](USAGE.md#load-libsh-in-scripts) together. The loader checks for functions. Changing that variable alone does not install or enforce a version.
3. [Install the pinned release](USAGE.md#install-a-pinned-release) with the extensions your scripts use. Export `LIBSH_DIR` and start a fresh Bash process so functions from the old version cannot mask missing ones.
4. Run your scripts' own checks before deploying. Check help, exit statuses, stdout and stderr separately. If a function is missing or a command acts on the wrong files, stop and restore the old pin, installation and scripts together.

These upgrades have not been tested on a real installation.

## From v0.7 to v0.8

If your scripts probe endpoints, check which tools are on `PATH` where the scripts run.

- `lib::net::tcp_wait` uses `timeout` with Bash's `/dev/tcp` when `timeout` is present. Only its absence selects OpenBSD-compatible `nc` with `uname`. Keep `sleep` available. Test a known reachable endpoint and stop if it times out. A failed connection does not trigger a retry with a different client.
- `lib::net::http_probe` prefers `respondr` and uses `curl` only if `respondr` is absent. Check a URL your script accepts and one it rejects. Expect the HTTP status on stdout without a newline and return code 0 for 2xx or 1 for other HTTP statuses. Investigate 2 (invalid input) or 3 (backend or transport failure) before deploying.

## From v0.6 to v0.7

If you use the [file editors](API.md#filesystem), check that the process can write to `/tmp` and that the filesystem can hold the working copies. Scratch files moved from the target directory to `/tmp`, even when `TMPDIR` points elsewhere.

Default replacement still needs a writable parent directory for the final rename. Stop if staging fails. Switching to `--in-place` still requires `/tmp` and can leave a partially written file if the write fails.

## From v0.5 to v0.6

### Load core and select extensions

Update source paths, calls and any lists of required functions together. There are no aliases for the old names.
Source `"$LIBSH_DIR/lib.sh"` once. It loads core only, and another load from the same directory reuses the functions.

| Before                                 | After                                                                   |
| -------------------------------------- | ----------------------------------------------------------------------- |
| `lib::lib::load`                       | `lib::load` with no arguments                                           |
| `lib/array.sh`                         | `lib/data.sh`                                                           |
| `lib/networking.sh`                    | `lib/net.sh`                                                            |
| `lib/opts.sh`                          | `lib/opt.sh`                                                            |
| `lib/package.sh`, `lib/permissions.sh` | `lib/os.sh`                                                             |
| `lib/paths.sh`                         | `lib/fs.sh` for directory creation and `lib/os.sh` for home directories |
| `lib/utils.sh`                         | `lib/os.sh` for shell setup and `extensions/libpy.sh` for Python        |
| `lib/apt.sh`                           | `extensions/libapt.sh`                                                  |
| `lib/git.sh`                           | `extensions/libgit.sh`                                                  |
| `lib/history.sh`                       | `extensions/libshell.sh`                                                |
| `lib/secret.sh`                        | `extensions/libsecret.sh`                                               |
| `lib/ui.sh`                            | `extensions/libui.sh`                                                   |

Use the new installer to select extensions from the same release as core. For example, `scripts/mysql-backup.sh` needs `--extensions secret,shell` at installation and calls `lib::load_extensions secret shell` after sourcing core. Stop on a loader error. Loading an extension never downloads it.

If you unpack archives yourself, the `lib` bundle contains only core. Use the full archive or add the matching extension archives beside `lib/`.

### Update vendored copies

| Before                 | After                                                   |
| ---------------------- | ------------------------------------------------------- |
| `scripts/lib/lib.sh`   | `scripts/libsh/lib/lib.sh`                              |
| Helpers alongside core | Selected addons in `scripts/libsh/extensions/`          |
| `libtree clean`        | No equivalent. Remove the cleanup call from automation. |

`libtree update` requires `.libsh-vendor`, which older trees lack. From a clean working tree, use `libtree pull` with `--ref` set to the target tag and `--extensions` set to your selection. Choose an unused relative destination (the default is `scripts/libsh`). Point `LIBSH_DIR` at its `lib/` directory. Keep the old subtree until the new copy passes your checks.

### Handle help before doing any work

| Before             | After             |
| ------------------ | ----------------- |
| `lib::opts::parse` | `lib::opt::parse` |
| `lib::opts::usage` | `lib::opt::usage` |

A flag with the key `help` used to exit the shell. It now prints usage, sets `OPTS_VALUES[help]` and returns 0 before validating required arguments. In your main function, return immediately after parsing help.

```bash
lib::opt::parse "$@" || return 1
[[ ${OPTS_VALUES[help]:-} != 1 ]] || return 0
```

Run `--help` without the required options. It must succeed without starting work. A missing required option without help returns 1 and sends usage to stderr.

### Separate terminal output from file writes

**Replace old `lib::log::write` calls before running the script.** The first argument is now a filename. Passing `31m` as a color can create or append to a file named `31m`.

| Before                                       | After                                                                          |
| -------------------------------------------- | ------------------------------------------------------------------------------ |
| `lib::log::write COLOR MESSAGE`              | `lib::log::print COLOR MESSAGE` for raw ANSI output                            |
| `lib::log::timed COLOR MESSAGE`              | `lib::log::print_info MESSAGE` for progress, or another label that fits        |
| `lib::log::red`, `lib::log::timed_red`       | `lib::log::print_error` for failures                                           |
| `lib::log::yellow`, `lib::log::timed_yellow` | `lib::log::print_warn` for warnings or `lib::log::print_notice` for advisories |
| `lib::log::green`, `lib::log::timed_green`   | `lib::log::print_success` for completed work                                   |
| `lib::log::cyan`, `lib::log::timed_cyan`     | `lib::log::print_info` for progress                                            |

Choose the label by meaning. Update parsers for a UTC timestamp and label even where the old output had only color or used local time. Warnings and errors go to stderr. Notices, progress and success go to stdout. Use `lib::log::plain` for a message without a timestamp or color. Stop if diagnostics enter a data stream or a terminal message creates a file.

### Rename core calls

| Before                            | After                       |
| --------------------------------- | --------------------------- |
| `lib::array::contains`            | `lib::data::array_contains` |
| `lib::array::is_empty`            | `lib::data::array_is_empty` |
| `lib::package::is_executable`     | `lib::os::is_executable`    |
| `lib::paths::ensure_directory`    | `lib::fs::ensure_directory` |
| `lib::paths::ensure_existence`    | `lib::fs::ensure_existence` |
| `lib::paths::cache_home`          | `lib::os::cache_home`       |
| `lib::paths::config_home`         | `lib::os::config_home`      |
| `lib::paths::data_home`           | `lib::os::data_home`        |
| `lib::paths::state_home`          | `lib::os::state_home`       |
| `lib::permissions::check_if_root` | `lib::os::root_check`       |
| `lib::permissions::run_as_root`   | `lib::os::root_exec`        |
| `lib::utils::rc`                  | `lib::os::rc`               |

- `lib::data::array_contains` compares whole elements literally. Replace any reliance on regular expressions or matches within an element. It returns 2 if you omit the search value.
- Pass exactly one command name to `lib::os::is_executable` and one nonempty path to either directory helper. Wrong argument counts return 2. Use `command -v` yourself if you read the old helper's `command_package` variable.
- Pass the command to `lib::os::root_exec` after any wrapper options. Use `--` before a command that starts with a dash. Missing commands and unknown options return 2.
- `lib::os::rc` takes no arguments, sources only `~/.bashrc` if present and returns its status. Move any Bash setup you relied on in `~/.zshrc` into Bash configuration.

### Rename network calls

| Before                                 | After                           |
| -------------------------------------- | ------------------------------- |
| `lib::networking::broadcast_address`   | `lib::net::broadcast_address`   |
| `lib::networking::default_adapter`     | `lib::net::default_adapter`     |
| `lib::networking::default_gateway`     | `lib::net::default_gateway`     |
| `lib::networking::dns_servers`         | `lib::net::dns_servers`         |
| `lib::networking::endpoint_from_uri`   | `lib::net::endpoint_from_uri`   |
| `lib::networking::ip_address`          | `lib::net::ip_address`          |
| `lib::networking::is_ipv4`             | `lib::net::ipv4_validate`       |
| `lib::networking::is_ipv6`             | `lib::net::ipv6_validate`       |
| `lib::networking::mac_address`         | `lib::net::mac_address`         |
| `lib::networking::multicast_address`   | `lib::net::multicast_address`   |
| `lib::networking::network_prefix`      | `lib::net::network_prefix`      |
| `lib::networking::network_prefix_cidr` | `lib::net::network_prefix_cidr` |
| `lib::networking::subnet_mask`         | `lib::net::subnet_mask`         |
| `lib::networking::tcp_dsn_probe`       | `lib::net::tcp_dsn_probe`       |
| `lib::networking::tcp_probe`           | `lib::net::tcp_probe`           |
| `lib::networking::tcp_wait`            | `lib::net::tcp_wait`            |

Pass exactly one address to either validator. Expect 0 for a valid address, 1 for an invalid address and 2 for the wrong argument count. Both probe wrappers can still exit the shell. To handle failure yourself, use `lib::net::endpoint_from_uri` followed by `lib::net::tcp_wait`.

### Call the installed extensions

| Before                          | After                           |
| ------------------------------- | ------------------------------- |
| `lib::apt::is_installed`        | `ext::apt::is_installed`        |
| `lib::apt::lists_age_days`      | `ext::apt::lists_age_days`      |
| `lib::apt::pending_packages`    | `ext::apt::pending_packages`    |
| `lib::apt::reboot_required`     | `ext::apt::reboot_required`     |
| `lib::apt::security_packages`   | `ext::apt::security_packages`   |
| `lib::apt::simulate`            | `ext::apt::simulate`            |
| `lib::apt::summary_line`        | `ext::apt::summary_line`        |
| `lib::git::branch_exists`       | `ext::git::branch_exists`       |
| `lib::git::remote_exists`       | `ext::git::remote_exists`       |
| `lib::git::toplevel`            | `ext::git::toplevel`            |
| `lib::history::file`            | `ext::shell::history_file`      |
| `lib::history::scrub`           | `ext::shell::history_scrub`     |
| `lib::secret::from_file`        | `ext::secret::from_file`        |
| `lib::secret::read_file`        | `ext::secret::read_file`        |
| `lib::secret::resolve`          | `ext::secret::resolve`          |
| `lib::ui::confirm`              | `ext::ui::confirm`              |
| `lib::ui::print_banner`         | `ext::ui::print_banner`         |
| `lib::ui::print_banner_divider` | `ext::ui::print_banner_divider` |
| `lib::ui::spinner`              | `ext::ui::spinner`              |
| `lib::utils::venv`              | `ext::py::venv`                 |

Check an existing Python environment for a readable `bin/activate`. If it is missing or unreadable, `ext::py::venv` returns 1. Repair the environment or move it aside before asking the helper to create a fresh one.

## From v0.4 to v0.5

| Before                            | After                                                                                  |
| --------------------------------- | -------------------------------------------------------------------------------------- |
| `-p` or `--profile-targets`       | `--init-shell bash`, `--init-shell zsh` or `--init-shell auto` for an optional export  |
| `LIBSH_PROFILE_TARGETS`           | `LIBSH_INIT_SHELL` with `bash`, `zsh` or `auto`                                        |
| `profile.d` or `bash_env` targets | Export `LIBSH_DIR` in the calling environment and source `"$LIBSH_DIR/lib.sh"` in Bash |

Remove the old flags and unset the old variable. The installer rejects them. By default it leaves shell configuration alone. Opting in only exports a directory. Review and remove obsolete libsh source lines from your startup files, `/etc/profile.d/libsh.sh` and any associated `BASH_ENV` setting in `/etc/environment` after checking which scripts depend on them.

The installer now uses `libman`. Expect a recognized installation directory to move to `<directory>.libman-backup` and a managed symlink to take its place. If the destination is unrelated or a backup blocks the move, inspect both before retrying.

A nonempty `LIBSH_DIR` takes precedence over the checkout for operational scripts. Set it to the directory containing `lib.sh` or unset it to use the adjacent library. Check the return status when sourcing. Module failures and unreadable version metadata can now stop loading.

## From v0.3 to v0.4

`lib::networking::tcp_probe` and `lib::networking::tcp_dsn_probe` now use `lib::networking::tcp_wait`. Check that the host is a DNS name, IPv4 address or unbracketed IPv6 address, the port is in the range 1–65535 and the attempt count and timeout are integers from 1 to 999999999.

Check for OpenBSD-compatible `nc`, `sleep` and `uname`. The wrappers still exit 1 if the wait fails, including on invalid input.

The DSN wrapper passes the URL to `trurl` on the command line. For credentials, pass the URI variable's name to `lib::networking::endpoint_from_uri` and call `lib::networking::tcp_wait` with the resulting host and port. Handle its return status before continuing. Expect 0 for a connection, 1 for a failed wait and 2 for invalid arguments. Stop if a previously reachable host fails validation.

## From v0.2 to v0.3

| Before                     | After                            |
| -------------------------- | -------------------------------- |
| `lib::networking::tcp`     | `lib::networking::tcp_probe`     |
| `lib::networking::tcp_dsn` | `lib::networking::tcp_dsn_probe` |

Change the names in calls and function checks. Keep the arguments in their original order. Test in a separate shell because a failed connection still exits 1. Stop if either name is unresolved or the script continues after a failed probe.

## From v0.2.0 to v0.2.1

If your installer wrapper ignored status 1 from `bin/install`, remove that workaround. Successful installation now exits 0. Stop on any nonzero status and inspect the failure.

## From v0.1 to v0.2

### Update the loader and names

Source `lib/lib.sh` from the checkout to load all modules. If you source individual files, change `lib/perm.sh` to `lib/permissions.sh`. Update every call and function check.

| Before                    | After                             |
| ------------------------- | --------------------------------- |
| `array::contains`         | `lib::array::contains`            |
| `array::is_empty`         | `lib::array::is_empty`            |
| `git::branch_exists`      | `lib::git::branch_exists`         |
| `git::remote_exists`      | `lib::git::remote_exists`         |
| `git::toplevel`           | `lib::git::toplevel`              |
| `package::is_executable`  | `lib::package::is_executable`     |
| `paths::ensure_existence` | `lib::paths::ensure_existence`    |
| `perm::check_if_root`     | `lib::permissions::check_if_root` |
| `perm::run_as_root`       | `lib::permissions::run_as_root`   |
| `utils::rc`               | `lib::utils::rc`                  |
| `utils::venv`             | `lib::utils::venv`                |
| `log`                     | `lib::log::write COLOR MESSAGE`   |
| `log::cyan`               | `lib::log::cyan`                  |
| `log::green`              | `lib::log::green`                 |
| `log::red`                | `lib::log::red`                   |
| `log::yellow`             | `lib::log::yellow`                |
| `log_time`                | `lib::log::timed COLOR MESSAGE`   |
| `log_time::cyan`          | `lib::log::timed_cyan`            |
| `log_time::green`         | `lib::log::timed_green`           |
| `log_time::red`           | `lib::log::timed_red`             |
| `log_time::yellow`        | `lib::log::timed_yellow`          |

One-argument `log` and `log_time` calls discarded output. Remove them to keep that silence or use `lib::log::plain MESSAGE` for visible text. Backslash escapes in messages are now literal. Capture red messages on stderr. For upgrades to v0.6 or later, [replace the color calls again](#separate-terminal-output-from-file-writes) before running them.

`lib::utils::venv` creates and activates `.venv` when needed and returns to the caller. Check its status and explicitly end the script if you relied on the old `exit 0`. Stop if work runs outside the expected environment.

### Update scheduled jobs

| Before                                          | After                                                                                                                             |
| ----------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| `scripts/arch-linux.sh update`                  | `scripts/arch-update-packages.sh`                                                                                                 |
| `scripts/arch-linux.sh mirrors`                 | `scripts/arch-update-mirrors.sh`                                                                                                  |
| `scripts/dump-mysql.sh DB_URL DESTINATION`      | `scripts/mysql-backup.sh --host HOST --port PORT --username USER --databases NAMES --password-file FILE --output-dir DESTINATION` |
| `scripts/tar-backup.sh SOURCE NAME DESTINATION` | `scripts/archive-create.sh --sources SOURCE --name NAME --output-dir DESTINATION`                                                 |
| `help`, `deps`                                  | `--help`, `--check-prerequisites`                                                                                                 |
| Default output directory `$HOME/.bashlib`       | `$HOME/.libsh`                                                                                                                    |
| `dump_` filename prefix                         | `mysqldump_`                                                                                                                      |
| Time in backup names `HH:MM:SS`                 | `HH-MM-SS`                                                                                                                        |

Split the database URL into separate options and keep credentials out of the command line. Check `--dry-run` output before enabling jobs. Stop if destinations or filenames differ from what your retention and restore jobs expect.

### Review installation automation

`bin/install` used to print a message. It now installs files and can change system shell configuration when run as root. Pass `--no-modify-profile` to avoid profile changes.

If you vendor with `libtree`, update the remote and branch names in your automation. Stop if a new name already belongs to unrelated work.

| Before               | After            |
| -------------------- | ---------------- |
| `fmjstudios/bashlib` | `adnoctem/libsh` |
| `bashlib-upstream`   | `libsh-upstream` |
| `upstream/bashlib`   | `upstream/libsh` |
| `merging/bashlib`    | `merging/libsh`  |

## From v0.1.0 to v0.1.1

| Before                         | After                                                     |
| ------------------------------ | --------------------------------------------------------- |
| `bin/libinstall`               | `bin/libtree`                                             |
| `bashlib-lib` prefix in `pull` | `scripts/lib` by default, or the destination after `pull` |

Check the actual subtree path before changing source lines. The old `pull` hard-coded its prefix. Through v0.5, `update` merges into `lib` even if you supply a different destination. Stop before updating if your subtree lives elsewhere.
