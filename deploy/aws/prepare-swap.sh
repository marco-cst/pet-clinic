#!/usr/bin/env bash
# Manual AL2023 encrypted-swap lifecycle. Never format a root/partition/backing file.
# The only mkswap target is the validated, owned /dev/mapper/ape10-swap mapping.
set -euo pipefail
umask 077
export LC_ALL=C
fail() { echo "$*" >&2; exit 1; }
[[ $(id -u) -eq 0 ]] || fail 'Run with sudo.'
[[ $(uname -m) == x86_64 ]] || fail 'Requires x86_64.'
source /etc/os-release
[[ $ID == amzn && $VERSION_ID == 2023 ]] || fail 'Requires Amazon Linux 2023.'
store=/var/lib/ape10-encrypted-swap
backing=$store/backing.bin
identity=$store/backing.identity
runtime=/run/ape10-encrypted-swap
record=$runtime/owner
name=ape10-swap
mapper=/dev/mapper/ape10-swap
helper=/usr/local/libexec/ape10-encrypted-swap
unit=/etc/systemd/system/ape10-encrypted-swap.service
bytes=1073741824
action=${1:-prepare}
[[ $# -le 1 && $action =~ ^(prepare|activate|verify|deactivate)$ ]] || fail 'Usage: prepare-swap.sh [prepare|activate|verify|deactivate]'
for cmd in flock findmnt losetup cryptsetup dmsetup blockdev swapon swapoff mkswap stat awk readlink; do command -v "$cmd" >/dev/null; done
exec 9>/run/lock/ape10-encrypted-swap.lock
flock -n 9 || fail 'Another encrypted-swap operation is running.'

check_legacy() {
    [[ ! -e /swapfile-ape10 && ! -L /swapfile-ape10 ]] || fail 'Legacy plaintext swap path exists. Do not adopt, overwrite or activate it.'
    for config in /etc/fstab /etc/crypttab; do
        [[ -e $config ]] || continue
        [[ -f $config && ! -L $config ]] || fail 'Unexpected boot configuration type.'
        conflict=$(awk -v b="$backing" -v m="$mapper" '$0 !~ /^[[:space:]]*#/ && ($1=="/swapfile-ape10" || $1==b || $1==m || $1=="ape10-swap" || $1=="LABEL=ape10-swap" || $1=="LABEL=ape10-crypt-swap") {found=1} END {print found+0}' "$config")
        [[ $conflict == 0 ]] || fail 'Conflicting fstab/crypttab entry. Review without changing existing boot configuration.'
    done
}
check_backing() {
    [[ -d $store && ! -L $store && $(stat -c '%u:%g:%a' "$store") == 0:0:700 ]] || fail 'Backing directory must be root:root 0700, not a symlink.'
    [[ -f $backing && ! -L $backing && $(stat -c '%u:%g:%a:%h' "$backing") == 0:0:600:1 ]] || fail 'Unrecognized backing-file ownership/mode/type/hardlinks.'
    [[ $(stat -c '%s' "$backing") -eq $bytes ]] || fail 'Backing file must be exactly 1 GiB; never overwritten.'
    [[ $(( $(stat -c '%b' "$backing") * 512 )) -ge $bytes ]] || fail 'Sparse or partial backing file; stop.'
    [[ -f $identity && ! -L $identity && $(stat -c '%u:%g:%a:%h' "$identity") == 0:0:600:1 ]] || fail 'Missing or unsafe backing ownership marker.'
    fs_uuid=$(findmnt -n -o UUID --target "$store")
    [[ -n $fs_uuid ]] || fail 'Filesystem identity unavailable.'
    expected="ape10-encrypted-v1 $fs_uuid $(stat -c '%i:%s' "$backing")"
    [[ $(<"$identity") == "$expected" ]] || fail 'Backing identity changed; no formatting or adoption.'
}
read_owner() {
    [[ -d $runtime && ! -L $runtime && $(stat -c '%u:%g:%a' "$runtime") == 0:0:700 ]] || fail 'Unsafe/missing runtime ownership directory.'
    [[ -f $record && ! -L $record && $(stat -c '%u:%g:%a:%h' "$record") == 0:0:600:1 ]] || fail 'No trustworthy runtime owner record; do not touch existing devices.'
    mapfile -t owner < "$record"
    [[ ${#owner[@]} -eq 3 && ${owner[0]} == ape10-encrypted-v1 ]] || fail 'Invalid owner record.'
    [[ ${owner[1]} == "$(</proc/sys/kernel/random/boot_id)" ]] || fail 'Owner record is from another boot.'
    loop=${owner[2]}
    [[ $loop =~ ^/dev/loop[0-9]+$ ]] || fail 'Only an owned loop device may be used.'
}
check_loop() {
    [[ $(stat -c '%F' "$loop") == 'block special file' ]] || fail 'Not a loop block device.'
    loop_info=$(losetup --list --noheadings --raw --output BACK-FILE,OFFSET,SIZELIMIT,RO "$loop")
    read -r file offset limit ro <<< "$loop_info"
    [[ $file == "$backing" && $offset == 0 && $limit == "$bytes" && $ro == 0 ]] || fail 'Loop device is not the exact owned backing/size/offset.'
    [[ $(blockdev --getsize64 "$loop") -eq $bytes ]] || fail 'Unexpected loop size.'
}
check_mapper() {
    [[ -b $mapper ]] || fail 'Encrypted mapper is missing or not a block device.'
    status=$(cryptsetup status "$name") || fail 'cryptsetup cannot identify this mapping.'
    grep -Eq '^[[:space:]]*type:[[:space:]]*PLAIN[[:space:]]*$' <<< "$status" || fail 'Mapping is not PLAIN dm-crypt.'
    grep -Eq '^[[:space:]]*cipher:[[:space:]]*aes-xts-plain64[[:space:]]*$' <<< "$status" || fail 'Unexpected cipher.'
    grep -Eq '^[[:space:]]*keysize:[[:space:]]*512[[:space:]]+bits[[:space:]]*$' <<< "$status" || fail 'Unexpected key size.'
    grep -Eq '^[[:space:]]*offset:[[:space:]]*0[[:space:]]+sectors[[:space:]]*$' <<< "$status" || fail 'Unexpected mapper offset.'
    grep -Eq '^[[:space:]]*sector size:[[:space:]]*512[[:space:]]*$' <<< "$status" || fail 'Unexpected encryption sector size.'
    grep -Eq '^[[:space:]]*mode:[[:space:]]*read/write[[:space:]]*$' <<< "$status" || fail 'Mapper is not read/write.'
    device=$(awk '$1=="device:" {print $2}' <<< "$status")
    [[ $(readlink -f "$device") == "$(readlink -f "$loop")" ]] || fail 'Mapper points to another device; never format it.'
    uuid=$(dmsetup info -c --noheadings -o uuid "$name"); uuid=${uuid//[[:space:]]/}
    [[ $uuid == CRYPT-PLAIN-* && $uuid == *-ape10-swap ]] || fail 'Unexpected device-mapper identity.'
    real_mapper=$(readlink -f "$mapper")
    [[ $real_mapper =~ ^/dev/dm-[0-9]+$ && $(blockdev --getsize64 "$mapper") -eq $bytes ]] || fail 'Unexpected mapper size/path.'
    slaves=$(find "/sys/class/block/${real_mapper##*/}/slaves" -mindepth 1 -maxdepth 1 -printf '%f\n')
    [[ $slaves == "${loop##*/}" ]] || fail 'Unexpected mapping dependency chain.'
    holders=$(find "/sys/class/block/${loop##*/}/holders" -mindepth 1 -maxdepth 1 -printf '%f\n')
    [[ $holders == "${real_mapper##*/}" ]] || fail 'Loop has additional/unrecognized users.'
    holders=$(find "/sys/class/block/${real_mapper##*/}/holders" -mindepth 1 -maxdepth 1 -printf '%f\n')
    [[ -z $holders ]] || fail 'Mapper has another block-device user; stop.'
    # Enumerate mounts successfully, rather than confusing a query error with no match.
    mapper_dev=$(<"/sys/class/block/${real_mapper##*/}/dev")
    [[ $mapper_dev =~ ^[0-9]+:[0-9]+$ ]] || fail 'Cannot identify mapper major/minor.'
    mounted_devices=$(findmnt -rn -o MAJ:MIN)
    [[ -n $mounted_devices ]] || fail 'Cannot inspect mounted devices.'
    while read -r mounted_dev; do
        [[ $mounted_dev != "$mapper_dev" ]] || fail 'Mapping is mounted; do not treat it as swap.'
    done <<< "$mounted_devices"
}
active_rows() { swapon --show=NAME,SIZE,USED --bytes --noheadings --raw; }
verify_active() {
    check_legacy; check_backing; read_owner; check_loop; check_mapper
    rows=$(active_rows)
    count=0
    while read -r active size used; do
        [[ -n $active ]] || continue
        [[ $(readlink -f "$active") == "$real_mapper" ]] || fail 'Other/unencrypted swap is active; preflight must not pass.'
        [[ $size -ge 1072693248 && $size -le $bytes && $used -le $size ]] || fail 'Unexpected usable swap size.'
        swap_size=$size; swap_used=$used
        count=$((count + 1))
    done <<< "$rows"
    [[ $count -eq 1 ]] || fail 'Exactly one owned encrypted swap device must be active.'
    printf 'Verified encrypted swap: mapper=%s loop=%s cipher=aes-xts-plain64 key_bits=512 usable_bytes=%s used_bytes=%s. No key displayed.\n' "$mapper" "$loop" "$swap_size" "$swap_used"
}
prepare() {
    check_legacy
    source_file=$(readlink -f "${BASH_SOURCE[0]}")
    source_unit="$(dirname "$source_file")/ape10-encrypted-swap.service"
    [[ -f $source_unit && ! -L $source_unit ]] || fail 'Transfer the reviewed systemd unit next to this script.'
    for target in "$helper" "$unit"; do [[ ! -L $target ]] || fail 'Refusing symlinked installation targets.'; done
    [[ ! -e $helper ]] || cmp -s "$source_file" "$helper" || fail 'An installed helper differs; do not overwrite automatically.'
    [[ ! -e $unit ]] || cmp -s "$source_unit" "$unit" || fail 'An existing unit differs; review instead of replacing.'
    filesystem=$(findmnt -n -o FSTYPE --target /var/lib)
    [[ $filesystem == xfs || $filesystem == ext4 ]] || fail 'Only XFS/ext4 are supported by this procedure.'
    if [[ ! -e $store ]]; then install -d -m 0700 -o root -g root "$store"; fi
    [[ ! -L $store && -d $store && $(stat -c '%u:%g:%a' "$store") == 0:0:700 ]] || fail 'Unsafe backing directory.'
    if [[ ! -e $backing && ! -L $backing && ! -e $identity && ! -L $identity ]]; then
        entries=$(ls -A "$store")
        [[ -z $entries ]] || fail 'Unknown files in backing directory; stop.'
        free_kib=$(df -Pk "$store" | awk 'NR==2 {print $4}')
        [[ $free_kib -ge 3145728 ]] || fail 'Need 3 GiB free before allocating 1 GiB; no resize/cleanup performed.'
        (set -o noclobber; : > "$backing")
        chmod 0600 "$backing"; chown root:root "$backing"
        dd if=/dev/zero of="$backing" bs=1M count=1024 conv=notrunc,fsync oflag=nofollow status=progress
        fs_uuid=$(findmnt -n -o UUID --target "$store")
        [[ -n $fs_uuid ]] || fail 'Filesystem identity unavailable; preserve partial state for review.'
        (set -o noclobber; printf 'ape10-encrypted-v1 %s %s\n' "$fs_uuid" "$(stat -c '%i:%s' "$backing")" > "$identity")
        chmod 0600 "$identity"; chown root:root "$identity"
    fi
    check_backing
    install -d -m 0755 -o root -g root /usr/local/libexec
    if [[ ! -e $helper ]]; then install -m 0755 -o root -g root "$source_file" "$helper"; fi
    if [[ ! -e $unit ]]; then install -m 0644 -o root -g root "$source_unit" "$unit"; fi
    [[ $(stat -c '%u:%g:%a' "$helper") == 0:0:755 && $(stat -c '%u:%g:%a' "$unit") == 0:0:644 ]] || fail 'Unsafe installed helper/unit permissions.'
    # Release our lifecycle lock before systemd invokes this same helper.
    flock -u 9
    systemctl daemon-reload
    systemctl enable --now ape10-encrypted-swap.service
    "$helper" verify
}
activate() {
    check_legacy; check_backing
    [[ $(findmnt -n -o FSTYPE --target /run) == tmpfs ]] || fail 'Runtime ownership state must be on tmpfs.'
    if [[ -e $record || -L $record ]]; then
        verify_active
        echo 'Already active and owned; key and swap header were not regenerated.'
        return
    fi
    [[ ! -e $mapper && ! -L $mapper ]] || fail 'Mapper name already exists without our owner record; never adopt it.'
    rows=$(active_rows)
    [[ -z $rows ]] || fail 'Other swap is active; review without disabling it.'
    associated=$(losetup --associated "$backing" --noheadings --output NAME)
    [[ -z $associated ]] || fail 'Backing already has an unrecorded loop; inspect before cleanup.'
    modprobe loop
    modprobe dm_crypt
    [[ -c /dev/mapper/control && -c /dev/loop-control ]] || fail 'Kernel mapper/loop control unavailable.'
    [[ ! -L $runtime ]] || fail 'Unsafe runtime directory.'
    install -d -m 0700 -o root -g root "$runtime"
    loop=$(losetup --find --show --nooverlap --offset 0 --sizelimit "$bytes" "$backing")
    [[ $loop =~ ^/dev/loop[0-9]+$ ]] || fail 'Unexpected loop result; no device formatted.'
    (set -o noclobber; printf 'ape10-encrypted-v1\n%s\n%s\n' "$(</proc/sys/kernel/random/boot_id)" "$loop" > "$record")
    chmod 0600 "$record"; chown root:root "$record"
    check_loop
    # PLAIN has no disk key/header. Read exactly 64 random bytes directly into cryptsetup.
    # /dev/random waits for kernel RNG initialization; systemd bounds activation time.
    cryptsetup open --type plain --cipher aes-xts-plain64 --key-size 512 --hash plain \
        --key-file /dev/random --keyfile-size 64 --offset 0 --sector-size 512 "$loop" "$name"
    check_mapper
    # The backing file, loop, root disk and partitions are NEVER mkswap targets.
    mkswap -L ape10-crypt-swap "$mapper"
    swapon "$mapper"
    verify_active
}
deactivate() {
    check_backing
    # Refuse to take away swap while the app might need it. No service is stopped here.
    if systemctl is-active --quiet docker.service; then
        apps=$(docker ps -q --filter label=com.docker.compose.project=ape10-petclinic --filter label=com.docker.compose.service=app) || fail 'Cannot establish app state.'
        [[ -z $apps ]] || fail 'Stop only the app via recover-startup.sh before deactivating swap.'
    else
        # A stopped daemon can leave live-restore containers. Do not guess.
        rows=$(active_rows)
        [[ -z $rows ]] || fail 'Docker is unavailable while swap is active; review before deactivation.'
    fi
    if [[ ! -e $record && ! -L $record ]]; then
        [[ ! -e $mapper && ! -L $mapper ]] || fail 'Unowned mapper exists; never close it.'
        associated=$(losetup --associated "$backing" --noheadings --output NAME)
        [[ -z $associated ]] || fail 'Unrecorded loop exists; manual identity/holder review required.'
        echo 'Already inactive. Backing file and boot configuration kept.'; return
    fi
    read_owner; check_loop
    if [[ -e $mapper || -L $mapper ]]; then
        check_mapper
        used=0; own_active=false
        rows=$(active_rows)
        while read -r active size value; do
            [[ -n $active ]] || continue
            if [[ $(readlink -f "$active") == "$real_mapper" ]]; then own_active=true; used=$value; fi
        done <<< "$rows"
        if $own_active; then
            available=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
            [[ $((available * 1024)) -ge $((used + 268435456)) ]] || fail 'Not enough RAM to page swap in plus 256 MiB safety margin. Leave encryption/mapping active.'
            # This can incur I/O; no force, no other swap/device/service is touched.
            swapoff "$mapper"
        fi
        cryptsetup close "$name"
    fi
    holders=$(find "/sys/class/block/${loop##*/}/holders" -mindepth 1 -maxdepth 1 -printf '%f\n')
    [[ -z $holders ]] || fail 'Loop still has holders; not detached.'
    losetup --detach "$loop"
    rm -f -- "$record"
    echo 'Owned encrypted swap deactivated, mapper closed and owned loop detached. No files, secrets, certificates or database data deleted.'
}
case $action in
    prepare) prepare ;;
    activate) activate ;;
    verify) verify_active ;;
    deactivate) deactivate ;;
esac
