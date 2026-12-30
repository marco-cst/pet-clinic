#!/usr/bin/env bash
# MANUAL, ONE-TIME EC2 step. Only the existing, empty petclinic schema is writable.
# Never execute against a populated schema or reuse this as an application entrypoint.
set -euo pipefail
umask 077
unset MYSQL_PWD
export MYSQL_HISTFILE=/dev/null
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
fail() { echo "$*" >&2; exit 1; }
[[ $(id -u) -eq 0 ]] || fail 'Run manually with sudo bash init-db.sh.'
[[ $# -eq 3 ]] || fail 'Usage: sudo bash init-db.sh RDS_ENDPOINT OFFICIAL_CA_BUNDLE EC2_PRIVATE_IP'
host=$1
ca=$2
app_host=$3
[[ $host =~ ^[A-Za-z0-9.-]+\.us-east-2\.rds\.amazonaws\.com$ ]] || fail 'Expected the verified Ohio RDS DNS endpoint.'
[[ -f $ca ]] || fail 'Missing official CA bundle.'
[[ $app_host == 10.0.10.29 ]] || fail 'Only the approved EC2 private IP is accepted. Review any IP change explicitly.'
[[ ! -L $root/secrets && ! -L $root/state ]] || fail 'Refusing symlinked output directories.'
[[ ! -e $root/state/init-petclinic.started && ! -e $root/state/init-petclinic.complete ]] || fail 'An initialization attempt already exists; review it, do not rerun.'
[[ ! -e $root/secrets/petclinic.app.password ]] || fail 'App secret already exists; do not replace it.'
cd "$root"
sha256sum --check sql/SHA256SUMS
client=$(command -v mariadb || command -v mysql || true)
[[ -n $client ]] || fail 'MariaDB/MySQL client missing.'
connection=(--host="$host" --port=3306 --database=petclinic --connect-timeout=10 --default-character-set=utf8mb4)
if "$client" --version | grep -q MariaDB; then
    connection+=(--ssl --ssl-ca="$ca" --ssl-verify-server-cert)
else
    connection+=(--ssl-mode=VERIFY_IDENTITY --ssl-ca="$ca")
fi
precheck="SELECT DATABASE(), VERSION(),
 (SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='petclinic') +
 (SELECT COUNT(*) FROM information_schema.routines WHERE routine_schema='petclinic') +
 (SELECT COUNT(*) FROM information_schema.events WHERE event_schema='petclinic'),
 (SELECT COUNT(*) FROM mysql.user WHERE User='petclinic_app'),
 (SELECT default_character_set_name FROM information_schema.schemata WHERE schema_name='petclinic'),
 (SELECT default_collation_name FROM information_schema.schemata WHERE schema_name='petclinic'),
 @@sql_require_primary_key, @@sql_generate_invisible_primary_key;
 SHOW SESSION STATUS LIKE 'Ssl_cipher';"
echo 'Read-only precheck: enter the admin password only in the client prompt on this EC2 terminal.'
metadata=$("$client" --defaults-file=/dev/null "${connection[@]}" --user=admin --password \
    --batch --raw --skip-column-names --execute="$precheck") || fail 'Read-only precheck failed; nothing initialized.'
mapfile -t rows <<< "$metadata"
IFS=$'\t' read -r database version objects accounts charset collation require_pk invisible_pk <<< "${rows[0]}"
[[ $database == petclinic && $version == 8.4.* ]] || fail 'Unexpected database or MySQL version.'
[[ $objects == 0 && $accounts == 0 ]] || fail 'Schema is not empty or petclinic_app already exists. Do not overwrite.'
[[ $charset == utf8mb4 && $collation == utf8mb4_unicode_ci ]] || fail 'Unexpected schema character set/collation; do not alter it automatically.'
[[ $require_pk == 0 && $invisible_pk == 0 ]] || fail 'Primary-key policies differ from the original schema. Review; do not change shared global RDS parameters automatically.'
[[ ${rows[1]:-} == $'Ssl_cipher\t'* && -n ${rows[1]#*$'\t'} ]] || fail 'TLS was not established.'

install -d -m 0700 -o root -g root "$root/secrets" "$root/state"
mkdir "$root/state/init.lock" || fail 'Another initialization is in progress.'
work=$(mktemp -d)
cleanup() {
    rm -f -- "$work/init.sql" "$work/app.pass" "$work/app.cnf" "$work/client.err" "$work/client.out"
    rmdir -- "$work"
    rmdir -- "$root/state/init.lock"
}
trap cleanup EXIT
date -u +%FT%TZ > "$root/state/init-petclinic.started"
app_password=$(openssl rand -hex 24)
[[ $app_password =~ ^[0-9a-f]{48}$ ]] || fail 'Password generation failed.'
printf '%s' "$app_password" > "$work/app.pass"
install -m 0400 -o 10001 -g 10001 "$work/app.pass" "$root/secrets/petclinic.app.password"
{
    printf "CREATE USER 'petclinic_app'@'%s' IDENTIFIED BY '%s' REQUIRE SSL WITH MAX_USER_CONNECTIONS 5;\n" "$app_host" "$app_password"
    cat sql/schema.sql
    printf '\n'
    cat sql/data.sql
    printf "\nGRANT SELECT, INSERT, UPDATE, DELETE ON petclinic.* TO 'petclinic_app'@'%s';\n" "$app_host"
    printf "SELECT 'APE10_INIT_OK', (SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='petclinic'), (SELECT COUNT(*) FROM vets), (SELECT COUNT(*) FROM specialties), (SELECT COUNT(*) FROM vet_specialties), (SELECT COUNT(*) FROM types), (SELECT COUNT(*) FROM owners), (SELECT COUNT(*) FROM pets), (SELECT COUNT(*) FROM visits);\n"
    printf "SELECT User, Host, ssl_type, max_user_connections FROM mysql.user WHERE User='petclinic_app' AND Host='%s';\n" "$app_host"
} > "$work/init.sql"
echo 'Import: the client will request the admin password again; type it locally. Never use -pPASSWORD.'
# Some client errors echo the failing SQL. Capture privately and redact the generated
# app password before preserving a log; never show the raw SQL or stderr on failure.
rc=0
"$client" --defaults-file=/dev/null "${connection[@]}" --user=admin --password \
    --batch --raw --skip-column-names < "$work/init.sql" > "$work/client.out" 2> "$work/client.err" || rc=$?
stdout=$(<"$work/client.out")
stderr=$(<"$work/client.err")
stdout=${stdout//"$app_password"/'[REDACTED]'}
stderr=${stderr//"$app_password"/'[REDACTED]'}
printf '%s\n%s\n' "$stdout" "$stderr" > "$root/state/init-petclinic.log"
[[ $rc -eq 0 ]] || fail 'Import failed. Root-only sanitized log in state/. Do not rerun, drop tables or modify existing databases.'
expected=$'APE10_INIT_OK\t7\t6\t3\t5\t6\t10\t13\t4'
grep -Fxq "$expected" <<< "$stdout" || fail 'Unexpected seed counts. Stop for review; do not repair automatically.'

# Test the application account without putting its password in argv, env or history.
printf '[client]\npassword=%s\n' "$app_password" > "$work/app.cnf"
unset app_password
"$client" --defaults-file="$work/app.cnf" "${connection[@]}" --user=petclinic_app \
    --batch --raw < sql/verify.sql > "$work/client.out" 2> "$work/client.err" || fail 'Application-account verification failed. Stop; keep the one-time marker and review connectivity/grants.'
cat "$work/client.out" >> "$root/state/init-petclinic.log"
cat "$work/client.out"
printf 'RDS_HOST=%s\nCOMPLETED_AT=%s\n' "$host" "$(date -u +%FT%TZ)" > "$root/state/init-petclinic.complete"
echo 'Initialization complete: seven original tables/seeds, TLS-only petclinic_app, four DML privileges on petclinic only. Password was not displayed.'
