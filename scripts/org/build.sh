#!/bin/bash
# Runs inside debian/eol:<codename> container. Args: codename
set -euo pipefail
CODENAME=$1; NV=1.30.8; REV=1~$CODENAME; MIRROR=http://127.0.0.1:8080
cat > /etc/apt/sources.list <<S
deb $MIRROR/debian $CODENAME main
deb $MIRROR/debian-security $CODENAME/updates main
S
rm -f /etc/apt/sources.list.d/*
echo 'Acquire::Check-Valid-Until "false";' > /etc/apt/apt.conf.d/99archive
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q --no-install-recommends build-essential dpkg-dev fakeroot \
  libpcre3-dev zlib1g-dev libssl-dev libxslt1-dev libxml2-dev libgd-dev libgeoip-dev
mkdir -p /work && cd /work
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
 --with-http_stub_status_module --with-http_sub_module --with-http_v2_module \
 --with-http_xslt_module=dynamic --with-http_image_filter_module=dynamic --with-http_geoip_module=dynamic \
 --with-mail --with-mail_ssl_module --with-stream --with-stream_realip_module --with-stream_ssl_module \
 --with-stream_ssl_preread_module --with-stream_geoip_module=dynamic \
 --with-cc-opt="-g -O2 -fstack-protector-strong -Wformat -Werror=format-security -Wp,-D_FORTIFY_SOURCE=2 -fPIC" \
 --with-ld-opt="-Wl,-z,relro -Wl,-z,now -Wl,--as-needed -pie"
make -j"$(nproc)"
P=/work/pkg; rm -rf $P; make install DESTDIR=$P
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
mkdir -p $P/etc/nginx/modules-enabled
for s in postinst prerm postrm; do install -m755 /src/files/$s $P/DEBIAN/$s; done
VER=$NV-$REV
mkdir -p /out /work/shl/debian && printf 'Source: nginx\n\nPackage: nginx\nArchitecture: any\n' > /work/shl/debian/control
shdeps() { (cd /work/shl && dpkg-shlibdeps -O "$@" 2>/dev/null | sed 's/^shlibs:Depends=//'); }
# debug symbols package
D=/work/dbg; rm -rf $D; mkdir -p $D/DEBIAN $D/usr/share/doc
for f in $P/usr/sbin/nginx $P/usr/lib/nginx/modules/*.so; do
  id=$(readelf -n $f | sed -n 's/.*Build ID: //p'); dd=$D/usr/lib/debug/.build-id/${id:0:2}; mkdir -p $dd
  objcopy --only-keep-debug --compress-debug-sections $f $dd/${id:2}.debug
  strip --strip-unneeded --remove-section=.comment --remove-section=.note $f 2>/dev/null || strip --strip-unneeded $f
  objcopy --add-gnu-debuglink=$dd/${id:2}.debug $f
done
ln -s nginx $D/usr/share/doc/nginx-dbg
# module packages: name|description|files...
mkmod() { local name=$1 desc=$2; shift 2; local M=/work/$name; rm -rf $M
  mkdir -p $M/DEBIAN $M/usr/lib/nginx/modules $M/usr/share/nginx/modules-available $M/usr/share/doc
  local so loads=""
  for so in "$@"; do mv $P/usr/lib/nginx/modules/$so $M/usr/lib/nginx/modules/; loads="$loads$M/usr/lib/nginx/modules/$so "
    echo "load_module modules/$so;" >> $M/usr/share/nginx/modules-available/$name.conf; done
  ln -s nginx $M/usr/share/doc/$name
  printf '#!/bin/sh\nset -e\nE=/etc/nginx/modules-enabled/50-%s.conf\nif [ "$1" = configure ] && [ ! -e $E ] && [ ! -e $E.disabled ]; then mkdir -p /etc/nginx/modules-enabled; ln -sf /usr/share/nginx/modules-available/%s.conf $E; fi\nif [ "$1" = configure ] && [ -x /usr/sbin/invoke-rc.d ] && /usr/sbin/nginx -t -q 2>/dev/null; then invoke-rc.d nginx reload || true; fi\nexit 0\n' $name $name > $M/DEBIAN/postinst
  printf '#!/bin/sh\nset -e\nif [ "$1" = remove ] || [ "$1" = purge ]; then rm -f /etc/nginx/modules-enabled/50-%s.conf; fi\nif [ "$1" = remove ] && [ -x /usr/sbin/invoke-rc.d ] && [ -x /usr/sbin/nginx ]; then invoke-rc.d nginx reload || true; fi\nexit 0\n' $name > $M/DEBIAN/postrm
  chmod 755 $M/DEBIAN/postinst $M/DEBIAN/postrm
  cat > $M/DEBIAN/control <<C
Package: $name
Source: nginx
Version: $VER
Architecture: amd64
Maintainer: Local build <root@localhost>
Installed-Size: $(du -sk --exclude=DEBIAN $M | cut -f1)
Depends: nginx (= $VER), $(shdeps -e $loads)
Section: httpd
Priority: optional
Homepage: https://nginx.org
Description: nginx $desc dynamic module
 Dynamic module for nginx $NV (Debian $CODENAME build). Installing the
 package enables it via a symlink /etc/nginx/modules-enabled/50-$name.conf
 (remove the symlink to disable it; it is not re-created on upgrade).
C
  build $M /out/${name}_${VER}_amd64.deb; }
build() { dpkg-deb --root-owner-group -Zxz --build "$1" "$2" >/dev/null 2>&1 || fakeroot dpkg-deb -Zxz --build "$1" "$2" >/dev/null; }
mkmod nginx-module-xslt "XSLT filter" ngx_http_xslt_filter_module.so
mkmod nginx-module-image-filter "image filter" ngx_http_image_filter_module.so
mkmod nginx-module-geoip "GeoIP (http and stream)" ngx_http_geoip_module.so ngx_stream_geoip_module.so
cat > $D/DEBIAN/control <<C
Package: nginx-dbg
Source: nginx
Version: $VER
Architecture: amd64
Maintainer: Local build <root@localhost>
Installed-Size: $(du -sk --exclude=DEBIAN $D | cut -f1)
Depends: nginx (= $VER)
Section: debug
Priority: optional
Homepage: https://nginx.org
Description: debug symbols for nginx and its modules
 Detached debug symbols for nginx $NV and the nginx-module-* packages.
C
build $D /out/nginx-dbg_${VER}_amd64.deb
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
Suggests: nginx-module-xslt, nginx-module-image-filter, nginx-module-geoip, nginx-dbg
Provides: httpd, httpd-cgi, nginx-full, nginx-common
Conflicts: nginx-common, nginx-full, nginx-light, nginx-extras, nginx-core
Replaces: nginx-common, nginx-full, nginx-light, nginx-extras, nginx-core
Section: httpd
Priority: optional
Homepage: https://nginx.org
Description: high performance web server (nginx $NV built for Debian $CODENAME)
 nginx [engine x] is an HTTP and reverse proxy server, a mail proxy server,
 and a generic TCP/UDP proxy server. Built from upstream nginx.org source
 with SSL, HTTP/2, stream, mail, realip, sub, dav, gzip_static, auth_request,
 slice and other modules compiled in. XSLT, image filter and GeoIP are
 available as separate nginx-module-* packages.
C
build $P /out/nginx_${VER}_amd64.deb
$P/usr/sbin/nginx -V 2>&1 | head -3
