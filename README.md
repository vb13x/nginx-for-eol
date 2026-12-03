# nginx-for-eol: nginx 1.30.8 для Debian 8 / 9 / 10 (amd64)

Свіжий nginx (1.30.8, stable з nginx.org, підпис перевірено) зібраний для старих Debian: 8 jessie, 9 stretch, 10 buster.
Готові пакети лежать у каталозі [`packages/`](packages/), контрольні суми в `packages/SHA256SUMS`.

> **Disclaimer**
>
> This repository provides unofficial builds of NGINX Open Source for end-of-life Linux distributions.
> Packages are independently built and maintained to support legacy infrastructure.
>
> This project is not affiliated with, endorsed by, or supported by F5, Inc.
> NGINX is a registered trademark of F5, Inc.
>
> All third-party software is distributed under its respective license.

## Що є в `packages/`

| Файл | Що це |
|---|---|
| `repo-org/nginx-repo-<реліз>.tar.gz` | apt-репозиторій за схемою nginx.org: `nginx` + `nginx-module-*` + `nginx-dbg`, із залежностями (`deps`) для встановлення без інтернету |
| `repo-debian/nginx-debian-repo-<реліз>.tar.gz` | apt-репозиторій за схемою Debian: `nginx-common`, `nginx-core`, `nginx-light`, `nginx-full`, `nginx`, `libnginx-mod-*`, із залежностями |
| `standalone/nginx_1.30.8-1~<реліз>_amd64.deb` | один пакет «все в одному» |
| `lite/nginx-lite*_1.30.8-1~<реліз>_amd64.deb` | полегшена збірка та її додаткові модулі |
| `tls13/standalone/nginx_1.30.8-1+tls13~<реліз>_amd64.deb` | Debian 8/9: «все в одному» з TLS 1.3 (OpenSSL 3.5 вбудовано), див. [TLS 1.3](#tls-13-для-debian-8-і-9) |
| `tls13/repo-debian/nginx-debian-repo-tls13-<реліз>.tar.gz` | Debian 8/9: apt-репозиторій за схемою Debian з TLS 1.3 |
| `SHA256SUMS` | контрольні суми |

## Збірка

Потрібні Docker, gpg, curl і доступ до nginx.org та archive.debian.org.

```sh
./build-all.sh                 # усе
./build-all.sh debian lite     # лише вибрані: org, single, lite, debian
./build-all.sh single-tls13 debian-tls13   # TLS 1.3 для jessie/stretch (не входить у «усе»)
```

Результат з'явиться в `dist/` разом з `SHA256SUMS` і `BUILDINFO-*.txt` (nginx -V та версії build-залежностей).
Про перевірку підписів, ізоляцію, відтворюваність і відповідність оригінальному nginx див. [docs/SECURITY.md](docs/SECURITY.md). Сорці nginx і Debian-пакування (`nginx_1.18.0-6.1+deb11u3.debian.tar.xz`) завантажуються автоматично
й перевіряються за `scripts/sources.sha256`. Старий apt у jessie не вміє HTTPS, тому `scripts/proxy.py` піднімає локальний
HTTP-релей на `127.0.0.1:8080` до `https://archive.debian.org`.

| Каталог | Що збирає |
|---|---|
| `scripts/org/` | схема nginx.org (`build.sh` + `mkrepo.sh`), standalone-пакет (`build-single.sh`), тести |
| `scripts/lite/` | `nginx-lite` і модулі до нього |
| `scripts/debian/` | схема Debian (`build-debian.sh` + `mkrepo-debian.sh`), тест оновлення поверх штатного nginx |
| `scripts/files/` | конфіги, systemd/init.d, maintainer-скрипти для схеми nginx.org і lite |

---

Кожен архів `nginx-repo-<реліз>.tar.gz` містить локальний apt-репозиторій:

- компонент `main`: `nginx`, `nginx-module-xslt`, `nginx-module-image-filter`, `nginx-module-geoip`, `nginx-dbg`
- компонент `deps`: усі залежності з архіву Debian, яких немає на мінімальній системі (libssl, libgd3, libxslt, logrotate тощо), тож встановлення працює без інтернету

Окремо в цьому ж каталозі лежать standalone-пакети `nginx_1.30.8-1~<реліз>_amd64.deb`: один пакет «все в одному»
(xslt, image_filter, geoip вбудовані в бінарник). Встановлення: `dpkg -i nginx_*.deb && apt-get -f install`
(залежності беруться з дзеркал Debian). Не змішуйте його з пакетами з репозиторію: версія однакова, а вміст різний.

## Встановлення з репозиторію (приклад для Debian 9 stretch)

```sh
tar xzf nginx-repo-stretch.tar.gz -C /opt            # -> /opt/nginx-repo
echo "deb [trusted=yes] file:/opt/nginx-repo stretch main deps" > /etc/apt/sources.list.d/nginx-local.list
apt-get update
apt-get install nginx                                # лише ядро
apt-get install nginx-module-geoip nginx-module-xslt nginx-module-image-filter   # за потреби
```

Для jessie / buster замініть `stretch` на `jessie` / `buster`. Каталог `nginx-repo` можна також віддавати по HTTP
(`deb [trusted=yes] http://ваш-сервер/nginx-repo stretch main deps`). Репозиторій не підписаний, звідси `[trusted=yes]`.

## Примітки

- Модулі вмикаються автоматично симлінком `/etc/nginx/modules-enabled/50-<пакет>.conf`; при видаленні пакета симлінк прибирається.
- Конфіги сайтів: `/etc/nginx/conf.d/*.conf` (як у пакетах nginx.org). Старі `sites-enabled/` від штатного nginx Debian не підключаються.
- OpenSSL системний: jessie 1.0.1t (без ALPN, тож браузери не використають HTTP/2 по TLS; без TLS 1.3), stretch 1.1.0l (без TLS 1.3), buster 1.1.1n.
- Для модуля GeoIP потрібні бази (пакет `geoip-database` з Debian або власні файли .dat).

## Полегшена збірка (nginx-lite)

Окремі standalone-пакети `nginx-lite` для jessie / stretch / buster (репозиторій для них не робився).

- **Ядро `nginx-lite`**: SSL, HTTP/2, basic auth, realip, sub, gzip_static, gunzip, secure_link, slice, stub_status, addition, random_index, threads, file-aio.
- **Прибрано**: auth_request, mail, xslt, image_filter, geoip (у ядрі), flv, mp4, dav, autoindex.
- **Додаткові пакети** (ставляться лише вручну):
  - `nginx-lite-module-stream`: TCP/UDP-проксі (stream, з ssl, ssl_preread, realip)
  - `nginx-lite-module-geoip`: GeoIP legacy для http
  - `nginx-lite-module-stream-geoip`: GeoIP legacy для stream (потребує nginx-lite-module-stream)
  - `nginx-lite-dbg`: debug-символи

Встановлення (приклад для buster):
```sh
dpkg -i nginx-lite_1.30.8-1~buster_amd64.deb && apt-get -f install
dpkg -i nginx-lite-module-geoip_1.30.8-1~buster_amd64.deb && apt-get -f install   # за потреби
```
Для GeoIP потрібні бази, наприклад пакет `geoip-database`. `nginx-lite` конфліктує з `nginx`, тож на сервері має бути щось одне.

## Репозиторій за схемою Debian: `nginx-debian-repo-<реліз>.tar.gz`

Той самий nginx 1.30.8, але розбитий на пакети так, як у Debian (схема Debian 11): конфіги, init-скрипт,
systemd-юніт і logrotate узяті з офіційного Debian-пакета nginx 1.18.0-6.1+deb11u3.

| Пакет | Що це |
|---|---|
| `nginx-common` | `/etc/nginx` (sites-available/sites-enabled, snippets, modules-enabled, conf.d), init.d, systemd, logrotate, ufw; користувач `www-data` |
| `nginx-core` | бінарник із стандартними модулями; тягне libnginx-mod-http-geoip, -image-filter, -xslt-filter, -mail, -stream, -stream-geoip |
| `nginx-light` | мінімальний бінарник; тягне libnginx-mod-http-echo |
| `nginx-full` | метапакет: nginx-core + сторонні модулі auth-pam, dav-ext, echo, geoip2, subs-filter, upstream-fair, stream-geoip2 |
| `nginx` | метапакет: ставить nginx-core (або залишає вже встановлений full/light) |
| `libnginx-mod-*` | динамічні модулі; додатково є http-fancyindex і http-cache-purge |

Версії мають вигляд `1.30.8-1~deb8u1` / `~deb9u1` / `~deb10u1`, тобто вищі за штатні Debian, тому `apt-get dist-upgrade`
оновлює штатний nginx (nginx-full + nginx-common + libnginx-mod-*) на цей. Перевірено на Debian 8, 9, 10: оновлення поверх
штатного nginx, `nginx -t` з усіма модулями, бінарне оновлення без зупинки (`/etc/init.d/nginx upgrade`).

```sh
tar xzf nginx-debian-repo-buster.tar.gz -C /opt      # -> /opt/nginx-debian-repo
echo "deb [trusted=yes] file:/opt/nginx-debian-repo buster main deps" > /etc/apt/sources.list.d/nginx-debian-local.list
apt-get update
apt-get install nginx            # нова установка: nginx-core
apt-get dist-upgrade             # або оновлення штатного nginx-full
```

Примітки:
- Не змішуйте з репозиторієм за схемою nginx.org (`nginx-repo-*`): у них однакові шляхи файлів.
- Немає `nginx-extras` (lua, nchan, perl тощо).
- Модуль http-geoip2 підправлений під nginx ≥ 1.23. На Debian 8 бібліотека libmaxminddb узята з jessie-backports (є в `deps`).
- Як і в штатному Debian, сайт за замовчуванням слухає `[::]:80`: на сервері без IPv6 приберіть цей рядок.

## TLS 1.3 для Debian 8 і 9

Системний OpenSSL у jessie (1.0.1t) і stretch (1.1.0l) не вміє TLS 1.3, а jessie ще й ALPN (тому браузери там не
використовують HTTP/2). Для цих двох релізів є окремі збірки, у які статично вбудовано **OpenSSL 3.5.10 LTS**
(`--with-openssl`, підпис тарбола перевіряється ключем із `scripts/keys-openssl/`). Системний libssl не використовується.
Усі пакети мають примітку `+tls13` у версії й назві файлу: `1.30.8-1+tls13~jessie`, `1.30.8-1+tls13~deb8u1` тощо.
Такі версії вищі за `1.30.8-1~…`, тож звичайні збірки оновлюються на них.

| Файл | Що це |
|---|---|
| `packages/tls13/standalone/nginx_1.30.8-1+tls13~<реліз>_amd64.deb` | «все в одному», як `standalone/`, плюс HTTP/3 |
| `packages/tls13/repo-debian/nginx-debian-repo-tls13-<реліз>.tar.gz` | схема Debian: `nginx-common`, `nginx-core`, `nginx-light`, `nginx-full`, `nginx`, усі 15 `libnginx-mod-*`, плюс `deps` |

У репозиторії модулі зібрані разом із тим самим бінарником і мають окремий ABI (`nginx-abi-1.30.8-1+tls13`), тож
модулі зі звичайного репозиторію з ними не змішаються.

```sh
tar xzf nginx-debian-repo-tls13-stretch.tar.gz -C /opt      # -> /opt/nginx-debian-repo-tls13
echo "deb [trusted=yes] file:/opt/nginx-debian-repo-tls13 stretch main deps" > /etc/apt/sources.list.d/nginx-tls13.list
apt-get update
apt-get dist-upgrade       # штатний nginx або 1.30.8-1~deb9u1 -> 1.30.8-1+tls13~deb9u1
```

Перевірено в контейнерах jessie і stretch:
- чисте встановлення `nginx`, `nginx-full`, `nginx-light` (`scripts/debian/test-debian.sh <реліз> clean`);
- `dist-upgrade` зі штатного Debian nginx-full (`… upgrade`) і з `1.30.8-1~debNu1` (`scripts/debian/test-debian-tls13.sh`):
  усі 16 пакетів стали `+tls13`, `nginx -t` з 13 модулями проходить;
- клієнт OpenSSL 3 з хоста: TLS 1.3 + ALPN h2 на http, TLS 1.3 у stream-ssl; TLS 1.2 також працює, а системний
  curl (OpenSSL 1.0.x) підключається по TLS 1.2;
- standalone-пакет: `scripts/org/test-tls13.sh`.

Примітки:
- OpenSSL читає системний `/etc/ssl/openssl.cnf` і `/etc/ssl/certs` (`--openssldir=/usr/lib/ssl`).
- Оновлення безпеки OpenSSL від Debian на ці пакети не діють: з новим релізом OpenSSL 3.5.x змініть `OSSL` у `build-all.sh`,
  рядок у `scripts/sources.sha256` і перезберіть.
- HTTP/3 (`listen … quic`) у standalone: конфіг приймається, реальним HTTP/3-клієнтом не перевірявся.
- Для buster окремої збірки немає: там уже OpenSSL 1.1.1n з TLS 1.3.
