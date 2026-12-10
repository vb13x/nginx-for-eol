# nginx-for-eol: nginx 1.30.9 для Debian 8 / 9 / 10 / 11 (amd64)

Свіжий nginx (1.30.9, stable з nginx.org, підпис перевірено) зібраний для старих Debian: 8 jessie, 9 stretch, 10 buster, 11 bullseye
(Debian 11 лише в репозиторії за схемою Debian).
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

## Що нового в 1.30.9

nginx 1.30.9 (09.12.2026) закриває шість вразливостей: CVE-2026-137663 (use-after-free при discard тіла запиту з підзапитом),
CVE-2026-141128 (segfault з TLSv1.3 у keepalive), CVE-2026-141132 (переповнення буфера з `underscores_in_headers` до
FastCGI/SCGI/uwsgi), CVE-2026-141133 (витік пам'яті через `$document_root`), CVE-2026-141135 (HTTP/3 + OCSP),
CVE-2026-141138 (ngx_http_mp4_module). Оновлення з 1.30.8: `apt-get update && apt-get dist-upgrade` з новим
архівом репозиторію або `dpkg -i` нового standalone-пакета. Пакети 1.30.8 лишаються в історії git.

## Що є в `packages/`

| Файл | Що це |
|---|---|
| `repo-org/nginx-repo-<реліз>.tar.gz` | apt-репозиторій за схемою nginx.org: `nginx` + `nginx-module-*` + `nginx-dbg`, із залежностями (`deps`) для встановлення без інтернету |
| `repo-debian/nginx-debian-repo-<реліз>.tar.gz` | apt-репозиторій за схемою Debian: `nginx-common`, `nginx-core`, `nginx-light`, `nginx-full`, `nginx`, `libnginx-mod-*`, із залежностями |
| `standalone/nginx_1.30.9-1~<реліз>_amd64.deb` | один пакет «все в одному» |
| `lite/nginx-lite*_1.30.9-1~<реліз>_amd64.deb` | полегшена збірка та її додаткові модулі |
| `tls13/standalone/nginx_1.30.9-1+tls13~<реліз>_amd64.deb` | Debian 8/9: «все в одному» з TLS 1.3 (OpenSSL 3.5 вбудовано), див. [TLS 1.3](#tls-13-для-debian-8-і-9) |
| `tls13/repo-debian/nginx-debian-repo-tls13-<реліз>.tar.gz` | Debian 8/9: apt-репозиторій за схемою Debian з TLS 1.3 |
| `SHA256SUMS` | контрольні суми |

## Збірка

Потрібні Docker, gpg, curl і доступ до nginx.org та archive.debian.org.

```sh
./build-all.sh                 # усе
./build-all.sh debian lite     # лише вибрані: org, single, lite, debian
./build-all.sh single-tls13 debian-tls13   # TLS 1.3 для jessie/stretch (не входить у «усе»)
./build-all.sh --sign-key KEYID debian   # з підписом репозиторію, див. нижче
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

Окремо в цьому ж каталозі лежать standalone-пакети `nginx_1.30.9-1~<реліз>_amd64.deb`: один пакет «все в одному»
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
(`deb [trusted=yes] http://ваш-сервер/nginx-repo stretch main deps`). Архіви не підписані, звідси `[trusted=yes]`; як підписати своїм ключем, див. [Підпис репозиторію](#підпис-репозиторію-замість-trustedyes).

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
dpkg -i nginx-lite_1.30.9-1~buster_amd64.deb && apt-get -f install
dpkg -i nginx-lite-module-geoip_1.30.9-1~buster_amd64.deb && apt-get -f install   # за потреби
```
Для GeoIP потрібні бази, наприклад пакет `geoip-database`. `nginx-lite` конфліктує з `nginx`, тож на сервері має бути щось одне.

## Репозиторій за схемою Debian: `nginx-debian-repo-<реліз>.tar.gz`

Той самий nginx 1.30.9, але розбитий на пакети так, як у Debian (схема Debian 11): конфіги, init-скрипт,
systemd-юніт і logrotate узяті з офіційного Debian-пакета nginx 1.18.0-6.1+deb11u3.

| Пакет | Що це |
|---|---|
| `nginx-common` | `/etc/nginx` (sites-available/sites-enabled, snippets, modules-enabled, conf.d), init.d, systemd, logrotate, ufw; користувач `www-data` |
| `nginx-core` | бінарник із стандартними модулями; тягне libnginx-mod-http-geoip, -image-filter, -xslt-filter, -mail, -stream, -stream-geoip |
| `nginx-light` | мінімальний бінарник; тягне libnginx-mod-http-echo |
| `nginx-full` | метапакет: nginx-core + сторонні модулі auth-pam, dav-ext, echo, geoip2, subs-filter, upstream-fair, stream-geoip2 |
| `nginx` | метапакет: ставить nginx-core (або залишає вже встановлений full/light) |
| `libnginx-mod-*` | динамічні модулі; додатково є http-fancyindex і http-cache-purge |

Версії мають вигляд `1.30.9-1~deb8u1` / `~deb9u1` / `~deb10u1` / `~deb11u1`, тобто вищі за штатні Debian, тому `apt-get dist-upgrade`
оновлює штатний nginx (nginx-full + nginx-common + libnginx-mod-*) на цей. Перевірено на Debian 8, 9, 10, 11: оновлення поверх
штатного nginx, `nginx -t` з усіма модулями, бінарне оновлення без зупинки (`/etc/init.d/nginx upgrade`).

```sh
tar xzf nginx-debian-repo-buster.tar.gz -C /opt      # -> /opt/nginx-debian-repo
echo "deb [trusted=yes] file:/opt/nginx-debian-repo buster main deps" > /etc/apt/sources.list.d/nginx-debian-local.list
apt-get update
apt-get install nginx            # нова установка: nginx-core
apt-get dist-upgrade             # або оновлення штатного nginx-full
```

Примітки:
- Debian 11 bullseye (`nginx-debian-repo-bullseye.tar.gz`, додано 2026-12-08): є лише в цій схемі (без nginx.org-схеми,
  standalone і lite). OpenSSL системний 1.1.1w, тож TLS 1.3 і HTTP/2 (ALPN) працюють. Перевірено: нова установка
  (nginx → nginx-full → nginx-light, purge) і `dist-upgrade` поверх штатного 1.18.0-6.1+deb11u8 з бінарним оновленням
  без зупинки. Для bullseye security-репозиторій називається `bullseye-security` (а не `bullseye/updates`).
- Не змішуйте з репозиторієм за схемою nginx.org (`nginx-repo-*`): у них однакові шляхи файлів.
- Немає `nginx-extras` (lua, nchan, perl тощо).
- Модуль http-geoip2 підправлений під nginx ≥ 1.23. На Debian 8 бібліотека libmaxminddb узята з jessie-backports (є в `deps`).
- Як і в штатному Debian, сайт за замовчуванням слухає `[::]:80`: на сервері без IPv6 приберіть цей рядок.

## TLS 1.3 для Debian 8 і 9

Системний OpenSSL у jessie (1.0.1t) і stretch (1.1.0l) не вміє TLS 1.3, а jessie ще й ALPN (тому браузери там не
використовують HTTP/2). Для цих двох релізів є окремі збірки, у які статично вбудовано **OpenSSL 3.5.10 LTS**
(`--with-openssl`, підпис тарбола перевіряється ключем із `scripts/keys-openssl/`). Системний libssl не використовується.
Усі пакети мають примітку `+tls13` у версії й назві файлу: `1.30.9-1+tls13~jessie`, `1.30.9-1+tls13~deb8u1` тощо.
Такі версії вищі за `1.30.9-1~…`, тож звичайні збірки оновлюються на них.

| Файл | Що це |
|---|---|
| `packages/tls13/standalone/nginx_1.30.9-1+tls13~<реліз>_amd64.deb` | «все в одному», як `standalone/`, плюс HTTP/3 |
| `packages/tls13/repo-debian/nginx-debian-repo-tls13-<реліз>.tar.gz` | схема Debian: `nginx-common`, `nginx-core`, `nginx-light`, `nginx-full`, `nginx`, усі 15 `libnginx-mod-*`, плюс `deps` |

У репозиторії модулі зібрані разом із тим самим бінарником і мають окремий ABI (`nginx-abi-1.30.9-1+tls13`), тож
модулі зі звичайного репозиторію з ними не змішаються.

```sh
tar xzf nginx-debian-repo-tls13-stretch.tar.gz -C /opt      # -> /opt/nginx-debian-repo-tls13
echo "deb [trusted=yes] file:/opt/nginx-debian-repo-tls13 stretch main deps" > /etc/apt/sources.list.d/nginx-tls13.list
apt-get update
apt-get dist-upgrade       # штатний nginx або 1.30.9-1~deb9u1 -> 1.30.9-1+tls13~deb9u1
```

Підпис GPG працює так само, як для інших репозиторіїв (див. [Підпис репозиторію](#підпис-репозиторію-замість-trustedyes)):
`./build-all.sh --sign-key KEYID debian-tls13` або для готового архіву `scripts/sign-repo.sh KEYID /opt/nginx-debian-repo-tls13`.
Тоді `[trusted=yes]` не потрібен (перевірено на jessie і stretch з RSA-ключем).

Перевірено в контейнерах jessie і stretch:
- чисте встановлення `nginx`, `nginx-full`, `nginx-light` (`scripts/debian/test-debian.sh <реліз> clean`);
- `dist-upgrade` зі штатного Debian nginx-full (`… upgrade`) і з `1.30.9-1~debNu1` (`scripts/debian/test-debian-tls13.sh`):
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

## Підпис репозиторію (замість `[trusted=yes]`)

Готові архіви в `packages/` не підписані. Підписати репозиторій можна власним GPG-ключем: тоді клієнти
перевіряють `Release` (а через нього SHA256 кожного `Packages` і кожного `.deb`) і `[trusted=yes]` не потрібен.

**Що саме підписується.** Лише файл `dists/<реліз>/Release`: у ньому SHA256 (а також MD5/SHA1 для сумісності)
файлів `Packages`/`Packages.gz`, а в `Packages` записано SHA256 кожного `.deb`. Тобто підпис одного `Release`
захищає весь ланцюжок. Самі `.deb` окремо не підписуються (як і в Debian). З'являються три файли:

| Файл | Як створюється | Хто читає |
|---|---|---|
| `dists/<реліз>/InRelease` | `gpg --clearsign` (Release з вбудованим підписом) | apt на всіх трьох релізах, у першу чергу |
| `dists/<реліз>/Release.gpg` | `gpg -abs` (окремий підпис до `Release`) | запасний варіант для старого apt |
| `key.gpg` у корені репо | `gpg --export` (лише **публічний** ключ) | кладеться на клієнти |

Хеш підпису SHA256 (`--digest-algo SHA256`). Після створення обидва підписи перевіряються `gpgv` проти
експортованого `key.gpg`, тобто так само, як це зробить apt.

### Ключ

Скрипти **не створюють, не зберігають і не копіюють приватний ключ**: використовується ключ, який уже є у вашому
`~/.gnupg` (або `$GNUPGHOME`), пароль запитує gpg-agent як зазвичай. Приватний ключ краще тримати на машині,
де ви підписуєте (або на смарткартці/YubiKey), а не на сервері з репозиторієм і не в git.

Для Debian 8 потрібен **RSA**-ключ: gpgv 1.4 у jessie не перевіряє ed25519 (скрипт відмовиться підписувати jessie
таким ключем). Створити ключ (один раз, на своїй машині):
```sh
gpg --quick-gen-key "nginx-for-eol repo <you@example.com>" rsa4096 sign 5y
gpg --list-secret-keys --keyid-format long      # KEYID або відбиток
```

### Як підписати

```sh
./build-all.sh --sign-key KEYID debian           # або: SIGN_KEY=KEYID ./build-all.sh
```
`--sign-key` підписує репозиторії `org`, `debian` і `debian-tls13` (`./build-all.sh --sign-key KEYID debian-tls13`), кладе `key.gpg` у кожен `.tar.gz`. Ключ перевіряється
на початку, а не після збірки. Під `sudo`, якщо в root немає ключа, gpg запускається від `$SUDO_USER`.
Без `--sign-key` усе як раніше: репозиторій не підписаний.

Підписати вже зібраний або розпакований репозиторій:
```sh
scripts/sign-repo.sh KEYID /opt/nginx-debian-repo                                # усі dists/*
scripts/debian/mkrepo-debian.sh buster sign --sign-key KEYID --repo /opt/nginx-debian-repo   # один реліз
```
Крок `index` (перегенерація `Release`) видаляє старі `InRelease`/`Release.gpg`, бо вони вже не відповідають
новому `Release`: після оновлення пакетів репозиторій треба підписати знову.

### Клієнти

Покладіть `key.gpg` на сервер (з архіву, `scp` або `wget http://repo.example.com/nginx-debian-repo/key.gpg`) і
**перевірте відбиток** (`gpg --show-keys key.gpg` на своїй машині) перед тим, як довіряти йому.

Debian 8 jessie:
```sh
apt-key add key.gpg                     # або: cp key.gpg /etc/apt/trusted.gpg.d/nginx-for-eol.gpg
echo "deb http://repo.example.com/nginx-debian-repo jessie main deps" > /etc/apt/sources.list.d/nginx-for-eol.list
apt-get update
```

Debian 9 stretch / 10 buster / 11 bullseye (тут `apt-key add` без пакета `gnupg` не працює, а в мінімальній системі його немає;
`signed-by` обмежує ключ лише цим репозиторієм):
```sh
cp key.gpg /usr/share/keyrings/nginx-for-eol.gpg
echo "deb [signed-by=/usr/share/keyrings/nginx-for-eol.gpg] http://repo.example.com/nginx-debian-repo buster main deps" \
  > /etc/apt/sources.list.d/nginx-for-eol.list
apt-get update
```
(`apt-key add key.gpg` теж працює, якщо встановлено `gnupg`; `cp key.gpg /etc/apt/trusted.gpg.d/nginx-for-eol.gpg` теж.)

Без підпису, як раніше: `deb [trusted=yes] http://repo.example.com/nginx-debian-repo buster main deps`
(або `file:/opt/nginx-debian-repo`). `[trusted=yes]` працює і з підписаним репо, але тоді підпис не перевіряється.

Перевірено в контейнерах jessie (apt 1.0.9, gpgv 1.4.18), stretch (apt 1.4.11) і buster (apt 1.8.2) для
`http://` і `file:`: без ключа `apt-get update` дає `NO_PUBKEY` і встановлення відмовляє; з `apt-key add` (jessie),
`trusted.gpg.d` і `signed-by` (stretch/buster) оновлення без попереджень і пакети ставляться.

### Хостинг по HTTP

apt у jessie не вміє HTTPS без `apt-transport-https` (у stretch теж потрібен цей пакет), а сертифікати та OpenSSL
там застарілі, тому найпростіше віддавати репозиторій по **звичайному HTTP**. Цілісність при цьому забезпечує підпис:
підмінений `.deb` або `Packages` apt відкине. HTTP не приховує, які пакети ви качаєте, але для публічних пакетів це не страшно.
Саме тому на HTTP варто підписувати, а не ставити `[trusted=yes]`.

Віддати можна будь-яким веб-сервером, достатньо статичних файлів. Наприклад nginx:
```nginx
server {
    listen 80;
    server_name repo.example.com;
    root /srv/apt;               # /srv/apt/nginx-debian-repo/{dists,pool,key.gpg}
    location / { autoindex off; }
}
```

**Cloudflare R2 зі своїм доменом** (не перевірялося з цього середовища, налаштування за документацією Cloudflare):
1. Створіть bucket, у *Settings → Public access → Custom Domains* підключіть домен, наприклад `repo.example.com`
   (домен має бути в Cloudflare). Адреса `*.r2.dev` для продакшну не призначена, використовуйте свій домен.
2. Перевірте, що **Always Use HTTPS** (*SSL/TLS → Edge Certificates*, діє на всю зону) вимкнено або для
   `repo.example.com` зроблено виняток правилом. Інакше Cloudflare відповість на `http://` редиректом на `https://`, і старий apt не
   оновиться. HSTS для цього домену теж не вмикайте.
3. Кешування: файли в `pool/` не змінюються, а `dists/` змінюються при кожному оновленні. Додайте Cache Rule
   «Bypass cache» (або короткий TTL) для `/*/dists/*` і `key.gpg`, інакше клієнти можуть отримати новий `InRelease`
   і старий `Packages` (`Hash Sum mismatch`).
4. Завантаження (S3 API, ключі з *R2 → Manage API tokens*), спершу `pool/`, потім `dists/`, щоб клієнти не побачили
   `Packages` з пакетами, яких ще немає:
   ```sh
   export AWS_ACCESS_KEY_ID=... AWS_SECRET_ACCESS_KEY=...
   E=https://<ACCOUNT_ID>.r2.cloudflarestorage.com
   aws s3 sync nginx-debian-repo/pool  s3://BUCKET/nginx-debian-repo/pool  --endpoint-url $E
   aws s3 sync nginx-debian-repo/dists s3://BUCKET/nginx-debian-repo/dists --endpoint-url $E --delete
   aws s3 cp   nginx-debian-repo/key.gpg s3://BUCKET/nginx-debian-repo/key.gpg --endpoint-url $E
   ```
   (`rclone sync` з remote типу `s3`, provider `Cloudflare` теж підходить.)
5. На клієнтах: `deb [signed-by=/usr/share/keyrings/nginx-for-eol.gpg] http://repo.example.com/nginx-debian-repo buster main deps`.

Перевірка з клієнта: `wget -S -O /dev/null http://repo.example.com/nginx-debian-repo/dists/jessie/InRelease`
має дати `200 OK`, а не `301`.
