#!/bin/bash
# Rebuild everything with Docker: ./build-all.sh [org|single|lite|debian ...]   (default: all)
# Output goes to ./dist/. Needs Docker and HTTPS access to nginx.org and archive.debian.org.
set -euo pipefail
cd "$(dirname "$0")"; ROOT=$PWD; S=$ROOT/scripts; DIST=$ROOT/dist; NV=1.30.8
DEBSRC=nginx_1.18.0-6.1+deb11u3.debian.tar.xz
RELEASES="jessie stretch buster"; TARGETS="${*:-org single lite debian}"
mkdir -p $DIST
# sources
[ -f $S/nginx-$NV.tar.gz ] || curl -fsSL -o $S/nginx-$NV.tar.gz https://nginx.org/download/nginx-$NV.tar.gz
[ -f $S/debian/$DEBSRC ] || curl -fsSL -o $S/debian/$DEBSRC https://archive.debian.org/debian/pool/main/n/nginx/$DEBSRC
(cd $S && sha256sum -c sources.sha256)
[ -d $S/debian/debian ] || tar xJf $S/debian/$DEBSRC -C $S/debian
# apt in old releases speaks plain HTTP only; relay http://127.0.0.1:8080 -> https://archive.debian.org
if ! curl -fs -o /dev/null http://127.0.0.1:8080/debian/dists/buster/Release; then
  (setsid nohup python3 $S/proxy.py > $DIST/proxy.log 2>&1 < /dev/null &); sleep 2; fi
run() { local img=$1 out=$2; shift 2; mkdir -p $out
  docker run --rm --network host -v $S:/src:ro -v $out:/out debian/eol:$img bash "$@"; }
repo() { local mk=$1 out=$2 dir=$3 name=$4; mkdir -p $dir
  for c in $RELEASES; do for st in fetch index; do
    docker run --rm --network host -v $S:/src:ro -v $out:/out:ro -v $dir:/repo debian/eol:$c bash /src/$mk $c $st | tail -1; done
    tar czf $DIST/$name-$c.tar.gz -C $dir --transform "s|^|$name/|" dists/$c pool/$c; done; }
for t in $TARGETS; do
  case $t in
    org)    for c in $RELEASES; do run $c $DIST/org /src/org/build.sh $c > $DIST/org-$c.log 2>&1 & done; wait
            repo org/mkrepo.sh $DIST/org $DIST/repo nginx-repo ;;
    single) for c in $RELEASES; do run $c $DIST/single /src/org/build-single.sh $c > $DIST/single-$c.log 2>&1 & done; wait ;;
    lite)   for c in $RELEASES; do run $c $DIST/lite /src/lite/build-lite.sh $c > $DIST/lite-$c.log 2>&1 & done; wait ;;
    debian) for c in $RELEASES; do run $c $DIST/debian /src/debian/build-debian.sh $c > $DIST/debian-$c.log 2>&1 & done; wait
            repo debian/mkrepo-debian.sh $DIST/debian $DIST/repo-debian nginx-debian-repo ;;
    *) echo "unknown target $t" >&2; exit 1 ;;
  esac
done
ls -la $DIST
