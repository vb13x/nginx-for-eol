# Debian-scheme repo. Usage in fresh debian/eol:<codename>: mkrepo-debian.sh <codename> fetch|index
set -e; C=$1; STEP=$2; export DEBIAN_FRONTEND=noninteractive
case $C in jessie) DN=8;; stretch) DN=9;; buster) DN=10;; esac
printf 'deb http://127.0.0.1:8080/debian %s main\ndeb http://127.0.0.1:8080/debian-security %s/updates main\n' $C $C > /etc/apt/sources.list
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
else
  apt-get update -qq >/dev/null; apt-get install -y -qq --no-install-recommends dpkg-dev apt-utils >/dev/null 2>&1
  cd /repo
  for comp in main deps; do d=dists/$C/$comp/binary-amd64; mkdir -p $d
    dpkg-scanpackages -m pool/$C/$comp /dev/null > $d/Packages 2>/dev/null; gzip -9nf -k $d/Packages; done
  apt-ftparchive -o APT::FTPArchive::Release::Origin=nginx-debian-local -o APT::FTPArchive::Release::Label=nginx-debian-local \
    -o APT::FTPArchive::Release::Suite=$C -o APT::FTPArchive::Release::Codename=$C \
    -o APT::FTPArchive::Release::Architectures=amd64 -o "APT::FTPArchive::Release::Components=main deps" \
    release dists/$C > /tmp/Release && mv /tmp/Release dists/$C/Release
  echo "$C: main=$(ls pool/$C/main | wc -l) deps=$(ls pool/$C/deps | wc -l) ($(du -sh pool/$C/deps | cut -f1))"
fi
