#!/bin/bash
# Debian-scheme apt repo.
#
# In a fresh debian/eol:<codename> container (/out = built .debs, /repo = repo dir):
#   mkrepo-debian.sh <codename> fetch     copy our .debs to pool/<codename>/main, download deps to .../deps
#   mkrepo-debian.sh <codename> index     write Packages(.gz) and dists/<codename>/Release (unsigned)
#
# Optional, on the host (where your GPG key lives):
#   mkrepo-debian.sh <codename> sign --sign-key KEYID [--repo DIR]      (or SIGN_KEY=KEYID REPO=DIR)
#   -> dists/<codename>/InRelease (gpg --clearsign) and dists/<codename>/Release.gpg (gpg -abs),
#      SHA256 digests, plus the PUBLIC key exported to <repo>/key.gpg for clients.
#   The key must already be in your keyring (~/.gnupg or $GNUPGHOME). This script never creates,
#   copies or exports a private key; gpg/gpg-agent asks for the passphrase as usual.
#   GPG="sudo -u you gpg" runs gpg as another user (build-all.sh does this under sudo); all files are
#   written by this shell via stdin/stdout, so the repo dir may stay root-owned.
#   Debian 8's gpgv 1.4 only verifies RSA/DSA signatures: use an RSA key (e.g. rsa4096) for jessie.
# Without --sign-key / SIGN_KEY nothing changes: the repo stays unsigned ([trusted=yes] on clients).
set -e; export DEBIAN_FRONTEND=noninteractive
C=$1; STEP=$2; shift 2 || { echo "usage: $0 <codename> fetch|index|sign [--sign-key KEYID] [--repo DIR]" >&2; exit 2; }
while [ $# -gt 0 ]; do case $1 in
  --sign-key) SIGN_KEY=$2; shift 2 ;; --sign-key=*) SIGN_KEY=${1#*=}; shift ;;
  --repo) REPO=$2; shift 2 ;; --repo=*) REPO=${1#*=}; shift ;;
  *) echo "unknown option $1" >&2; exit 2 ;; esac; done
case $C in jessie) DN=8;; stretch) DN=9;; buster) DN=10;; bullseye) DN=11;; *) echo "unknown codename $C" >&2; exit 2;; esac
SEC=$C/updates; [ $DN -ge 11 ] && SEC=$C-security   # security suite name changed in bullseye

