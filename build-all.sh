#!/bin/bash
# Rebuild everything with Docker: ./build-all.sh [--sign-key KEYID] [org|single|lite|debian ...]   (default: all)
# TLS 1.3 variants for jessie/stretch (OpenSSL $OSSL built in, not part of the default):
#   ./build-all.sh single-tls13 debian-tls13
# The debian target covers jessie, stretch, buster and bullseye; org/single/lite cover jessie..buster.
# Output: ./dist/. Needs Docker and HTTPS access to nginx.org and archive.debian.org.
# --sign-key KEYID (or SIGN_KEY=KEYID): sign the apt repos (org, debian, debian-tls13) with a key from your own keyring;
#   adds dists/<c>/InRelease + Release.gpg and the public key key.gpg to each repo tarball. Without it the
#   repos are unsigned, as before. Under sudo, gpg runs as $SUDO_USER if root's keyring lacks the key.
#
# Supply chain / isolation:
#  - nginx tarball: GPG signature checked against keys/ (pinned fingerprints) + pinned sha256
#  - Debian packaging tarball: checked through Debian's signed InRelease -> Sources.xz + pinned sha256
#  - base images pinned by digest (scripts/images.lock)
#  - build deps installed by apt with signature checks (any GPG warning aborts)
#  - compilation runs with --network none, as uid 1000, read-only rootfs and read-only sources,
#    all capabilities dropped, no-new-privileges
#  - SOURCE_DATE_EPOCH = nginx release date from CHANGES; tarballs are written deterministically
set -euo pipefail
cd "$(dirname "$0")"; ROOT=$PWD; S=$ROOT/scripts; DIST=$ROOT/dist; NV=1.30.8
DEBSRC=nginx_1.18.0-6.1+deb11u3.debian.tar.xz; OSSL=3.5.10
RELEASES="jessie stretch buster"; DEBIAN_RELEASES=${DEBIAN_RELEASES:-"$RELEASES bullseye"}; SIGN_KEY=${SIGN_KEY:-}; ARGS=()
while [ $# -gt 0 ]; do case $1 in --sign-key) SIGN_KEY=$2; shift 2 ;; --sign-key=*) SIGN_KEY=${1#*=}; shift ;; *) ARGS+=("$1"); shift ;; esac; done
TARGETS="${ARGS[*]:-org single lite debian}"
# check the signing key now, not after an hour of building
if [ -n "$SIGN_KEY" ]; then export SIGN_KEY GPG=${GPG:-gpg}
  if ! $GPG --list-secret-keys "$SIGN_KEY" >/dev/null 2>&1 && [ -n "${SUDO_USER:-}" ]; then GPG="sudo -u $SUDO_USER -H gpg"; fi
  $GPG --list-secret-keys "$SIGN_KEY" >/dev/null 2>&1 || { echo "signing key $SIGN_KEY not found (gpg --list-secret-keys)" >&2; exit 1; }
  echo "repos will be signed with $SIGN_KEY"; fi
img() { awk -v c=$1 '$1==c{print $2}' $S/images.lock; }
mkdir -p $DIST

# ---- sources ----
[ -f $S/nginx-$NV.tar.gz ] || curl -fsSL -o $S/nginx-$NV.tar.gz https://nginx.org/download/nginx-$NV.tar.gz
[ -f $S/debian/$DEBSRC ] || curl -fsSL -o $S/debian/$DEBSRC https://archive.debian.org/debian/pool/main/n/nginx/$DEBSRC
(cd $S && grep -v ' openssl-' sources.sha256 | sha256sum -c -)
$S/verify-nginx.sh nginx-$NV.tar.gz
case " $TARGETS " in *-tls13\ *)
  for f in openssl-$OSSL.tar.gz openssl-$OSSL.tar.gz.asc; do [ -f $S/$f ] || curl -fsSL -o $S/$f https://github.com/openssl/openssl/releases/download/openssl-$OSSL/$f; done
  (cd $S && grep " openssl-$OSSL.tar.gz\$" sources.sha256 | sha256sum -c -)
  KEYS=keys-openssl $S/verify-nginx.sh openssl-$OSSL.tar.gz ;;
esac
for c in $DEBIAN_RELEASES; do docker pull -q "$(img $c)" >/dev/null; done
$S/verify-debian-source.sh $S/debian/$DEBSRC "$(img buster)"
rm -rf $S/debian/debian; tar xJf $S/debian/$DEBSRC -C $S/debian
export SOURCE_DATE_EPOCH=$(date -u -d "$(tar xzOf $S/nginx-$NV.tar.gz nginx-$NV/CHANGES | grep -m1 "Changes with" | sed 's/.* \([0-9]\+ [A-Za-z]\+ [0-9]\+\)$/\1/')" +%s)
echo "SOURCE_DATE_EPOCH=$SOURCE_DATE_EPOCH ($(date -u -d @$SOURCE_DATE_EPOCH +%F))"

