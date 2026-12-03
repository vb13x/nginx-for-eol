#!/bin/bash
# Test for build-tls13.sh packages. Runs inside debian/eol:<codename> (--network host). Args: codename port
# Installs the +tls13 package, starts nginx with TLS on :$2 (+QUIC), checks with the old system curl
# (TLS 1.2 still works for old clients), then waits for /out/.done so the host can test TLS 1.3/HTTP3.
set -e
C=$1; PORT=${2:-8443}
printf 'deb http://127.0.0.1:8080/debian %s main\ndeb http://127.0.0.1:8080/debian-security %s/updates main\n' $C $C > /etc/apt/sources.list
echo 'Acquire::Check-Valid-Until "false";' > /etc/apt/apt.conf.d/99archive
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null
apt-get install -y -qq curl openssl procps >/dev/null
dpkg -i /out/nginx_1.30.8-1+tls13~${C}_amd64.deb >/tmp/inst.log 2>&1 || apt-get -f install -y -qq >>/tmp/inst.log 2>&1
dpkg -s nginx | grep -E "^(Status|Version)"
dpkg -s nginx | grep -E "^Depends"
nginx -V 2>&1 | grep -E "built with|running with"
mkdir -p /etc/nginx/ssl && openssl req -x509 -newkey rsa:2048 -nodes -subj /CN=localhost -keyout /etc/nginx/ssl/k.pem -out /etc/nginx/ssl/c.pem -days 1 2>/dev/null
cat > /etc/nginx/conf.d/ssl.conf <<S
server { listen $PORT ssl; listen $PORT quic reuseport; http2 on;
  ssl_protocols TLSv1.2 TLSv1.3; ssl_certificate /etc/nginx/ssl/c.pem; ssl_certificate_key /etc/nginx/ssl/k.pem;
  add_header Alt-Svc 'h3=":$PORT"'; add_header X-Proto \$ssl_protocol always;
  location / { root /usr/share/nginx/html; } }
S
sed -i "s/listen       80;/listen $((PORT+1));/; s/listen  \[::\]:80;//" /etc/nginx/conf.d/default.conf
nginx -t 2>&1
pgrep nginx >/dev/null || nginx
sleep 1
echo "system curl ($(curl -V | head -1 | grep -o 'OpenSSL/[^ ]*')):"
curl -sk -o /dev/null -D - https://127.0.0.1:$PORT/ | grep -iE '^(HTTP|x-proto)'
touch /out/.ready
while [ ! -e /out/.done ]; do sleep 1; done
nginx -s stop; sleep 1
apt-get purge -y -qq nginx >/dev/null 2>&1 && echo "purge ok"
