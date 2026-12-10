# test-debian-tls13.sh <codename> <port>   (debian/eol:<codename>, --network host)
# /opt/repo-plain = nginx-debian-repo (1.30.9-1~debNu1), /opt/repo = nginx-debian-repo-tls13, /sync = rw dir
# with a test certificate c.pem + key k.pem (minimal images have no openssl binary).
# Installs nginx-full from the plain repo, dist-upgrades to +tls13, checks every module loads, serves TLS on
# :<port> (http) and :<port+1> (stream ssl), then waits for /sync/done so the host can run a TLS 1.3 client.
set -e; C=$1; PORT=${2:-8443}; export DEBIAN_FRONTEND=noninteractive
rm -f /etc/apt/sources.list.d/*; echo 'Acquire::Check-Valid-Until "false";' > /etc/apt/apt.conf.d/99archive
printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d; chmod 755 /usr/sbin/policy-rc.d
v() { dpkg-query -W -f='${Package}=${Version}\n' 'nginx*' 'libnginx-mod-*' 2>/dev/null | grep -v '=$' | sort; }
echo "deb [trusted=yes] file:/opt/repo-plain $C main deps" > /etc/apt/sources.list
apt-get update -qq 2>/dev/null; apt-get install -y -qq nginx-full >/tmp/l 2>&1 || { tail /tmp/l; exit 1; }
echo "[plain] $(v | grep -c .) packages, nginx-core $(dpkg-query -W -f='${Version}' nginx-core)"
echo "deb [trusted=yes] file:/opt/repo $C main deps" >> /etc/apt/sources.list
apt-get update -qq 2>/dev/null
apt-get dist-upgrade -y -qq -o Dpkg::Options::=--force-confold >/tmp/l 2>&1 || { tail -20 /tmp/l; exit 1; }
echo "[upgraded] $(v | grep -c +tls13) of $(v | grep -c .) packages are +tls13; not upgraded: $(v | grep -v +tls13 | tr '\n' ' ')"
nginx -V 2>&1 | grep -E 'version|built with'
echo "modules-enabled: $(ls /etc/nginx/modules-enabled | wc -l)"
sed -i '/listen \[::\]/d' /etc/nginx/sites-available/default; sed -i "s/listen 80 default_server/listen $((PORT+2)) default_server/" /etc/nginx/sites-available/default
mkdir -p /etc/nginx/ssl && cp /sync/c.pem /sync/k.pem /etc/nginx/ssl/
cat > /etc/nginx/conf.d/tls.conf <<S
server { listen $PORT ssl; http2 on; ssl_protocols TLSv1.2 TLSv1.3;
  ssl_certificate /etc/nginx/ssl/c.pem; ssl_certificate_key /etc/nginx/ssl/k.pem;
  add_header X-Proto \$ssl_protocol always; location / { echo "tls-ok"; } }
S
echo "stream { server { listen $((PORT+1)) ssl; ssl_certificate /etc/nginx/ssl/c.pem; ssl_certificate_key /etc/nginx/ssl/k.pem; return \"stream-\$ssl_protocol\n\"; } }" >> /etc/nginx/nginx.conf
nginx -t 2>&1 | tail -1; /etc/init.d/nginx start >/dev/null 2>&1 || nginx; sleep 1
echo "running: $(pidof nginx >/dev/null && echo yes || echo no)"
rm -f /sync/k.pem; touch /sync/ready; while [ ! -e /sync/done ]; do sleep 1; done
apt-get purge -y -qq 'nginx*' 'libnginx-mod-*' >/dev/null 2>&1; echo "purge ok, running: $(pidof nginx || echo no)"