# apt in old releases speaks plain HTTP only; relay http://127.0.0.1:8080 -> https://archive.debian.org
# (apt still verifies the archive's GPG signatures, so the relay cannot alter packages unnoticed)
if ! curl -fs -o /dev/null http://127.0.0.1:8080/debian/dists/buster/Release; then
  (setsid nohup python3 $S/proxy.py > $DIST/proxy.log 2>&1 < /dev/null &); sleep 2; fi

# ---- one build: deps (root, network) -> committed builder image -> build (offline, non-root) ----
# EXTRA_ENV: extra "-e VAR=value" options for both phases (used by the -tls13 targets)
build_one() { local c=$1 t=$2 script=$3 out=$4 name=nginx-for-eol-$2-$1
  mkdir -p $out; chown 1000:1000 $out
  docker rm -f $name >/dev/null 2>&1 || true
  docker run --name $name --network host -e PHASE=deps ${EXTRA_ENV:-} -v $S:/src:ro "$(img $c)" bash /src/$script $c
  docker commit $name nginx-for-eol-builder:$t-$c >/dev/null; docker rm $name >/dev/null
  docker run --rm --network none --user 1000:1000 --cap-drop ALL --security-opt no-new-privileges \
    --read-only --tmpfs /tmp:rw,exec,size=6g -e HOME=/tmp -e PHASE=build -e SOURCE_DATE_EPOCH ${EXTRA_ENV:-} \
    -v $S:/src:ro -v $out:/out nginx-for-eol-builder:$t-$c bash /src/$script $c; }
# run the releases in parallel and fail if any of them fails
parallel_builds() { local t=$1 script=$2 out=$3 pids=() c rc=0
  for c in $RELEASES; do build_one $c $t $script $out > $DIST/$t-$c.log 2>&1 & pids+=($!); done
  RELEASES_ARR=($RELEASES); for i in ${!pids[@]}; do if ! wait ${pids[$i]}; then echo "BUILD FAILED: $t ${RELEASES_ARR[$i]} (see dist/$t-${RELEASES_ARR[$i]}.log)" >&2; rc=1; fi; done
  return $rc; }
det_tar() { tar --sort=name --mtime=@$SOURCE_DATE_EPOCH --owner=0 --group=0 --numeric-owner -C "$1" "${@:3}" -cf - | gzip -9n > "$2"; }
repo() { local mk=$1 out=$2 dir=$3 name=$4; rm -rf $dir; mkdir -p $dir
  for c in $RELEASES; do for st in fetch index; do
    docker run --rm --network host -e SOURCE_DATE_EPOCH -v $S:/src:ro -v $out:/out:ro -v $dir:/repo "$(img $c)" bash /src/$mk $c $st | tail -1; done
    local key=(); if [ -n "$SIGN_KEY" ]; then bash $S/debian/mkrepo-debian.sh $c sign --repo $dir; key=(key.gpg); fi
    det_tar $dir $DIST/$name-$c.tar.gz --transform "s|^|$name/|" dists/$c pool/$c "${key[@]}"; done; }

for t in $TARGETS; do
  case $t in
    org)    parallel_builds org org/build.sh $DIST/org;  repo org/mkrepo.sh $DIST/org $DIST/repo nginx-repo ;;
    single) parallel_builds single org/build-single.sh $DIST/single ;;
    lite)   parallel_builds lite lite/build-lite.sh $DIST/lite ;;
    # the Debian-scheme repo also covers Debian 11 bullseye (the other targets stop at buster)
    debian) RELEASES="$DEBIAN_RELEASES" parallel_builds debian debian/build-debian.sh $DIST/debian
            RELEASES="$DEBIAN_RELEASES" repo debian/mkrepo-debian.sh $DIST/debian $DIST/repo-debian nginx-debian-repo ;;
    single-tls13) RELEASES="jessie stretch" EXTRA_ENV="-e OSSL=$OSSL" parallel_builds single-tls13 org/build-single.sh $DIST/single-tls13 ;;
    debian-tls13) RELEASES="jessie stretch" EXTRA_ENV="-e OSSL=$OSSL" parallel_builds debian-tls13 debian/build-debian.sh $DIST/debian-tls13
                  RELEASES="jessie stretch" repo debian/mkrepo-debian.sh $DIST/debian-tls13 $DIST/repo-debian-tls13 nginx-debian-repo-tls13 ;;
    *) echo "unknown target $t" >&2; exit 1 ;;
  esac
done
(cd $DIST && find . -maxdepth 2 \( -name '*.deb' -o -name '*.tar.gz' \) ! -path './repo*' | sort | xargs sha256sum > SHA256SUMS)
echo "done: $(wc -l < $DIST/SHA256SUMS) files, see dist/SHA256SUMS"
