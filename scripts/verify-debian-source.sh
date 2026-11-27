#!/bin/bash
# Verify the Debian packaging tarball through Debian's signed archive metadata:
# InRelease (signed by the Debian archive key) -> main/source/Sources.xz -> sha256 of the tarball.
# Runs on the host; the signature check uses gpgv + the Debian keyring inside the pinned buster image (offline).
# Args: <tarball> <buster image ref>
set -euo pipefail
F=$(readlink -f "$1"); IMG=$2; B=$(basename "$F"); BASE=https://archive.debian.org/debian/dists/bullseye
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
curl -fsS -o "$T/InRelease" "$BASE/InRelease"; curl -fsS -o "$T/Sources.xz" "$BASE/main/source/Sources.xz"
docker run --rm --network none -v "$T":/v debian/eol@${IMG#*@} bash -c \
  'cd /v && gpgv --keyring /usr/share/keyrings/debian-archive-keyring.gpg --output - InRelease > Release' 2> "$T/gpgv.log" \
  || { cat "$T/gpgv.log"; echo "BAD InRelease signature"; exit 1; }
grep -m1 "Good signature" "$T/gpgv.log"
want=$(awk '/^SHA256:/{f=1;next} /^[A-Za-z]/{f=0} f && $3=="main/source/Sources.xz"{print $1}' "$T/Release")
echo "$want  $T/Sources.xz" | sha256sum -c --quiet
exp=$(xz -dc "$T/Sources.xz" | awk -v f="$B" '$3==f && length($1)==64 {print $1}' | head -1)
[ -n "$exp" ] || { echo "$B is not listed in the signed Sources index"; exit 1; }
echo "$exp  $F" | sha256sum -c
