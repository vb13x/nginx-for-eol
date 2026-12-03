#!/bin/bash
# Sign an already built repo (dist/repo, dist/repo-debian or an unpacked nginx-repo/ / nginx-debian-repo/)
# with your own GPG key, so clients can drop [trusted=yes]. Signs every dists/<codename>/Release.
# Usage: scripts/sign-repo.sh <gpg-key-id> <repo-dir>
# The signing itself is `mkrepo-debian.sh <codename> sign` (InRelease + Release.gpg, SHA256, public key -> key.gpg).
# Client setup: see README.md, "Підпис репозиторію".
set -euo pipefail
KEY=$1; DIR=$2; S=$(cd "$(dirname "$0")" && pwd)
for r in "$DIR"/dists/*/Release; do c=$(basename "$(dirname "$r")")
  bash "$S/debian/mkrepo-debian.sh" "$c" sign --sign-key "$KEY" --repo "$DIR"; done
