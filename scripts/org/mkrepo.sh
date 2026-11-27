# Usage (each in a fresh debian/eol:<codename> container, /out = built debs, /repo = repo root):
#   mkrepo.sh <codename> fetch   -> copies our debs to pool/main and downloads missing deps to pool/deps (clean system)
#   mkrepo.sh <codename> index   -> writes Packages + Release
set -e; C=$1; STEP=$2; export DEBIAN_FRONTEND=noninteractive
printf 'deb http://127.0.0.1:8080/debian %s main\ndeb http://127.0.0.1:8080/debian-security %s/updates main\n' $C $C > /etc/apt/sources.list
rm -f /etc/apt/sources.list.d/*
echo 'Acquire::Check-Valid-Until "false";' > /etc/apt/apt.conf.d/99archive
POOL=/repo/pool/$C
if [ "$STEP" = fetch ]; then
  rm -rf $POOL /repo/dists/$C; mkdir -p $POOL/main $POOL/deps /tmp/local
  cp /out/*~${C}_amd64.deb $POOL/main/
  apt-get update -qq >/dev/null
  NAMES=$(for f in $POOL/main/*.deb; do dpkg-deb -f $f Depends; echo ,; dpkg-deb -f $f Recommends; echo ,; done | tr ',' '\n' | sed 's/([^)]*)//; s/|.*//; s/ //g' | grep -v '^nginx' | grep . | sort -u)
  apt-get install -y -qq --no-install-recommends --download-only $NAMES >/dev/null
  for f in /var/cache/apt/archives/*.deb; do case $(basename $f) in nginx*) ;; *) cp $f $POOL/deps/;; esac; done
else
  apt-get update -qq >/dev/null; apt-get install -y -qq --no-install-recommends dpkg-dev apt-utils >/dev/null 2>&1
  cd /repo
  for comp in main deps; do d=dists/$C/$comp/binary-amd64; mkdir -p $d
    dpkg-scanpackages -m pool/$C/$comp /dev/null > $d/Packages 2>/dev/null; gzip -9nf -k $d/Packages; done
  apt-ftparchive -o APT::FTPArchive::Release::Origin=nginx-local -o APT::FTPArchive::Release::Label=nginx-local \
    -o APT::FTPArchive::Release::Suite=$C -o APT::FTPArchive::Release::Codename=$C \
    -o APT::FTPArchive::Release::Architectures=amd64 -o "APT::FTPArchive::Release::Components=main deps" \
    release dists/$C > /tmp/Release && mv /tmp/Release dists/$C/Release
  echo "$C: main=$(ls pool/$C/main | wc -l) deps=$(ls pool/$C/deps | wc -l) ($(du -sh pool/$C/deps | cut -f1)): $(ls pool/$C/deps | sed 's/_.*//' | tr '\n' ' ')"
fi
