#!/usr/bin/env bash
# Manual, read-only monitoring of the one APE 10 app. Never prints secrets/config env.
set -euo pipefail
umask 077
[[ $(id -u) -eq 0 ]] || { echo 'Run with sudo bash monitor-startup.sh.' >&2; exit 1; }
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
cd "$root"
helper=/usr/local/libexec/ape10-encrypted-swap
[[ -f $helper && ! -L $helper && $(stat -c '%u:%g:%a' "$helper") == 0:0:755 ]] || { echo 'Trusted encrypted-swap verifier unavailable.' >&2; exit 1; }
cmp -s "$root/prepare-swap.sh" "$helper" || { echo 'Encrypted-swap helper version mismatch.' >&2; exit 1; }
ids_output=$(docker compose --env-file .env -f compose.aws.yml ps -aq app)
mapfile -t ids <<< "$ids_output"
[[ ${#ids[@]} -eq 1 && -n ${ids[0]} ]] || { echo 'Expected exactly one app container.' >&2; exit 1; }
id=${ids[0]}
docker inspect --format '{"Project":{{json (index .Config.Labels "com.docker.compose.project")}},"Service":{{json (index .Config.Labels "com.docker.compose.service")}},"Image":{{json .Config.Image}}}' "$id" | python3 -c '
import json,sys
i=json.load(sys.stdin)
assert i["Project"]=="ape10-petclinic" and i["Service"]=="app"
assert i["Image"] in ("marcocst/petclinic@sha256:d3bc1f05cef212483a71e0f2a70f21c414ab0e4d631a2bbef3a722e4e174c18e","docker.io/marcocst/petclinic@sha256:d3bc1f05cef212483a71e0f2a70f21c414ab0e4d631a2bbef3a722e4e174c18e")
'
[[ ! -L state ]] || { echo 'Refusing symlinked state directory.' >&2; exit 1; }
install -d -m 0700 -o root -g root state
out=$(mktemp -d "$root/state/startup-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")
created=$(docker inspect --format '{{.Created}}' "$id")
printf '%s\n' "$id" > "$out/container-id.txt"
echo 'Monitoring up to 300 seconds; three consecutive healthy samples required.'
start=$SECONDS
healthy_samples=0
while (( SECONDS - start < 300 )); do
    "$helper" verify
    state=$(docker inspect --format '{"Running":{{json .State.Running}},"ExitCode":{{json .State.ExitCode}},"OOMKilled":{{json .State.OOMKilled}},"Pid":{{json .State.Pid}},"Restarts":{{json .RestartCount}},"Memory":{{json .HostConfig.Memory}},"MemorySwap":{{json .HostConfig.MemorySwap}}}' "$id")
    printf '%s\n' "$state" >> "$out/states.jsonl"
    read -r running exit_code oom pid restarts memory combined <<< "$(python3 -c 'import json,sys;i=json.loads(sys.argv[1]);print(str(i["Running"]).lower(),i["ExitCode"],str(i["OOMKilled"]).lower(),i["Pid"],i["Restarts"],i["Memory"],i["MemorySwap"])' "$state")"
    [[ $memory -eq 536870912 && $combined -eq 805306368 ]] || { echo 'Unexpected runtime RAM/swap limits; recover, do not accept this startup.' >&2; exit 2; }
    health=$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}missing{{end}}' "$id")
    available=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
    swap_free=$(awk '/^SwapFree:/ {print $2}' /proc/meminfo)
    printf '%s health=%s restarts=%s RAM_available_KiB=%s swap_free_KiB=%s\n' "$(date -u +%FT%TZ)" "$health" "$restarts" "$available" "$swap_free" | tee -a "$out/host-samples.txt"
    docker stats --no-stream --format 'CPU={{.CPUPerc}} MEM={{.MemUsage}} PIDS={{.PIDs}}' "$id" | tee -a "$out/docker-stats.txt"
    cgroup_oom=0
    if [[ $pid -gt 0 && -r /proc/$pid/cgroup ]]; then
        group=$(awk -F: '$1=="0" {print $3}' "/proc/$pid/cgroup")
        if [[ -n $group && $group != *..* && -r /sys/fs/cgroup$group/memory.swap.current ]]; then
            swap_bytes=$(<"/sys/fs/cgroup$group/memory.swap.current")
            cgroup_oom=$(awk '$1=="oom_kill" {print $2}' "/sys/fs/cgroup$group/memory.events")
            printf 'cgroup_v2 swap_bytes=%s oom_kill=%s\n' "$swap_bytes" "$cgroup_oom" | tee -a "$out/cgroup.txt"
        else
            group=$(awk -F: '$2 ~ /(^|,)memory(,|$)/ {print $3}' "/proc/$pid/cgroup")
            if [[ -n $group && $group != *..* && -r /sys/fs/cgroup/memory$group/memory.memsw.usage_in_bytes ]]; then
                ram=$(<"/sys/fs/cgroup/memory$group/memory.usage_in_bytes")
                total=$(<"/sys/fs/cgroup/memory$group/memory.memsw.usage_in_bytes")
                printf 'cgroup_v1 swap_estimated_bytes=%s\n' "$(( total > ram ? total - ram : 0 ))" | tee -a "$out/cgroup.txt"
            else
                echo 'Per-container swap counter unavailable; inspect cgroup layout before claiming a swap measurement.' | tee -a "$out/cgroup.txt"
            fi
        fi
    fi
    docker events --since "$created" --until "$(date -u +%FT%TZ)" --filter type=container --filter container="$id" --filter event=oom --format '{{.Action}}' > "$out/oom-events.txt"
    if [[ $oom == true || $cgroup_oom -gt 0 || $restarts -gt 0 || $exit_code -eq 137 || -s $out/oom-events.txt ]]; then
        echo 'OOM/restart detected. Run recover-startup.sh; do not repeat initialization.' >&2; exit 2
    fi
    [[ $running == true && $health != unhealthy && $health != missing ]] || { echo 'Stopped/unhealthy app; run recovery.' >&2; exit 2; }
    [[ $available -ge 102400 && $swap_free -ge 262144 ]] || { echo 'Emergency headroom lost (<100 MiB RAM or <256 MiB free swap); run recovery promptly.' >&2; exit 2; }
    if [[ $health == healthy ]]; then healthy_samples=$((healthy_samples + 1)); else healthy_samples=0; fi
    if [[ $healthy_samples -ge 3 ]]; then
        printf 'Initial startup healthy without observed OOM/restarts. Private samples: %s\n' "${out#$root/}"
        echo 'Continue a longer observation and CRUD test. This short startup test does not prove sustained capacity.'
        exit 0
    fi
    sleep 5
done
echo 'Startup exceeded 300 seconds; run recovery and review before another attempt.' >&2
exit 2
