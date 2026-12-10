set -e
C=$1
printf 'deb http://127.0.0.1:8080/debian %s main\ndeb http://127.0.0.1:8080/debian-security %s/updates main\n' $C $C > /etc/apt/sources.list
echo 'Acquire::Check-Valid-Until "false";' > /etc/apt/apt.conf.d/99archive
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null
apt-get install -y -qq curl openssl procps >/dev/null; dpkg -i /out/nginx_1.30.9-1~${C}_amd64.deb >/tmp/inst.log 2>&1 || apt-get -f install -y -qq >>/tmp/inst.log 2>&1; dpkg -s nginx | grep -E "^(Status|Version)"
mkdir -p /etc/nginx/ssl && openssl req -x509 -newkey rsa:2048 -nodes -subj /CN=localhost -keyout /etc/nginx/ssl/k.pem -out /etc/nginx/ssl/c.pem -days 1 2>/dev/null
cat > /etc/nginx/conf.d/ssl.conf <<S
server { listen 8443 ssl; http2 on; ssl_certificate /etc/nginx/ssl/c.pem; ssl_certificate_key /etc/nginx/ssl/k.pem; location / { root /usr/share/nginx/html; } }
S
sed -i 's/listen       80;/listen 8088;/; s/listen  \[::\]:80;//' /etc/nginx/conf.d/default.conf
nginx -t 2>&1
pgrep nginx >/dev/null || nginx
sleep 1
curl -s http://127.0.0.1:8088/ | grep -o '<title>.*</title>'
curl -sk -o /dev/null -w 'https %{http_code} %{http_version}\n' https://127.0.0.1:8443/
ps -o user= -C nginx | sort | uniq -c
nginx -s stop; sleep 1
apt-get purge -y -qq nginx >/dev/null 2>&1 && echo "purge ok"
