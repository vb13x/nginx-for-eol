#!/bin/bash
# Debian-style nginx packages (bullseye packaging scheme) for an old Debian release.
# Runs inside debian/eol:<codename>. /src = scripts/ (nginx tarball, extracted Debian debian/ dir), /out = output.
# OSSL=<version> (e.g. 3.5.10): TLS 1.3 variant for jessie/stretch. OpenSSL from /src/openssl-$OSSL.tar.gz is
# compiled into nginx statically (--with-openssl), versions get a "+tls13" marker: 1.30.8-1+tls13~debNu1
# (newer than 1.30.8-1~debNu1), and the module ABI is separate so plain and tls13 packages never mix.
set -euo pipefail
. /src/lib.sh
C=$1; CODENAME=$1; NV=1.30.8
case $C in jessie) DN=8;; stretch) DN=9;; buster) DN=10;; bullseye) DN=11;; esac
# security suite: "<c>/updates" up to buster, "<c>-security" from bullseye on
SEC=$C/updates; [ $DN -ge 11 ] && SEC=$C-security
OSSL=${OSSL:-}; TAG=; [ -z "$OSSL" ] || TAG=+tls13
VER=$NV-1$TAG~deb${DN}u1; ABI=nginx-abi-$NV-1$TAG
# PHASE=deps: install build deps as root with network (signatures verified by apt).
# PHASE=build: compile/package, run by build-all.sh offline as a non-root user. Default: both.
PHASE=${PHASE:-all}
if [ "$PHASE" != build ]; then
MIRROR=http://127.0.0.1:8080
printf 'deb %s/debian %s main\ndeb %s/debian-security %s main\n' $MIRROR $C $MIRROR $SEC > /etc/apt/sources.list
# jessie has libmaxminddb (GeoIP2) only in jessie-backports
if [ $C = jessie ]; then echo "deb $MIRROR/debian jessie-backports main" >> /etc/apt/sources.list; fi
rm -f /etc/apt/sources.list.d/*; printf 'Acquire::Check-Valid-Until "false";\nAPT::Get::AllowUnauthenticated "false";\n' > /etc/apt/apt.conf.d/99archive
export DEBIAN_FRONTEND=noninteractive
apt-get update -q 2>&1 | tee /tmp/apt-update.log
if grep -qE "NO_PUBKEY|not signed|KEYEXPIRED|BADSIG|GPG error|EXPKEYSIG" /tmp/apt-update.log; then echo "APT signature check failed" >&2; exit 1; fi
apt-get install -y -q --no-install-recommends build-essential dpkg-dev fakeroot patch \
  libpcre3-dev zlib1g-dev $([ -n "$OSSL" ] && echo perl || echo libssl-dev) libxslt1-dev libxml2-dev libgd-dev libgeoip-dev \
  libpam0g-dev libexpat1-dev libmaxminddb-dev
fi
if [ "$PHASE" = deps ]; then exit 0; fi
DEB=/src/debian/debian; W=/tmp/work; rm -rf $W; mkdir -p $W /out; cd $W
tar xzf /src/nginx-$NV.tar.gz; mv nginx-$NV src
SSLOPT=(); if [ -n "$OSSL" ]; then tar xzf /src/openssl-$OSSL.tar.gz
  SSLOPT=(--with-openssl=$W/openssl-$OSSL --with-openssl-opt="no-module no-docs no-tests no-ui-console no-legacy -fPIC --openssldir=/usr/lib/ssl"); fi
(cd src && patch -p1 < $DEB/patches/0002-Make-sure-signature-stays-the-same-in-all-nginx-buil.patch)
# third-party modules shipped in Debian's source package + their Debian patches
cp -a $DEB/modules mods
for m in mods/patches/*; do n=$(basename $m); [ -d mods/$n ] || continue
  (cd mods/$n && grep -v '^#' ../patches/$n/series | while read p; do [ -n "$p" ] && patch -p1 -s < ../patches/$n/$p; done); done
# port geoip2 to nginx >= 1.23 (x_forwarded_for is now a header list)
sed -i 's/ngx_array_t             \*xfwd;/ngx_table_elt_t         *xfwd;/; s/xfwd = &r->headers_in.x_forwarded_for;/xfwd = r->headers_in.x_forwarded_for;/; s/if (xfwd->nelts > 0 \&\& gcf->proxies != NULL)/if (xfwd != NULL \&\& gcf->proxies != NULL)/' mods/http-geoip2/ngx_http_geoip2_module.c
export DEB_BUILD_MAINT_OPTIONS=hardening=+all
CFL="$(dpkg-buildflags --get CFLAGS) -fPIC $(dpkg-buildflags --get CPPFLAGS)"; LDF="$(dpkg-buildflags --get LDFLAGS) -fPIC"
COMMON=(--with-cc-opt="$CFL" --with-ld-opt="$LDF" --prefix=/usr/share/nginx --conf-path=/etc/nginx/nginx.conf
 --http-log-path=/var/log/nginx/access.log --error-log-path=/var/log/nginx/error.log --lock-path=/var/lock/nginx.lock
 --pid-path=/run/nginx.pid --modules-path=/usr/lib/nginx/modules --http-client-body-temp-path=/var/lib/nginx/body
 --http-fastcgi-temp-path=/var/lib/nginx/fastcgi --http-proxy-temp-path=/var/lib/nginx/proxy
 --http-scgi-temp-path=/var/lib/nginx/scgi --http-uwsgi-temp-path=/var/lib/nginx/uwsgi
 --with-compat --with-debug --with-pcre-jit --with-http_ssl_module --with-http_stub_status_module
 --with-http_realip_module --with-http_auth_request_module --with-http_v2_module --with-http_dav_module
 --with-http_slice_module --with-threads ${SSLOPT[@]+"${SSLOPT[@]}"})
LIGHT=(--with-http_gzip_static_module --without-http_browser_module --without-http_geo_module
 --without-http_limit_req_module --without-http_limit_conn_module --without-http_memcached_module
 --without-http_referer_module --without-http_split_clients_module --without-http_userid_module)
CORE=(--with-http_addition_module --with-http_gunzip_module --with-http_gzip_static_module --with-http_sub_module
 --with-http_geoip_module=dynamic --with-http_image_filter_module=dynamic --with-http_xslt_module=dynamic
 --with-mail=dynamic --with-mail_ssl_module --with-stream=dynamic --with-stream_geoip_module=dynamic
 --with-stream_ssl_module --with-stream_ssl_preread_module)
THIRD="http-auth-pam http-dav-ext http-echo http-subs-filter http-upstream-fair http-geoip2 http-fancyindex http-cache-purge"
ADD=(); for m in $THIRD; do ADD+=(--add-dynamic-module=$W/mods/$m); done
cp -a src b-light; cp -a src b-core
(cd b-light && ./configure "${COMMON[@]}" "${LIGHT[@]}" && make -j"$(nproc)")
(cd b-core && ./configure "${COMMON[@]}" "${CORE[@]}" "${ADD[@]}" && make -j"$(nproc)" && make -j"$(nproc)" modules)
mkdir -p shl/debian; printf 'Source: nginx\n\nPackage: nginx\nArchitecture: any\n' > shl/debian/control
shdeps() { (cd $W/shl && dpkg-shlibdeps -O "$@" 2>/dev/null | sed 's/^shlibs:Depends=//'); }
build() { if [ -n "${SOURCE_DATE_EPOCH:-}" ]; then find "$1" -exec touch -h -d @"$SOURCE_DATE_EPOCH" {} +; fi; chmod 0755 "$1"/DEBIAN; dpkg-deb --root-owner-group -Zxz --build "$1" "$2" >/dev/null 2>&1 || fakeroot dpkg-deb -Zxz --build "$1" "$2" >/dev/null; normalize_deb "$2"; }
strip_bin() { strip --strip-unneeded --remove-section=.comment --remove-section=.note "$1"; }
desc_head=' Nginx ("engine X") is a high-performance web and reverse proxy server
 created by Igor Sysoev. This is nginx '"$NV"' from nginx.org, packaged with
 the Debian packaging layout for Debian '"$DN"' ('"$C"').'"${OSSL:+
 OpenSSL $OSSL is built in statically (TLS 1.3, ALPN); the system libssl is not used.}"
ctl() { # dir pkg arch "extra fields" "short desc" [long]
  local d=$1 p=$2 a=$3 f=$4 s=$5 l=${6:-}
  { echo "Package: $p"; echo "Source: nginx"; echo "Version: $VER"; echo "Architecture: $a"
    echo "Maintainer: Local build <root@localhost>"; echo "Installed-Size: $(du -sk --exclude=DEBIAN $d | cut -f1)"
    if [ -n "$f" ]; then printf '%s\n' "$f"; fi
    echo "Section: httpd"; echo "Priority: optional"; echo "Homepage: https://nginx.org"
    echo "Description: $s"; echo "$desc_head"; if [ -n "$l" ]; then echo " ."; printf '%s\n' "$l"; fi; } > $d/DEBIAN/control; }
docs() { mkdir -p $1/usr/share/doc/$2; install -m644 $W/src/LICENSE $1/usr/share/doc/$2/copyright; }
strip_debhelper() { sed '/#DEBHELPER#/d' "$1"; }

# ---------- nginx-common ----------
P=$W/p-common; mkdir -p $P/DEBIAN
for d in etc/nginx etc/nginx/conf.d etc/nginx/modules-available etc/nginx/modules-enabled etc/nginx/sites-available \
  etc/nginx/sites-enabled etc/ufw/applications.d usr/share/nginx usr/share/vim/addons usr/share/vim/registry \
  var/lib/nginx var/log/nginx var/www/html etc/init.d etc/default etc/logrotate.d lib/systemd/system usr/share/nginx/html; do mkdir -p $P/$d; done
cp -a $DEB/conf/. $P/etc/nginx/
cp -a $W/src/contrib/vim/. $P/usr/share/vim/addons/; install -m644 $DEB/vim/nginx.yaml $P/usr/share/vim/registry/
install -m644 $DEB/ufw/nginx $P/etc/ufw/applications.d/nginx
install -m644 $W/src/html/index.html $P/usr/share/nginx/html/index.html
ln -s /usr/lib/nginx/modules $P/usr/share/nginx/modules
install -m755 $DEB/nginx-common.nginx.init $P/etc/init.d/nginx
install -m644 $DEB/nginx-common.nginx.default $P/etc/default/nginx
install -m644 $DEB/nginx-common.nginx.logrotate $P/etc/logrotate.d/nginx
install -m644 $DEB/nginx-common.nginx.service $P/lib/systemd/system/nginx.service
docs $P nginx-common; install -m644 $DEB/nginx-common.README.Debian $P/usr/share/doc/nginx-common/README.Debian
gzip -9n -c $W/src/CHANGES > $P/usr/share/doc/nginx-common/changelog.gz
strip_debhelper $DEB/nginx-common.preinst > $P/DEBIAN/preinst
# postinst: Debian's, without the debconf note, plus service registration (dh_installinit --no-start / dh_installsystemd)
sed -e '/confmodule/d' -e '/#DEBHELPER#/,$d' $DEB/nginx-common.postinst > $P/DEBIAN/postinst
cat >> $P/DEBIAN/postinst <<'EOF'
if [ "$1" = "configure" ] || [ "$1" = "abort-upgrade" ]; then
  if [ -x /usr/bin/deb-systemd-helper ]; then
    deb-systemd-helper unmask nginx.service >/dev/null || true
    if deb-systemd-helper --quiet was-enabled nginx.service; then
      deb-systemd-helper enable nginx.service >/dev/null || true
    else
      deb-systemd-helper update-state nginx.service >/dev/null || true
    fi
  fi
  [ -d /run/systemd/system ] && systemctl --system daemon-reload >/dev/null 2>&1 || true
  update-rc.d nginx defaults >/dev/null || true
fi
exit 0
EOF
sed -e '/#DEBHELPER#/,$d' $DEB/nginx-common.postrm > $P/DEBIAN/postrm
cat >> $P/DEBIAN/postrm <<'EOF'
if [ "$1" = "purge" ]; then
  update-rc.d nginx remove >/dev/null || true
  [ -x /usr/bin/deb-systemd-helper ] && deb-systemd-helper purge nginx.service >/dev/null || true
fi
[ -d /run/systemd/system ] && systemctl --system daemon-reload >/dev/null 2>&1 || true
exit 0
EOF
chmod 755 $P/DEBIAN/preinst $P/DEBIAN/postinst $P/DEBIAN/postrm
(cd $P && find etc -type f | sed 's|^|/|' | sort) > $P/DEBIAN/conffiles
ctl $P nginx-common all "Depends: lsb-base (>= 3.0-6)${DN:+, init-system-helpers (>= 1.18~)}
Suggests: fcgiwrap, nginx-doc, ssl-cert
Breaks: nginx (<< 0.8.54-4), nginx-extras (<< 0.8.54-4), nginx-full (<< 0.8.54-4), nginx-light (<< 0.8.54-4)
Replaces: nginx (<< 0.8.54-4), nginx-extras (<< 0.8.54-4), nginx-full (<< 0.8.54-4), nginx-light (<< 0.8.54-4)" \
 "small, powerful, scalable web/proxy server - common files" " This package contains base configuration files used by all versions of nginx."
build $P /out/nginx-common_${VER}_all.deb

# ---------- flavours: nginx-core, nginx-light ----------
flavour() { local fl=$1 deps=$2 conflicts=$3 extra=$4 short=$5 long=$6; P=$W/p-$fl; mkdir -p $P/DEBIAN $P/usr/sbin $P/usr/share/man/man8
  install -m755 $W/b-$fl/objs/nginx $P/usr/sbin/nginx; strip_bin $P/usr/sbin/nginx
  gzip -9n -c $W/src/man/nginx.8 > $P/usr/share/man/man8/nginx.8.gz
  docs $P nginx-$fl
  strip_debhelper $DEB/nginx-core.postinst > $P/DEBIAN/postinst; strip_debhelper $DEB/nginx-core.prerm > $P/DEBIAN/prerm
  cp $DEB/nginx-core.triggers $P/DEBIAN/triggers; chmod 755 $P/DEBIAN/postinst $P/DEBIAN/prerm
  ctl $P nginx-$fl amd64 "Depends: ${deps}nginx-common (= $VER), iproute2, $(shdeps $P/usr/sbin/nginx)
Breaks: nginx (<< 1.4.5-1)${extra}
Provides: httpd, httpd-cgi, nginx, $ABI
Conflicts: $conflicts
Suggests: nginx-doc" "$short" "$long"
  build $P /out/nginx-${fl}_${VER}_amd64.deb; }
m() { echo "libnginx-mod-$1 (= $VER), "; }
flavour core "$(m http-geoip)$(m http-image-filter)$(m http-xslt-filter)$(m mail)$(m stream)$(m stream-geoip)" \
  "nginx-extras, nginx-light" ", nginx-full (<< 1.18.0-1)
Replaces: nginx-full (<< 1.18.0-1)" "nginx web/proxy server (standard version)" \
" This package provides a version of nginx identical to that of nginx-full,
 but without any third-party modules, and only modules in the original
 nginx code base."
flavour light "$(m http-echo)" "nginx-extras, nginx-core" "" "nginx web/proxy server (basic version)" \
" This package provides a very light version of nginx with only the
 minimal set of features and modules."

# ---------- dynamic modules ----------
mod() { local name=$1 sos=$2 prio=${3:-50} desc=$4 extradep=${5:-}; local p=libnginx-mod-$name P=$W/p-mod-$name
  mkdir -p $P/DEBIAN $P/usr/lib/nginx/modules $P/usr/share/nginx/modules-available
  local files=""; for so in $sos; do install -m644 $W/b-core/objs/$so $P/usr/lib/nginx/modules/; strip_bin $P/usr/lib/nginx/modules/$so; files="$files $P/usr/lib/nginx/modules/$so"; done
  install -m644 $DEB/libnginx-mod.conf/mod-$name.conf $P/usr/share/nginx/modules-available/
  docs $P $p
  local names="mod-$name.conf:$prio-mod-$name.conf"
  for s in postinst prerm postrm; do { echo '#!/bin/sh'; echo 'set -e'; sed "s/#NAMES#/$names/" $DEB/autoscripts/$s-nginx; echo 'exit 0'; } > $P/DEBIAN/$s; chmod 755 $P/DEBIAN/$s; done
  ctl $P $p amd64 "Depends: ${extradep}$ABI, $(shdeps -e $files)
Recommends: nginx" "$desc" ""
  build $P /out/${p}_${VER}_amd64.deb; }
mod http-geoip ngx_http_geoip_module.so 50 "GeoIP HTTP module for Nginx"
mod http-image-filter ngx_http_image_filter_module.so 50 "HTTP image filter module for Nginx"
mod http-xslt-filter ngx_http_xslt_filter_module.so 50 "XSLT Transformation module for Nginx"
mod mail ngx_mail_module.so 50 "Mail module for Nginx"
mod stream ngx_stream_module.so 50 "Stream module for Nginx"
mod stream-geoip ngx_stream_geoip_module.so 70 "GeoIP Stream module for Nginx" "libnginx-mod-stream (= $VER), "
mod http-auth-pam ngx_http_auth_pam_module.so 50 "PAM authentication module for Nginx"
mod http-dav-ext ngx_http_dav_ext_module.so 50 "WebDAV missing commands support for Nginx"
mod http-echo ngx_http_echo_module.so 50 "Bring echo and more shell style goodies to Nginx"
mod http-subs-filter ngx_http_subs_filter_module.so 50 "Substitution filter module for Nginx"
mod http-upstream-fair ngx_http_upstream_fair_module.so 50 "Nginx Upstream Fair Proxy Load Balancer"
mod http-geoip2 ngx_http_geoip2_module.so 50 "GeoIP2 HTTP module for Nginx"
mod stream-geoip2 ngx_stream_geoip2_module.so 70 "GeoIP2 Stream module for Nginx" "libnginx-mod-stream (= $VER), "
mod http-fancyindex ngx_http_fancyindex_module.so 50 "Fancy indexes module for the Nginx"
mod http-cache-purge ngx_http_cache_purge_module.so 50 "Purge content from Nginx caches"

# ---------- metapackages ----------
meta() { local p=$1 f=$2 s=$3 l=$4; P=$W/p-meta-$p; mkdir -p $P/DEBIAN; docs $P $p; ctl $P $p all "$f" "$s" "$l"; build $P /out/${p}_${VER}_all.deb; }
r() { echo "$1 (<< $VER.1~)"; }; g() { echo "$1 (>= $VER)"; }
meta nginx-full "Depends: $(m http-auth-pam)$(m http-dav-ext)$(m http-echo)$(m http-geoip2)$(m http-subs-filter)$(m http-upstream-fair)$(m stream-geoip2)nginx-core (>= $VER), nginx-core (<< $VER.1~)
Breaks: nginx (<< 1.4.5-1)
Provides: httpd, httpd-cgi, nginx" "nginx web/proxy server (standard version with 3rd parties)" \
" This metapackage provides a version of nginx with the complete set of
 standard modules included plus third-party modules: Auth PAM, DAV Ext,
 Echo, GeoIP2, HTTP Substitutions, Upstream Fair Queue."
meta nginx "Depends: $(r nginx-core) | $(r nginx-full) | $(r nginx-light) | $(r nginx-extras), $(g nginx-core) | $(g nginx-full) | $(g nginx-light) | $(g nginx-extras)" \
 "small, powerful, scalable web/proxy server" " This is a dependency package to install either nginx-core (by default),
 nginx-full, nginx-light or nginx-extras."
ls /out/*$TAG~deb${DN}u1* | wc -l
# build record: toolchain/library versions and nginx -V of every binary
{ echo "variant: debian$TAG  release: $CODENAME${OSSL:+  openssl: $OSSL}"; echo "SOURCE_DATE_EPOCH: ${SOURCE_DATE_EPOCH:-unset}"; echo; \
  for b in $(find /tmp/work -path '*objs/nginx' -type f -o -path '*/usr/sbin/nginx' -type f | sort); do echo "== $b"; $b -V 2>&1; echo; done; \
  echo "== build dependencies"; dpkg-query -W -f '${Package} ${Version}\n'; } > /out/BUILDINFO-debian${TAG:+-tls13}-$CODENAME.txt
