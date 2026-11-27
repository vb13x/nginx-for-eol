set -e; C=$1; export DEBIAN_FRONTEND=noninteractive
rm -f /etc/apt/sources.list.d/*
echo "deb [trusted=yes] file:/opt/nginx-repo $C main deps" > /etc/apt/sources.list   # offline: only our repo
apt-get update -qq 2>&1 | grep -v '^W' || true
apt-get install -y -qq nginx nginx-module-xslt nginx-module-image-filter nginx-module-geoip nginx-dbg > /tmp/i.log 2>&1 || { tail -15 /tmp/i.log; exit 1; }
dpkg -l 'nginx*' | awk '/^ii/{print $2,$3}'
ls -l /etc/nginx/modules-enabled/ | tail -n +2 | awk "{print \$9,\$10,\$11}"
printf "<xsl:stylesheet version=\"1.0\" xmlns:xsl=\"http://www.w3.org/1999/XSL/Transform\"/>\n" > /etc/nginx/t.xsl
cat > /etc/nginx/conf.d/mods.conf <<S
geoip_country /usr/share/GeoIP/GeoIP.dat;
server { listen 8089; location /img { image_filter resize 100 100; } location /x { xslt_stylesheet /etc/nginx/t.xsl; } }
S
[ -f /usr/share/GeoIP/GeoIP.dat ] || sed -i '/geoip_country/d' /etc/nginx/conf.d/mods.conf
sed -i 's/listen       80;/listen 8088;/; s/listen  \[::\]:80;//' /etc/nginx/conf.d/default.conf
nginx -t 2>&1 | tail -1
nginx; sleep 1; exec 3<>/dev/tcp/127.0.0.1/8088; printf 'GET / HTTP/1.0\r\n\r\n' >&3; head -1 <&3
nginx -s stop; sleep 1
apt-get remove -y -qq nginx-module-xslt >/dev/null 2>&1; ls /etc/nginx/modules-enabled/
apt-get purge -y -qq 'nginx*' >/dev/null 2>&1 && echo purge ok
