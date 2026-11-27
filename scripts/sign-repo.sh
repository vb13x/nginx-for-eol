#!/bin/bash
# Sign a repo built by build-all.sh with your own GPG key, so clients can drop [trusted=yes].
# Usage: scripts/sign-repo.sh <gpg-key-id> <repo-dir>    (e.g. dist/repo or an unpacked nginx-repo/)
# Then on servers: put the exported public key in /usr/share/keyrings/nginx-local.gpg and use
#   deb [signed-by=/usr/share/keyrings/nginx-local.gpg] file:/opt/nginx-repo buster main deps
# (jessie's apt has no signed-by: add the key with `apt-key add` instead).
set -euo pipefail
KEY=$1; DIR=$2
for r in "$DIR"/dists/*/Release; do d=$(dirname "$r")
  gpg --batch --yes --local-user "$KEY" --clearsign -o "$d/InRelease" "$r"
  gpg --batch --yes --local-user "$KEY" -abs -o "$d/Release.gpg" "$r"
  echo "signed $d"
done
gpg --export "$KEY" > "$DIR/nginx-local.gpg"; echo "public key: $DIR/nginx-local.gpg"