sign() {
  local R=${REPO:-.} G=${GPG:-gpg} d rel
  d=$R/dists/$C; rel=$d/Release
  [ -n "$SIGN_KEY" ] || { echo "sign: no key given (--sign-key KEYID or SIGN_KEY=KEYID)" >&2; exit 2; }
  [ -f "$rel" ] || { echo "sign: $rel not found (run index first, or pass --repo DIR)" >&2; exit 1; }
  $G --list-secret-keys --with-colons "$SIGN_KEY" > /tmp/mkrepo-key.$$ 2>/dev/null \
    || { echo "sign: no secret key '$SIGN_KEY' in the keyring used by '$G' (${GNUPGHOME:-~/.gnupg})" >&2; exit 1; }
  # usable signing (sub)keys: field 2 validity (not e/r), field 4 algo, field 12 capabilities
  local algos; algos=$(awk -F: '($1=="sec"||$1=="ssb") && $2!~/[er]/ && $12~/s/ {print $4}' /tmp/mkrepo-key.$$ | sort -u)
  rm -f /tmp/mkrepo-key.$$
  [ -n "$algos" ] || { echo "sign: key '$SIGN_KEY' has no usable signing key" >&2; exit 1; }
  if [ $C = jessie ] && echo "$algos" | grep -qvxE '1|17'; then
    echo "sign: key '$SIGN_KEY' signs with algo $(echo $algos) (not RSA/DSA); jessie's gpgv 1.4 cannot verify it. Use an RSA key." >&2; exit 1; fi
  rm -f "$d/InRelease" "$d/Release.gpg"
  $G --yes --local-user "$SIGN_KEY" --digest-algo SHA256 --clearsign < "$rel" > "$d/InRelease.tmp"
  $G --yes --local-user "$SIGN_KEY" --digest-algo SHA256 -abs < "$rel" > "$d/Release.gpg.tmp"
  $G --export --export-options export-minimal "$SIGN_KEY" > "$R/key.gpg.tmp"
  # check both signatures against the exported public key only, like apt will
  local kr; kr=$(mktemp); cp "$R/key.gpg.tmp" "$kr"
  gpgv --keyring "$kr" "$d/InRelease.tmp" 2>/dev/null && gpgv --keyring "$kr" "$d/Release.gpg.tmp" "$rel" 2>/dev/null \
    || { rm -f "$kr" "$d"/*.tmp "$R/key.gpg.tmp"; echo "sign: signature check failed" >&2; exit 1; }
  rm -f "$kr"
  mv "$d/InRelease.tmp" "$d/InRelease"; mv "$d/Release.gpg.tmp" "$d/Release.gpg"; mv "$R/key.gpg.tmp" "$R/key.gpg"
  chmod 644 "$d/InRelease" "$d/Release.gpg" "$R/key.gpg"
  echo "$C: signed with $SIGN_KEY ($($G --with-colons --fingerprint "$SIGN_KEY" | awk -F: '$1=="fpr"{print $10; exit}')), public key: $R/key.gpg"
}
if [ "$STEP" = sign ]; then sign; exit 0; fi
if [ -n "$SIGN_KEY" ]; then echo "--sign-key is used with the 'sign' step on the host, after 'index'" >&2; exit 2; fi

printf 'deb http://127.0.0.1:8080/debian %s main\ndeb http://127.0.0.1:8080/debian-security %s main\n' $C $SEC > /etc/apt/sources.list
if [ $C = jessie ]; then echo "deb http://127.0.0.1:8080/debian jessie-backports main" >> /etc/apt/sources.list; fi
rm -f /etc/apt/sources.list.d/*; echo 'Acquire::Check-Valid-Until "false";' > /etc/apt/apt.conf.d/99archive
POOL=/repo/pool/$C
if [ "$STEP" = fetch ]; then
  rm -rf $POOL /repo/dists/$C; mkdir -p $POOL/main $POOL/deps
  cp /out/*~deb${DN}u1_*.deb $POOL/main/
  OURS=$(for f in $POOL/main/*.deb; do dpkg-deb -f $f Package; done | sort -u)
  apt-get update -qq >/dev/null
  NAMES=$(for f in $POOL/main/*.deb; do dpkg-deb -f $f Depends; echo ,; dpkg-deb -f $f Recommends; echo ,; done | tr ',' '\n' | sed 's/([^)]*)//; s/|.*//; s/ //g' | grep . | sort -u | grep -vxF "$OURS" | grep -v '^nginx-abi-' | grep -vx 'nginx')
  apt-get install -y -qq --no-install-recommends --download-only $NAMES >/dev/null
  cp /var/cache/apt/archives/*.deb $POOL/deps/
elif [ "$STEP" = index ]; then
  apt-get update -qq >/dev/null; apt-get install -y -qq --no-install-recommends dpkg-dev apt-utils >/dev/null 2>&1
  cd /repo
  for comp in main deps; do d=dists/$C/$comp/binary-amd64; mkdir -p $d
    dpkg-scanpackages -m pool/$C/$comp /dev/null > $d/Packages 2>/dev/null; gzip -9nf -k $d/Packages; done
  # a new Release invalidates old signatures: drop them (re-run 'sign' to sign again)
  rm -f dists/$C/InRelease dists/$C/Release.gpg
  apt-ftparchive -o APT::FTPArchive::Release::Origin=nginx-debian-local -o APT::FTPArchive::Release::Label=nginx-debian-local \
    -o APT::FTPArchive::Release::Suite=$C -o APT::FTPArchive::Release::Codename=$C \
    -o APT::FTPArchive::Release::Architectures=amd64 -o "APT::FTPArchive::Release::Components=main deps" \
    release dists/$C > /tmp/Release && mv /tmp/Release dists/$C/Release
  echo "$C: main=$(ls pool/$C/main | wc -l) deps=$(ls pool/$C/deps | wc -l) ($(du -sh pool/$C/deps | cut -f1))"
else echo "unknown step $STEP (fetch|index|sign)" >&2; exit 2; fi
