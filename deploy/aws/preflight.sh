#!/usr/bin/env bash
# MANUAL EC2 checks only: does not pull images, create containers or modify RDS.
set -euo pipefail
[[ $(id -u) -eq 0 ]] || { echo 'Run with sudo bash preflight.sh.' >&2; exit 1; }
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
cd "$root"
[[ $(uname -m) == x86_64 ]] || { echo 'Requires x86_64.' >&2; exit 1; }
[[ -f .env && ! -L .env ]] || { echo 'Prepare the local .env with only the verified RDS_HOST.' >&2; exit 1; }
[[ -f application-aws.properties && ! -L application-aws.properties ]] || { echo 'External configuration missing.' >&2; exit 1; }
config_mode=$(stat -c '%a' application-aws.properties)
[[ $config_mode == 644 || $config_mode == 444 ]] || { echo 'Public application-aws.properties must be readable by UID 10001: use mode 0644 or 0444.' >&2; exit 1; }
for name in petclinic.app.password rds.truststore.password; do
    file="secrets/$name"
    [[ -f $file && ! -L $file ]] || { echo 'Missing runtime secret.' >&2; exit 1; }
    [[ $(stat -c '%u:%g:%a' "$file") == 10001:10001:400 ]] || { echo 'Secret must be owned 10001:10001 with mode 0400.' >&2; exit 1; }
    [[ $(stat -c '%s' "$file") -eq 48 ]] || { echo 'Unexpected secret length; do not show or substitute it with a placeholder.' >&2; exit 1; }
done
[[ $(stat -c '%u:%a' secrets) == 0:700 ]] || { echo 'secrets directory must be root-owned mode 0700.' >&2; exit 1; }
[[ -f certs/rds-truststore.p12 && ! -L certs/rds-truststore.p12 ]] || { echo 'Truststore missing.' >&2; exit 1; }
[[ $(stat -c '%a' certs/rds-truststore.p12) == 444 ]] || { echo 'Public certificate-only store must be mode 0444.' >&2; exit 1; }
[[ -f state/init-petclinic.complete ]] || { echo 'One-time initialization has not completed.' >&2; exit 1; }
listeners=$(ss -H -ltn '( sport = :80 )') || { echo 'Cannot inspect port 80; do not assume it is free.' >&2; exit 1; }
[[ -z $listeners ]] || { echo 'Port 80 is already occupied; do not stop other services automatically.' >&2; exit 1; }
available=$(awk '/^MemAvailable:/ { print $2 }' /proc/meminfo)
swap_total=$(awk '/^SwapTotal:/ { print $2 }' /proc/meminfo)
swap_free=$(awk '/^SwapFree:/ { print $2 }' /proc/meminfo)
[[ $available -ge 460800 ]] || { echo 'Less than 450 MiB RAM available; stop and inspect host workloads.' >&2; exit 1; }
# A 1 GiB encrypted mapper loses a swap header page. Allow up to 1 MiB for metadata.
[[ $swap_total -ge 1047552 ]] || { echo 'A 1 GiB encrypted swap mapper (1023 MiB usable minimum) is required.' >&2; exit 1; }
[[ $swap_free -ge 786432 ]] || { echo 'Less than 768 MiB swap free; inspect pressure before deploying.' >&2; exit 1; }
helper=/usr/local/libexec/ape10-encrypted-swap
[[ -f $helper && ! -L $helper && $(stat -c '%u:%g:%a' "$helper") == 0:0:755 ]] || { echo 'Trusted encrypted-swap helper missing/unsafe.' >&2; exit 1; }
cmp -s "$root/prepare-swap.sh" "$helper" || { echo 'Installed encrypted helper differs from the reviewed artifact.' >&2; exit 1; }
systemctl is-enabled --quiet ape10-encrypted-swap.service
systemctl is-active --quiet ape10-encrypted-swap.service
"$helper" verify
printf 'Admission: RAM available=%s KiB; swap total=%s KiB, free=%s KiB. This is not a guarantee of sufficient memory.\n' "$available" "$swap_total" "$swap_free"
disk_available=$(df -Pk /var/lib/docker | awk 'NR==2 { print $4 }')
[[ $disk_available -ge 1048576 ]] || { echo 'Less than 1 GiB free for Docker. Inspect storage without pruning or resizing automatically.' >&2; exit 1; }
docker version --format 'Server={{.Server.Version}}'
docker compose version
docker info --format '{"MemoryLimit":{{json .MemoryLimit}},"SwapLimit":{{json .SwapLimit}},"CgroupVersion":{{json .CgroupVersion}}}' | python3 -c '
import json,sys
i=json.load(sys.stdin)
assert i["MemoryLimit"] and i["SwapLimit"], "Kernel/Docker cannot enforce RAM/swap limits; do not deploy"
assert str(i["CgroupVersion"]) in ("1","2"), "Unknown cgroup implementation"
print("Docker/kernel RAM and swap limits supported; cgroup v"+str(i["CgroupVersion"]))
'
docker compose --env-file .env -f compose.aws.yml config --quiet
initialized_host=$(sed -n 's/^RDS_HOST=//p' state/init-petclinic.complete)
docker compose --env-file .env -f compose.aws.yml config --format json | python3 -c '
import json,sys
c=json.load(sys.stdin)
e=c["services"]["app"]["environment"]
u=e["MYSQL_URL"]
assert "CHANGE_ME" not in u and ".us-east-2.rds.amazonaws.com:3306/petclinic?" in u
assert "sslMode=VERIFY_IDENTITY" in u and e["MYSQL_USER"]=="petclinic_app"
assert u.startswith("jdbc:mysql://"+sys.argv[1]+":3306/petclinic?")
assert set(c["services"])=={"app"}
app=c["services"]["app"]
assert int(app["mem_limit"])==536870912 and int(app["memswap_limit"])==805306368
assert "-Xmx256m" in e["JAVA_TOOL_OPTIONS"] and app["read_only"]
print("Compose valid: app only, private RDS DNS, strict TLS, no secret values displayed.")
' "$initialized_host"
image=marcocst/petclinic@sha256:d3bc1f05cef212483a71e0f2a70f21c414ab0e4d631a2bbef3a722e4e174c18e
docker manifest inspect "$image" | python3 -c '
import json,sys
m=json.load(sys.stdin)
a=[x for x in m["manifests"] if x.get("platform",{}).get("os")=="linux" and x.get("platform",{}).get("architecture")=="amd64"]
assert len(a)==1 and a[0]["digest"]=="sha256:a7e8f32d468d10c45ef4fdd81bee4900c6a9211ea9478b9d206c021163ddd827"
print("Pinned OCI index contains the verified linux/amd64 manifest.")
'
echo 'Preflight passed. No image pulled, app started or AWS/RDS configuration changed.'
