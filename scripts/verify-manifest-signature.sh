#!/usr/bin/env bash
# Verify detached release facts under only the checked-in public key, no key retrieval.
set -euo pipefail
[[ $# = 3 && -f $1 && -f $2 && -f $3 ]] || exit 2
manifest=$1; sig=$2; key=$3
work=$(mktemp -d); export GNUPGHOME="$work/gnupg"; install -d -m 700 "$GNUPGHOME"
trap 'gpgconf --kill all >/dev/null 2>&1 || true; rm -rf -- "$work"' EXIT
expected=$(jq -er .signing.fingerprint "$manifest")
[[ "$expected" =~ ^[0-9A-F]{40}$ ]] || exit 1
actual=$(gpg --no-options --batch --with-colons --show-keys "$key" | awk -F: '$1=="pub"{p=1;next} $1=="fpr"&&p{print $10;p=0}')
[[ "$actual" = "$expected" ]] || exit 1
gpg --no-options --batch --quiet --import "$key"
status=$(gpg --no-options --batch --no-auto-key-retrieve --auto-key-locate clear --status-fd 1 --verify "$sig" "$manifest")
if grep -Eq '^\[GNUPG:\] (REVKEYSIG|EXPKEYSIG|EXPSIG|KEYEXPIRED|SIGEXPIRED|KEYREVOKED|ERRSIG|BADSIG|NO_PUBKEY|NODATA|FAILURE)( |$)' <<< "$status"; then exit 1; fi
awk -v expected="$expected" -v now="$(date +%s)" '$2=="GOODSIG"{good++} $2=="VALIDSIG"{n++;if($12==expected&&$5<=now+300&&($6==0||$6>now))valid++} END{exit !(good==1&&n==1&&valid==1)}' <<< "$status"
