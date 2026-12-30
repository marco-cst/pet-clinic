#!/usr/bin/env bash
# MANUAL EC2 step only. Installs tools and starts Docker, not the application.
set -euo pipefail
[[ $(id -u) -eq 0 ]] || { echo 'Run with sudo bash install-docker.sh.' >&2; exit 1; }
[[ $(uname -m) == x86_64 ]] || { echo 'Requires x86_64, not ARM.' >&2; exit 1; }
# System release metadata, not a credential file.
source /etc/os-release
[[ $ID == amzn && $VERSION_ID == 2023 ]] || { echo 'Requires Amazon Linux 2023.' >&2; exit 1; }
free_kib=$(df -Pk / | awk 'NR==2 { print $4 }')
[[ $free_kib -ge 2097152 ]] || { echo 'Less than 2 GiB free on the root filesystem; inspect storage before installing.' >&2; exit 1; }

version=v5.6.1
digest=47737f4236e6d3ccea7291995203f8f018058783b4c3a9469119811a0b5db8c0
plugin=/usr/local/lib/docker/cli-plugins/docker-compose
if command -v docker >/dev/null && docker compose version >/dev/null 2>&1; then
    installed=$(docker compose version --short)
    [[ ${installed#v} == ${version#v} ]] || {
        echo 'Another Compose version exists. Stop; do not overwrite it automatically.' >&2; exit 1;
    }
fi
dnf install -y docker openssl java-17-amazon-corretto-headless python3
# AL2023 commonly already supplies curl-minimal; do not replace it with curl-full.
if ! command -v curl >/dev/null; then dnf install -y curl-minimal; fi
if [[ ! -e $plugin ]]; then
    work=$(mktemp -d)
    cleanup() { rm -f -- "$work/docker-compose-linux-x86_64"; rmdir -- "$work"; }
    trap cleanup EXIT
    curl --proto '=https' --proto-redir '=https' --tlsv1.2 -fL \
        "https://github.com/docker/compose/releases/download/$version/docker-compose-linux-x86_64" \
        -o "$work/docker-compose-linux-x86_64"
    printf '%s  %s\n' "$digest" "$work/docker-compose-linux-x86_64" | sha256sum --check --status
    install -d -m 0755 /usr/local/lib/docker/cli-plugins
    install -m 0755 "$work/docker-compose-linux-x86_64" "$plugin"
else
    printf '%s  %s\n' "$digest" "$plugin" | sha256sum --check --status || {
        echo 'Existing plugin differs from the pinned release; stop without overwriting.' >&2; exit 1;
    }
fi
systemctl enable --now docker
docker version
docker compose version
keytool -help >/dev/null 2>&1
echo 'Tools installed. No application container was started. Use sudo docker; docker group access is root-equivalent.'
