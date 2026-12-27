#!/usr/bin/env bash
# Publish only Pentad's public release files and public Git refs to SourceForge.
set -euo pipefail
mode=${1:-}
[[ "$mode" == files || "$mode" == code ]] || { echo 'Usage: sourceforge-sync.sh files ISO | code' >&2; exit 2; }
[[ -n ${SOURCEFORGE_SSH_KEY:-} ]] || { echo 'SourceForge SSH key is not configured' >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
chmod 700 "$work"
printf '%s\n' "$SOURCEFORGE_SSH_KEY" > "$work/key"
chmod 600 "$work/key"
unset SOURCEFORGE_SSH_KEY
# Pin the published ED25519 fingerprints, not an unverified ssh-keyscan response.
# https://sourceforge.net/p/forge/documentation/SSH%20Key%20Fingerprints/
if [[ "$mode" == files ]]; then
    host=frs.sourceforge.net
    fingerprint=SHA256:209BDmH3jsRyO9UeGPPgLWPSegKmYCBIya0nR/AWWCY
else
    host=git.code.sf.net
    fingerprint=SHA256:vDwNztsrZFViJXWpUTSKGo8cF6n79iKAURNiK68n/yE
fi
for attempt in 1 2 3; do
    if ssh-keyscan -T 15 -t ed25519 "$host" > "$work/known_hosts" 2>/dev/null && [[ -s "$work/known_hosts" ]]; then break; fi
    sleep 5
done
[[ -s "$work/known_hosts" ]] || { echo "No SSH host key for $host" >&2; exit 1; }
actual=$(ssh-keygen -lf "$work/known_hosts" | awk '{print $2}' | sort -u)
[[ "$actual" == "$fingerprint" ]] || { echo "SourceForge host key mismatch for $host" >&2; exit 1; }
# Use a private key only for this step, never a global SSH agent or trust-on-first-use.
ssh_command="ssh -F /dev/null -i $work/key -o GlobalKnownHostsFile=/dev/null -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$work/known_hosts -o HostKeyAlgorithms=ssh-ed25519 -o ConnectTimeout=20"
if [[ "$mode" == files ]]; then
    iso=${2:?ISO path is required}
    name=$(basename -- "$iso")
    [[ "$name" =~ ^pentad-live-[0-9]+\.[0-9]+\.[0-9]+\.iso$ && -f "$iso" && -f "$iso.sha256" ]] || { echo 'Expected a versioned release ISO and checksum' >&2; exit 1; }
    # Strictly parse just this filename. Do not follow paths supplied by a checksum file.
    expected=$(awk -v name="$name" 'NR==1 && NF==2 && $2==name && length($1)==64 && $1 ~ /^[0-9a-f]+$/ {hash=$1} END {if (NR==1) print hash}' "$iso.sha256")
    [[ "$expected" =~ ^[0-9a-f]{64}$ ]] || { echo 'Invalid ISO checksum file' >&2; exit 1; }
    actual=$(sha256sum -- "$iso" | cut -d ' ' -f1)
    [[ "$expected" == "$actual" ]] || { echo 'ISO checksum mismatch' >&2; exit 1; }
    [[ $(stat -c %s -- "$iso") -lt 10000000000 ]] || { echo 'ISO exceeds SourceForge file limit' >&2; exit 1; }
    remote=maxxxbond@frs.sourceforge.net:/home/frs/project/pentad/
    # Temporary files stay hidden until complete. Publish the checksum after the ISO.
    for file in "$iso" "$iso.sha256"; do
        for attempt in 1 2 3; do
            if rsync --checksum --partial-dir=.pentad-rsync-partial --timeout=120 -e "$ssh_command" -- "$file" "$remote"; then break; fi
            [[ "$attempt" != 3 ]] || exit 1
            sleep 15
        done
    done
    echo "SourceForge transfer complete: https://sourceforge.net/projects/pentad/files/$name/download"
else
    # Mirror main and tags only, without force-pushing or deleting remote refs.
    # The historic dev channel resolves to main on GitHub as well.
    git fetch --no-tags origin refs/heads/main:refs/remotes/origin/main
    git fetch --tags origin
    GIT_SSH_COMMAND="$ssh_command" git push --atomic --tags ssh://maxxxbond@git.code.sf.net/p/pentad/code refs/remotes/origin/main:refs/heads/main
fi
