#!/usr/bin/env bash
# MANUAL AL2023 step. Creates only /swapfile-ape10; never reformats existing data.
set -euo pipefail
umask 077
fail() { echo "$*" >&2; exit 1; }
[[ $(id -u) -eq 0 ]] || fail 'Run with sudo bash prepare-swap.sh.'
[[ $(uname -m) == x86_64 ]] || fail 'Requires x86_64.'
source /etc/os-release
[[ $ID == amzn && $VERSION_ID == 2023 ]] || fail 'Requires Amazon Linux 2023.'
for cmd in flock findmnt swapon mkswap blkid dd stat sha256sum awk df; do command -v "$cmd" >/dev/null; done
swap=/swapfile-ape10
fstab=/etc/fstab
bytes=1073741824
[[ -f $fstab && ! -L $fstab && $(stat -c '%u' "$fstab") == 0 ]] || fail 'Unexpected fstab ownership/type; review.'
[[ ! -L $swap ]] || fail 'Refusing a symlink at the swap path.'
exec 9>/run/lock/ape10-swap.lock
flock -n 9 || fail 'Another swap preparation is running.'
filesystem=$(findmnt -n -o FSTYPE --target /)
[[ $filesystem == xfs || $filesystem == ext4 ]] || fail 'Only ext4/xfs supported by this procedure.'
findmnt --verify --tab-file "$fstab" >/dev/null || fail 'Existing fstab needs review; no automatic repair.'
count=$(awk -v p="$swap" '$0 !~ /^[[:space:]]*#/ && $1==p {n++} END {print n+0}' "$fstab")
[[ $count -le 1 ]] || fail 'Duplicate existing fstab entries; do not remove them automatically.'
if [[ $count -eq 1 ]]; then
    awk -v p="$swap" '$0 !~ /^[[:space:]]*#/ && $1==p {if ($3!="swap" || $4 ~ /(^|,)noauto(,|$)/) exit 1}' "$fstab" || fail 'Conflicting/nonpersistent fstab entry; review.'
fi
if awk '$0 !~ /^[[:space:]]*#/ && $1=="LABEL=ape10-swap" {found=1} END {exit !found}' "$fstab"; then
    fail 'fstab uses a label alias for this swap; review instead of adding another entry.'
fi
active=$(swapon --show=NAME --noheadings --raw)
while IFS= read -r name; do
    [[ -z $name || $name == "$swap" ]] || fail 'Other active swap exists; review it without modifying or duplicating it.'
done <<< "$active"
if [[ -e $swap ]]; then
    [[ -f $swap && $(stat -c '%u:%g:%a:%h' "$swap") == 0:0:600:1 ]] || fail 'Existing swap path has unexpected ownership, mode, hardlinks or type; not overwritten.'
    [[ $(stat -c '%s' "$swap") -eq $bytes ]] || fail 'Existing file is not exactly 1 GiB; not overwritten.'
    [[ $(blkid -p -s TYPE -o value "$swap") == swap && $(blkid -p -s LABEL -o value "$swap") == ape10-swap ]] || fail 'Existing file is not our recognized swap; not formatted.'
    allocated=$(stat -c '%b' "$swap")
    [[ $((allocated * 512)) -ge $bytes ]] || fail 'Sparse/partially allocated file; not activated.'
else
    free_kib=$(df -Pk / | awk 'NR==2 {print $4}')
    [[ $free_kib -ge 3145728 ]] || fail 'Need 3 GiB free: 1 GiB swap plus 2 GiB remaining headroom.'
    (set -o noclobber; : > "$swap")
    chmod 0600 "$swap"
    chown root:root "$swap"
    # Fully allocate; do not rely on sparse truncate or filesystem-dependent fallocate.
    dd if=/dev/zero of="$swap" bs=1M count=1024 conv=notrunc,fsync oflag=nofollow status=progress
    mkswap -L ape10-swap "$swap"
fi
uuid=$(blkid -p -s UUID -o value "$swap")
if awk -v u="UUID=$uuid" '$0 !~ /^[[:space:]]*#/ && $1==u {found=1} END {exit !found}' "$fstab"; then
    fail 'fstab already references this swap UUID; review without adding a duplicate.'
fi
if ! grep -Fxq "$swap" <<< "$active"; then swapon "$swap"; fi
swapon --show=NAME --noheadings --raw | grep -Fxq "$swap" || fail 'Swap is not active.'
if [[ $count -eq 0 ]]; then
    before=$(sha256sum "$fstab"); before=${before%% *}
    candidate=$(mktemp /etc/.fstab.ape10.XXXXXX)
    cleanup() { if [[ -n ${candidate:-} && -f $candidate ]]; then rm -f -- "$candidate"; fi; }
    trap cleanup EXIT
    cp --preserve=mode,ownership "$fstab" "$candidate"
    printf '\n%s none swap sw,nofail 0 0\n' "$swap" >> "$candidate"
    findmnt --verify --tab-file "$candidate" >/dev/null || fail 'Candidate fstab invalid; original unchanged.'
    current=$(sha256sum "$fstab"); current=${current%% *}
    [[ $current == "$before" ]] || fail 'fstab changed concurrently; original not replaced.'
    backup="/etc/fstab.ape10-before-$(date -u +%Y%m%dT%H%M%SZ)-$$"
    [[ ! -e $backup ]] || fail 'Backup path exists; stop.'
    cp --preserve=mode,ownership "$fstab" "$backup"
    mv -T "$candidate" "$fstab"
    candidate=''
    if command -v restorecon >/dev/null; then restorecon "$fstab"; fi
    systemctl daemon-reload
fi
swapon --show
free -m
echo '1 GiB swap file active, root:root 0600, persistent once in fstab. Existing swap file was not reformatted. Kernel swappiness and infrastructure sizes were not changed.'
