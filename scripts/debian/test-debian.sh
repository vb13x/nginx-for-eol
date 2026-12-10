# test-debian.sh <codename> clean|upgrade
set -e; C=$1; MODE=$2; export DEBIAN_FRONTEND=noninteractive
SEC=$C/updates; [ $C = bullseye ] && SEC=$C-security
rm -f /etc/apt/sources.list.d/*
# test kernel has no IPv6: block auto-start during install, drop [::] listens, then start by hand
printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d; chmod 755 /usr/sbin/policy-rc.d
nov6() { sed -i '/listen \[::\]/d' /etc/nginx/sites-available/default; }
svc() { /etc/init.d/nginx "$@" >/dev/null 2>&1 || echo "init.d $* FAILED"; sleep 1; }
echo 'Acquire::Check-Valid-Until "false";' > /etc/apt/apt.conf.d/99archive
hit() { exec 3<>/dev/tcp/127.0.0.1/80 && printf 'GET / HTTP/1.0\r\nHost: x\r\n\r\n' >&3 && head -1 <&3; exec 3<&-; }
v() { dpkg-query -W -f='${Package} ${Version}\n' 'nginx*' 'libnginx-mod-*' 2>/dev/null | awk '$2!=""' | tr '\n' ';'; echo; }
LOCAL="deb [trusted=yes] file:/opt/repo $C main deps"
if [ $MODE = clean ]; then
  echo "$LOCAL" > /etc/apt/sources.list; apt-get update -qq 2>/dev/null
  apt-get install -y -qq nginx >/tmp/l 2>&1 || { tail /tmp/l; exit 1; }
  echo "[nginx] $(v)"; ls /etc/nginx/sites-enabled/ /etc/nginx/modules-enabled/ | tr '\n' ' '; echo
  nov6; svc start; echo "running: $(pidof nginx >/dev/null && echo yes || echo no)"; hit
  apt-get install -y -qq nginx-full >/tmp/l 2>&1 || { tail /tmp/l; exit 1; }; echo "[full] modules-enabled: $(ls /etc/nginx/modules-enabled | wc -l)"; nginx -t 2>&1 | tail -1; svc restart; hit
  printf 'server { listen 8081; location /e { echo "echo-ok"; } }\n' > /etc/nginx/conf.d/echo.conf
  svc reload; exec 4<>/dev/tcp/127.0.0.1/8081; printf 'GET /e HTTP/1.0\r\n\r\n' >&4; tail -1 <&4; exec 4<&-
  apt-get install -y -qq nginx-light >/tmp/l 2>&1 || { tail /tmp/l; exit 1; }
  echo "[light] $(v)"; nginx -t 2>&1 | tail -1; svc start; exec 4<>/dev/tcp/127.0.0.1/8081; printf 'GET /e HTTP/1.0\r\n\r\n' >&4; tail -1 <&4; exec 4<&-
  apt-get purge -y -qq 'nginx*' 'libnginx-mod-*' >/dev/null 2>&1; echo "after purge: $(ls /etc/nginx 2>/dev/null | wc -l) files in /etc/nginx, running: $(pidof nginx || echo no)"
else
  printf 'deb http://127.0.0.1:8080/debian %s main\ndeb http://127.0.0.1:8080/debian-security %s main\n' $C $SEC > /etc/apt/sources.list
  apt-get update -qq 2>/dev/null; apt-get install -y -qq nginx iproute2 >/tmp/l 2>&1 || { tail /tmp/l; exit 1; }
  nov6; svc start; echo "[stock] $(v)"; hit; echo "stock pid $(cat /run/nginx.pid)"
  echo "$LOCAL" >> /etc/apt/sources.list; apt-get update -qq 2>/dev/null
  apt-get dist-upgrade -y -qq -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold >/tmp/l 2>&1 || { tail -20 /tmp/l; exit 1; }
  echo "[upgraded] $(v)"; nginx -v 2>&1; nginx -t 2>&1 | tail -1; ls /etc/nginx/modules-enabled | tr '\n' ' '; echo
  svc upgrade; echo "running: $(pidof nginx >/dev/null && echo yes || echo no), pid $(cat /run/nginx.pid)"; hit
  printf 'GET / HTTP/1.0\r\n\r\n' | (exec 3<>/dev/tcp/127.0.0.1/80; cat >&3; cat <&3) | grep -i '^Server'
fi
