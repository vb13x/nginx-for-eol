#!/bin/bash
# Verify nginx-<ver>.tar.gz against its .asc with the nginx.org signing keys stored in keys/
# (KEYS=keys-openssl: OpenSSL tarball against the OpenSSL release key).
# Only signatures by one of the fingerprints in $K/fingerprints.txt are accepted.
set -euo pipefail
cd "$(dirname "$0")"; F=$1; SIG=${2:-$1.asc}; K=${KEYS:-keys}
G=$(mktemp -d); trap 'rm -rf "$G"' EXIT
gpg -q --homedir "$G" --import $K/*.key 2>/dev/null
gpg -q --homedir "$G" --export > "$G/kr.gpg"
gpgv --keyring "$G/kr.gpg" --status-fd 3 "$SIG" "$F" 3> "$G/status" 2> "$G/log" || { cat "$G/log"; echo "BAD signature on $F"; exit 1; }
fpr=$(awk '$2=="VALIDSIG"{print $NF}' "$G/status")
grep -qx "$fpr" $K/fingerprints.txt || { echo "signed by unexpected key $fpr"; exit 1; }
echo "$F: good signature, primary key $fpr ($(grep -m1 'Good signature' "$G/log" | sed 's/.*from //'))"
