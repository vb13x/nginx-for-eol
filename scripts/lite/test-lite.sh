set -e; C=$1; export DEBIAN_FRONTEND=noninteractive
printf 'deb http://127.0.0.1:8080/debian %s main\ndeb http://127.0.0.1:8080/debian-security %s/updates main\n' $C $C > /etc/apt/sources.list
echo 'Acquire::Check-Valid-Until "false";' > /etc/apt/apt.conf.d/99archive
apt-get update -qq >/dev/null; apt-get install -y -qq curl openssl procps geoip-database >/dev/null 2>&1
dpkg -i /out/nginx-lite_*~${C}_amd64.deb /out/nginx-lite-module-*~${C}_amd64.deb >/tmp/i.log 2>&1 || apt-get -f install -y -qq >>/tmp/i.log 2>&1
dpkg -l 'nginx*' | awk '/^ii/{print $2,$3}'
nginx -V 2>&1 | tr ' ' '\n' | grep -E 'mail|xslt|image|geoip|flv|mp4|dav|autoindex|auth_request|stream' | tr '\n' ' '; echo
openssl req -x509 -newkey rsa:2048 -nodes -subj /CN=localhost -keyout /etc/nginx/k.pem -out /etc/nginx/c.pem -days 1 2>/dev/null
printf 'admin:%s\n' "$(openssl passwd -apr1 secret)" > /etc/nginx/htpasswd
sed -i 's/listen       80;/listen 8088;/; s/listen  \[::\]:80;//' /etc/nginx/conf.d/default.conf
cat > /etc/nginx/conf.d/t.conf <<S
server { listen 8443 ssl; http2 on; ssl_certificate /etc/nginx/c.pem; ssl_certificate_key /etc/nginx/k.pem;
  location / { root /usr/share/nginx/html; auth_basic "x"; auth_basic_user_file /etc/nginx/htpasswd; } }
S
printf 'geoip_country /usr/share/GeoIP/GeoIP.dat;\n' > /etc/nginx/conf.d/geo.conf
ls /etc/nginx/modules-enabled/ | tr '\n' ' '; echo
printf 'stream { geoip_country /usr/share/GeoIP/GeoIP.dat; server { listen 9000; proxy_pass 127.0.0.1:8088; } }\n' > /etc/nginx/stream.conf; echo 'include /etc/nginx/stream.conf;' >> /etc/nginx/nginx.conf
nginx -t 2>&1 | tail -1; nginx; sleep 1
curl -s http://127.0.0.1:8088/ | grep -o '<title>.*</title>'
curl -sk -o /dev/null -w 'https no-auth %{http_code}\n' https://127.0.0.1:8443/
curl -sk -u admin:secret -o /dev/null -w 'https basic-auth %{http_code}\n' https://127.0.0.1:8443/
curl -s -o /dev/null -w 'stream proxy %{http_code}\n' http://127.0.0.1:9000/
nginx -s stop; sleep 1; sed -i '/stream.conf/d' /etc/nginx/nginx.conf
rm /etc/nginx/conf.d/geo.conf; apt-get remove -y -qq nginx-lite-module-stream nginx-lite-module-geoip >/dev/null 2>&1; echo "left in modules-enabled: $(ls /etc/nginx/modules-enabled/ | wc -l)"; nginx -t 2>&1 | tail -1
apt-get purge -y -qq 'nginx-lite*' >/dev/null 2>&1 && echo purge ok
