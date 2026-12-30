#!/usr/bin/env bash
# Offline preparation from an already downloaded OFFICIAL RDS certificate bundle.
set -euo pipefail
umask 077
export LC_ALL=C
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
check_only=false
if [[ ${1:-} == --check-only ]]; then check_only=true; shift; fi
[[ $# -eq 1 && -f $1 ]] || { echo 'Usage: [sudo] bash prepare-truststore.sh [--check-only] OFFICIAL_BUNDLE.pem' >&2; exit 1; }
bundle=$1
command -v openssl >/dev/null
if grep -q 'PRIVATE KEY' "$bundle"; then echo 'Refusing a file containing private-key material.' >&2; exit 1; fi
if ! $check_only; then
    [[ $(id -u) -eq 0 ]] || { echo 'Use sudo to install the store and runtime secret with correct ownership.' >&2; exit 1; }
    command -v keytool >/dev/null
    [[ ! -L $root/secrets && ! -L $root/certs ]] || { echo 'Refusing symlinked output directories.' >&2; exit 1; }
    [[ ! -e $root/certs/rds-truststore.p12 && ! -e $root/secrets/rds.truststore.password ]] || {
        echo 'Store or password already exists. Do not overwrite; review rotation separately.' >&2; exit 1;
    }
fi
work=$(mktemp -d)
cleanup() {
    rm -f -- "$work"/cert-*.pem "$work/candidate.p12" "$work/store.pass"
    rmdir -- "$work"
}
trap cleanup EXIT
awk -v out="$work" '
    { sub(/\r$/, "") }
    /-----BEGIN CERTIFICATE-----/ { n++; f=sprintf("%s/cert-%03d.pem",out,n) }
    f!="" { print > f }
    /-----END CERTIFICATE-----/ { close(f); f="" }
    END { if (n==0 || f!="") exit 1 }
' "$bundle"
if ! $check_only; then
    store_password=$(openssl rand -hex 24)
    printf '%s' "$store_password" > "$work/store.pass"
    unset store_password
fi
count=0
declare -A seen=()
for cert in "$work"/cert-*.pem; do
    openssl x509 -in "$cert" -noout -checkend 0 >/dev/null
    subject=$(openssl x509 -in "$cert" -noout -subject -nameopt RFC2253)
    issuer=$(openssl x509 -in "$cert" -noout -issuer -nameopt RFC2253)
    [[ ${subject#subject=} == "${issuer#issuer=}" ]] || continue
    openssl x509 -in "$cert" -noout -ext basicConstraints | grep -q 'CA:TRUE'
    openssl verify -check_ss_sig -CAfile "$cert" "$cert" >/dev/null
    fingerprint=$(openssl x509 -in "$cert" -noout -fingerprint -sha256)
    [[ -z ${seen[$fingerprint]+yes} ]] || continue
    seen[$fingerprint]=yes
    count=$((count + 1))
    if ! $check_only; then
        keytool -importcert -noprompt -alias "rds-root-$count" -file "$cert" \
            -keystore "$work/candidate.p12" -storetype PKCS12 -storepass:file "$work/store.pass" >/dev/null
    fi
done
[[ $count -gt 0 ]] || { echo 'No valid self-signed CA roots found.' >&2; exit 1; }
if $check_only; then
    printf 'Certificate parsing OK: %s unique valid CA roots. This does not validate an RDS connection or certify the bundle origin.\n' "$count"
    exit 0
fi
keytool -list -keystore "$work/candidate.p12" -storetype PKCS12 -storepass:file "$work/store.pass" >/dev/null
install -d -m 0700 -o root -g root "$root/secrets"
install -d -m 0755 -o root -g root "$root/certs"
install -m 0400 -o 10001 -g 10001 "$work/store.pass" "$root/secrets/rds.truststore.password"
# Certificate-only truststore: contains no private keys; everyone may read its public CA entries.
install -m 0444 -o root -g root "$work/candidate.p12" "$root/certs/rds-truststore.p12"
printf 'Prepared PKCS12 store with %s CA roots. Password not displayed; store will be mounted read-only.\n' "$count"
