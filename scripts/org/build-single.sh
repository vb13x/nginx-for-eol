#!/bin/bash
# Runs inside debian/eol:<codename> container. Args: codename
# OSSL=<version>: TLS 1.3 variant (jessie/stretch): OpenSSL compiled in statically, HTTP/3, version 1.30.8-1+tls13~<codename>
set -euo pipefail
. /src/lib.sh
CODENAME=$1; NV=1.30.8; OSSL=${OSSL:-}; TAG=; [ -z "$OSSL" ] || TAG=+tls13; REV=1$TAG~$CODENAME; MIRROR=http://127.0.0.1:8080
# PHASE=deps: install build deps as root with network (signatures verified by apt).
# PHASE=build: compile/package, run by build-all.sh offline as a non-root user. Default: both.
PHASE=${PHASE:-all}
if [ "$PHASE" != build ]; then
cat > /etc/apt/sources.list <<S
deb $MIRROR/debian $CODENAME main
deb $MIRROR/debian-security $CODENAME/updates main
S
rm -f /etc/apt/sources.list.d/*
printf 'Acquire::Check-Valid-Until "false";\nAPT::Get::AllowUnauthenticated "false";\n' > /etc/apt/apt.conf.d/99archive
export DEBIAN_FRONTEND=noninteractive
apt-get update -q 2>&1 | tee /tmp/apt-update.log
if grep -qE "NO_PUBKEY|not signed|KEYEXPIRED|BADSIG|GPG error|EXPKEYSIG" /tmp/apt-update.log; then echo "APT signature check failed" >&2; exit 1; fi
apt-get install -y -q --no-install-recommends build-essential dpkg-dev fakeroot \
  libpcre3-dev zlib1g-dev $([ -n "$OSSL" ] && echo perl || echo libssl-dev) libxslt1-dev libxml2-dev libgd-dev libgeoip-dev
fi
if [ "$PHASE" = deps ]; then exit 0; fi
mkdir -p /tmp/work && cd /tmp/work
[ -z "$OSSL" ] || tar xzf /src/openssl-$OSSL.tar.gz
tar xzf /src/nginx-$NV.tar.gz && cd nginx-$NV
./configure --prefix=/etc/nginx --sbin-path=/usr/sbin/nginx --modules-path=/usr/lib/nginx/modules \
 --conf-path=/etc/nginx/nginx.conf --error-log-path=/var/log/nginx/error.log \
 --http-log-path=/var/log/nginx/access.log --pid-path=/run/nginx.pid --lock-path=/run/nginx.lock \
 --http-client-body-temp-path=/var/cache/nginx/client_temp --http-proxy-temp-path=/var/cache/nginx/proxy_temp \
 --http-fastcgi-temp-path=/var/cache/nginx/fastcgi_temp --http-uwsgi-temp-path=/var/cache/nginx/uwsgi_temp \
 --http-scgi-temp-path=/var/cache/nginx/scgi_temp --user=nginx --group=nginx \
 --with-compat --with-file-aio --with-threads --with-pcre-jit \
 --with-http_addition_module --with-http_auth_request_module --with-http_dav_module --with-http_flv_module \
 --with-http_gunzip_module --with-http_gzip_static_module --with-http_mp4_module --with-http_random_index_module \
 --with-http_realip_module --with-http_secure_link_module --with-http_slice_module --with-http_ssl_module \
 --with-http_stub_status_module --with-http_sub_module --with-http_v2_module $(if [ "$CODENAME" = buster ] || [ -n "$OSSL" ]; then echo --with-http_v3_module; fi) \
 $(if [ -n "$OSSL" ]; then echo --with-openssl=/tmp/work/openssl-$OSSL; fi) ${OSSL:+--with-openssl-opt="no-module no-docs no-tests no-ui-console no-legacy -fPIC --openssldir=/usr/lib/ssl"} \
 --with-http_xslt_module --with-http_image_filter_module --with-http_geoip_module \
 --with-mail --with-mail_ssl_module --with-stream --with-stream_realip_module --with-stream_ssl_module \
 --with-stream_ssl_preread_module --with-stream_geoip_module \
 --with-cc-opt="-g -O2 -fstack-protector-strong -Wformat -Werror=format-security -Wp,-D_FORTIFY_SOURCE=2 -fPIC" \
 --with-ld-opt="-Wl,-z,relro -Wl,-z,now -Wl,--as-needed -pie"
make -j"$(nproc)"
P=/tmp/work/pkg; rm -rf $P; make install DESTDIR=$P
# layout
rm -f $P/etc/nginx/*.default
mkdir -p $P/usr/share/nginx $P/etc/nginx/conf.d $P/var/log/nginx $P/var/cache/nginx $P/usr/lib/nginx/modules \
  $P/lib/systemd/system $P/etc/init.d $P/etc/logrotate.d $P/etc/default $P/usr/share/doc/nginx $P/DEBIAN
mv $P/etc/nginx/html $P/usr/share/nginx/html
ln -s ../../usr/lib/nginx/modules $P/etc/nginx/modules
install -m644 /src/files/nginx.conf $P/etc/nginx/nginx.conf
install -m644 /src/files/default.conf $P/etc/nginx/conf.d/default.conf
install -m644 /src/files/nginx.service $P/lib/systemd/system/nginx.service
install -m755 /src/files/nginx.init $P/etc/init.d/nginx
install -m644 /src/files/nginx.logrotate $P/etc/logrotate.d/nginx
install -m644 /src/files/nginx.default $P/etc/default/nginx
install -m644 LICENSE $P/usr/share/doc/nginx/copyright
gzip -9n -c CHANGES > $P/usr/share/doc/nginx/changelog.gz
for s in postinst prerm postrm; do install -m755 /src/files/$s $P/DEBIAN/$s; done
VER=$NV-$REV
mkdir -p /out /tmp/work/shl/debian && printf 'Source: nginx\n\nPackage: nginx\nArchitecture: any\n' > /tmp/work/shl/debian/control
shdeps() { (cd /tmp/work/shl && dpkg-shlibdeps -O "$@" 2>/dev/null | sed 's/^shlibs:Depends=//'); }
strip --strip-unneeded $P/usr/sbin/nginx
build() { if [ -n "${SOURCE_DATE_EPOCH:-}" ]; then find "$1" -exec touch -h -d @"$SOURCE_DATE_EPOCH" {} +; fi; dpkg-deb --root-owner-group -Zxz --build "$1" "$2" >/dev/null 2>&1 || fakeroot dpkg-deb -Zxz --build "$1" "$2" >/dev/null; normalize_deb "$2"; }
# main package
(cd $P && find etc -type f | sed 's|^|/|' | sort) > $P/DEBIAN/conffiles
cat > $P/DEBIAN/control <<C
Package: nginx
Version: $VER
Architecture: amd64
Maintainer: Local build <root@localhost>
Installed-Size: $(du -sk --exclude=DEBIAN $P | cut -f1)
Depends: $(shdeps $P/usr/sbin/nginx), adduser, lsb-base
Recommends: logrotate
Provides: httpd, httpd-cgi, nginx-full, nginx-common
Conflicts: nginx-common, nginx-full, nginx-light, nginx-extras, nginx-core
Replaces: nginx-common, nginx-full, nginx-light, nginx-extras, nginx-core
Section: httpd
Priority: optional
Homepage: https://nginx.org
Description: high performance web server (nginx $NV${OSSL:+, TLS 1.3,} built for Debian $CODENAME)
 nginx [engine x] is an HTTP and reverse proxy server, a mail proxy server,
 and a generic TCP/UDP proxy server. Built from upstream nginx.org source
 with SSL${OSSL:+ (OpenSSL $OSSL statically linked: TLS 1.3, ALPN, HTTP/3)}, HTTP/2, stream, mail, realip, sub, dav, gzip_static, auth_request,
 slice, xslt, image_filter, geoip and other modules compiled in
 (single all-in-one package).
C
build $P /out/nginx_${VER}_amd64.deb
# build record: toolchain/library versions and nginx -V of every binary
{ echo "variant: single$TAG  release: $CODENAME${OSSL:+  openssl: $OSSL}"; echo "SOURCE_DATE_EPOCH: ${SOURCE_DATE_EPOCH:-unset}"; echo; \
  for b in $(find /tmp/work -path '*objs/nginx' -type f -o -path '*/usr/sbin/nginx' -type f | sort); do echo "== $b"; $b -V 2>&1; echo; done; \
  echo "== build dependencies"; dpkg-query -W -f '${Package} ${Version}\n'; } > /out/BUILDINFO-single${TAG:+-tls13}-$CODENAME.txt
