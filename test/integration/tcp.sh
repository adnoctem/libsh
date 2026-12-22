#!/usr/bin/env bash
# Real TCP integration for both tcp_wait clients: /dev/tcp under timeout and
# the OpenBSD/macOS nc fallback. An nc listener serves both; no Python/Node
# test server is required. Without timeout, only the fallback is tested.
set -euo pipefail

# shellcheck disable=SC1090 # test either the checkout or an installed bundle
source "${1:?Pass the installed lib.sh path}"
test_tcp_dir=$(mktemp -d)
test_tcp_pid=''
#######################################
# Stop the test TCP listener and remove temporary fixture files.
# Globals:
#   test_tcp_pid, test_tcp_dir (read)
# Arguments:
#   None
# Outputs:
#   Cleanup errors to stderr; listener shutdown errors are suppressed.
# Returns:
#   The rm status.
#######################################
cleanup() {
  if [[ -n $test_tcp_pid ]]; then
    kill "$test_tcp_pid" 2>/dev/null || true
    wait "$test_tcp_pid" 2>/dev/null || true
  fi
  rm -rf "$test_tcp_dir"
}
trap cleanup EXIT
trap 'exit 1' INT TERM

#######################################
# Run tcp_wait with one client; the nc fallback runs in a subshell whose
# command shim hides timeout.
# Globals:
#   None
# Arguments:
#   1 - Client to use: timeout or nc
#   2+ - tcp_wait arguments
# Outputs:
#   tcp_wait progress to stdout and errors to stderr.
# Returns:
#   The tcp_wait status.
#######################################
wait_with_client() {
  local client=$1

  shift
  (
    if [[ $client == nc ]]; then
      # shellcheck disable=SC2329 # availability shim read by tcp_wait
      command() {
        [[ $1 != -v || $2 != timeout ]] || return 1
        builtin command "$@"
      }
    fi
    lib::net::tcp_wait "$@"
  )
}

#######################################
# Check one tcp_wait client against an open, then a closed, local port.
# Globals:
#   test_tcp_pid, test_tcp_port, test_tcp_dir (read/written)
# Arguments:
#   1 - Client to test: timeout or nc
# Outputs:
#   tcp_wait progress to stdout; failures to stderr.
# Returns:
#   0 on success; exits 1 on an unexpected result.
#######################################
check_tcp_client() {
  local client=$1

  # Retry a randomly chosen local port if another process already owns it.
  for ((test_tcp_bind = 0; test_tcp_bind < 10; test_tcp_bind++)); do
    test_tcp_port=$((20000 + RANDOM))
    nc -l 127.0.0.1 "$test_tcp_port" </dev/null >"$test_tcp_dir/out" 2>"$test_tcp_dir/err" &
    test_tcp_pid=$!
    sleep 0.1
    if kill -0 "$test_tcp_pid" 2>/dev/null; then break; fi
    wait "$test_tcp_pid" 2>/dev/null || true
    test_tcp_pid=''
  done
  [[ -n $test_tcp_pid ]] || {
    cat "$test_tcp_dir/err" >&2
    exit 1
  }

  wait_with_client "$client" 127.0.0.1 "$test_tcp_port" --attempts 3 --timeout 1 --interval 1

  # Kill/wait is bounded even if a platform keeps its listener open after -z.
  kill "$test_tcp_pid" 2>/dev/null || true
  wait "$test_tcp_pid" 2>/dev/null || true
  test_tcp_pid=''
  if wait_with_client "$client" 127.0.0.1 "$test_tcp_port" --attempts 2 --timeout 1 --interval 0; then
    printf 'Closed local endpoint unexpectedly accepted a connection (%s).\n' "$client" >&2
    exit 1
  fi
}

if command -v timeout >/dev/null 2>&1; then
  check_tcp_client timeout
fi
check_tcp_client nc
printf 'Real TCP integration passed.\n'
