#!/bin/bash
# Echo this boot's Zomboid player log to stdout, ignoring older boot logs.

set -u
export LC_ALL=C

logdir="${1:-/root/Zomboid/Logs}"
parent_pid="${2:-$PPID}"
poll_interval="${PLAYER_LOG_POLL_INTERVAL:-0.5}"

declare -A baseline=()
if [ -d "$logdir" ]; then
	while IFS= read -r -d '' path; do
		baseline["$path"]=1
	done < <(find "$logdir" -maxdepth 1 -type f -name '*_user.txt' -print0 2>/dev/null)
fi

tail_pid=""
current=""

stop_tail() {
	if [ -n "$tail_pid" ]; then
		kill "$tail_pid" 2>/dev/null || true
		wait "$tail_pid" 2>/dev/null || true
		tail_pid=""
	fi
}

cleanup() {
	stop_tail
}

on_signal() {
	cleanup
	exit 0
}

trap cleanup EXIT
trap on_signal TERM INT HUP

parent_alive() {
	[ -n "$parent_pid" ] || return 1
	kill -0 "$parent_pid" 2>/dev/null || return 1
	if [ -r "/proc/$parent_pid/stat" ]; then
		local stat state
		stat=$(cat "/proc/$parent_pid/stat" 2>/dev/null) || return 1
		stat=${stat##*) }
		state=${stat%% *}
		[ "$state" != "Z" ] || return 1
	fi
	return 0
}

while parent_alive; do
	# Filenames are boot timestamps, so lexical order matches boot order.
	newest=""
	while IFS= read -r -d '' path; do
		[ -z "${baseline[$path]+x}" ] || continue
		if [ -z "$newest" ] || [[ "$path" > "$newest" ]]; then
			newest="$path"
		fi
	done < <(find "$logdir" -maxdepth 1 -type f -name '*_user.txt' -print0 2>/dev/null)

	if [ -n "$newest" ] && [ "$newest" != "$current" ] &&
		{ [ -z "$current" ] || [[ "$newest" > "$current" ]]; }; then
		stop_tail
		current="$newest"
		tail -n +1 -F -- "$current" </dev/null &
		tail_pid=$!
	fi

	sleep "$poll_interval"
done
