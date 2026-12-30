#!/usr/bin/env bash
# Manual recovery: capture private diagnostics, then stop ONLY the verified APE 10 app.
# No down, deletion, swapoff, SQL, secret changes, Docker daemon restart or resize.
set -euo pipefail
umask 077
[[ $(id -u) -eq 0 ]] || { echo 'Run with sudo bash recover-startup.sh.' >&2; exit 1; }
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
cd "$root"
ids_output=$(docker compose --env-file .env -f compose.aws.yml ps -aq app)
if [[ -z $ids_output ]]; then echo 'No app container to stop; no changes made.'; exit 0; fi
mapfile -t ids <<< "$ids_output"
[[ ${#ids[@]} -eq 1 && -n ${ids[0]} ]] || { echo 'Unexpected app count; review without stopping other resources.' >&2; exit 1; }
id=${ids[0]}
docker inspect --format '{"Project":{{json (index .Config.Labels "com.docker.compose.project")}},"Service":{{json (index .Config.Labels "com.docker.compose.service")}},"Image":{{json .Config.Image}}}' "$id" | python3 -c '
import json,sys
i=json.load(sys.stdin)
assert i["Project"]=="ape10-petclinic" and i["Service"]=="app"
assert i["Image"] in ("marcocst/petclinic@sha256:d3bc1f05cef212483a71e0f2a70f21c414ab0e4d631a2bbef3a722e4e174c18e","docker.io/marcocst/petclinic@sha256:d3bc1f05cef212483a71e0f2a70f21c414ab0e4d631a2bbef3a722e4e174c18e")
'
[[ ! -L state ]] || { echo 'Refusing symlinked state directory.' >&2; exit 1; }
install -d -m 0700 -o root -g root state
out=$(mktemp -d "$root/state/recovery-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")
created=$(docker inspect --format '{{.Created}}' "$id")
free -m > "$out/host-memory.txt"
swapon --show > "$out/host-swap.txt"
docker inspect --format 'OOMKilled={{.State.OOMKilled}} ExitCode={{.State.ExitCode}} Restarts={{.RestartCount}} Running={{.State.Running}}' "$id" > "$out/container-state.txt" || true
docker events --since "$created" --until "$(date -u +%FT%TZ)" --filter type=container --filter container="$id" --filter event=oom --format '{{.Action}}' > "$out/oom-events.txt" || true
docker logs --tail 120 "$id" > "$out/app-private.log" 2>&1 || true
if command -v journalctl >/dev/null; then
    journalctl -k --since '-10 minutes' --no-pager | grep -Ei 'out of memory|oom-kill|killed process' > "$out/kernel-private.log" || true
fi
docker stop --time 30 "$id"
helper=/usr/local/libexec/ape10-encrypted-swap
if [[ -f $helper && ! -L $helper && $(stat -c '%u:%g:%a' "$helper") == 0:0:755 ]] && cmp -s "$root/prepare-swap.sh" "$helper"; then
    "$helper" verify > "$out/encrypted-swap-status.txt" 2>&1 || true
fi
free -m > "$out/host-memory-after-stop.txt"
printf 'Only the verified APE 10 app was stopped. Diagnostics are private: %s\n' "${out#$root/}"
echo 'Encrypted swap is deliberately kept active. Do not upload raw logs, rerun bootstrap or close mappings under pressure. Review before another attempt or guarded swap deactivation.'
