#!/bin/bash
set -euo pipefail
REAL_BWRAP="${MXC_REAL_BWRAP:-/usr/bin/bwrap}"
USERNS_FILTER="${MXC_USERNS_FILTER:-/usr/local/lib/mxc/deny-userns.bpf}"

args=("$@")

starts_a_sandbox() {
  for arg in "${args[@]}"; do
    case "$arg" in
      --unshare-user | --userns) return 0 ;;
      --) return 1 ;;
    esac
  done
  return 1
}

keep_the_containers_proc_masks() {
  for ((i = 0; i + 1 < ${#args[@]}; i++)); do
    if [ "${args[i]}" = --proc ] && [ "${args[i + 1]}" = /proc ]; then
      args[i]=--ro-bind
      args=("${args[@]:0:i+1}" /proc "${args[@]:i+1}")
      break
    fi
  done
}

run_without_nested_user_namespaces_or_visible_options() {
  exec {filter_fd}<"$USERNS_FILTER"
  for ((i = 0; i < ${#args[@]}; i++)); do
    [ "${args[i]}" = -- ] && break
  done
  exec {options_fd}< <(printf '%s\0' "${args[@]:0:i}")
  exec "$REAL_BWRAP" --add-seccomp-fd "$filter_fd" --args "$options_fd" "${args[@]:i}"
}

sandbox=
starts_a_sandbox && sandbox=1
[ "${MXC_BWRAP_PROC:-}" = bind ] && keep_the_containers_proc_masks
[ -n "$sandbox" ] && run_without_nested_user_namespaces_or_visible_options
exec "$REAL_BWRAP" "${args[@]}"
