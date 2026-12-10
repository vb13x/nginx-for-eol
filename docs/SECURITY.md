# Безпека та відтворюваність збірки

Розбір зауважень до скриптів і що з ними зроблено.

## 1. Перевірка GPG-підписів

- **nginx**: `scripts/verify-nginx.sh` перевіряє `nginx-1.30.9.tar.gz.asc` ключами nginx.org з `scripts/keys/`.
  Приймається лише підпис ключем зі списку `scripts/keys/fingerprints.txt`. Додатково звіряється sha256 з `scripts/sources.sha256`.
  Тарбол 1.30.9 підписаний ключем `43387825DDB1BB97EC36BA5D007C8D7C15D87369` (Roman Arutyunyan; 1.30.8 був підписаний ключем Sergey Kandaurov `D6786CE303D9A9022998DC6CC8464D549AF75C0A`).
- **Debian-пакування** (`nginx_1.18.0-6.1+deb11u3.debian.tar.xz`): `scripts/verify-debian-source.sh` перевіряє ланцюжок
  `InRelease` (підпис Debian Archive Automatic Signing Key 11/bullseye, перевірка `gpgv` з keyring закріпленого образу)
  → sha256 `main/source/Sources.xz` → sha256 тарбола. Плюс sha256 з `scripts/sources.sha256`.
- **Пакети з архіву Debian** (build-залежності й `deps` у репозиторіях) ставить apt із перевіркою підписів `Release`.
  `AllowUnauthenticated` явно вимкнено, і будь-яке попередження GPG у `apt-get update` зупиняє збірку.
  Вимкнено лише перевірку `Valid-Until`, бо архівні релізи мають прострочену дату (сам підпис перевіряється).

## 2. Ізоляція Docker

Кожна збірка йде у два кроки:
1. `PHASE=deps`: встановлення build-залежностей (root, мережа, перевірка підписів apt). Результат фіксується у локальний образ.
2. `PHASE=build`: компіляція та пакування з `--network none`, від користувача `1000:1000`, `--read-only` rootfs
   (запис лише в tmpfs `/tmp` і в каталог результату), сорці змонтовані тільки для читання, `--cap-drop ALL`,
   `--security-opt no-new-privileges`.

## 3. Фіксація Docker-образів

Базові образи закріплені за digest у `scripts/images.lock` (`debian/eol@sha256:…`); теги не використовуються.

## 4. Безпека APT-залежностей

Див. п. 1. Архівні релізи Debian більше не змінюються, тому набір версій фіксований. Точні версії всіх
build-залежностей записуються у `BUILDINFO-<варіант>-<реліз>.txt` поруч із пакетами.
Локальні репозиторії за замовчуванням не підписані (звідси `[trusted=yes]`). Щоб підписати їх своїм ключем:
`./build-all.sh --sign-key KEYID` або `scripts/sign-repo.sh KEYID <repo>` (обидва викликають
`scripts/debian/mkrepo-debian.sh <реліз> sign`). Підписується `dists/<реліз>/Release` (InRelease + Release.gpg, SHA256),
публічний ключ експортується в `key.gpg`; приватний ключ лишається у вашому keyring і нікуди не копіюється.
Перевірено на jessie/stretch/buster: з ключем (`apt-key add`, `trusted.gpg.d`, `signed-by`) apt приймає репозиторій,
без ключа відхиляє. Деталі й налаштування клієнтів: README, «Підпис репозиторію».

## 5. Обробка помилок компіляції

Знайдено й виправлено два дефекти:
- `build-all.sh` запускав збірки для трьох релізів у фоні й чекав їх через `wait` без PID, тож помилка збірки
  ігнорувалась і скрипт ішов далі. Тепер кожен процес перевіряється окремо, і збірка завершується з помилкою.
- В кінці скриптів був `nginx -V | head -3` під `set -o pipefail`: `head` інколи закривав канал раніше, nginx
  отримував SIGPIPE, і збірка випадково падала. Рядок прибрано (дані тепер у BUILDINFO).

Усі скрипти працюють з `set -euo pipefail`.

## 6. Відтворюваність

- `SOURCE_DATE_EPOCH` = дата релізу nginx з `CHANGES` (23 Nov 2026); час усіх файлів у пакетах вирівнюється до неї.
- На Debian 8 `dpkg-deb` (1.17) не підтримує `SOURCE_DATE_EPOCH`, тому `scripts/lib.sh` переписує ar-заголовки
  і заголовок `control.tar.gz` детерміновано (вміст не змінюється).
- Архіви репозиторіїв пишуться з `tar --sort=name --mtime --owner=0 --group=0` і `gzip -n`.
- Перевірено: дві збірки поспіль дають побайтово однакові `.deb` (nginx-lite: 15 з 15 файлів для 8, 9 і 10).
- Не детерміновані лише поля `Date` у файлах `Release` репозиторіїв (їх генерує apt-ftparchive).

## 7. Відповідність оригінальному nginx

- Сорці: офіційний тарбол nginx.org з перевіреним підписом (п. 1). Код nginx не змінюється, крім схеми Debian (нижче).
- Прапорці configure для схеми nginx.org порівняні з офіційним пакетом `nginx_1.30.8-1~bookworm_amd64.deb`
  з nginx.org (рядок `configure arguments` з бінарника):
  - у нас додатково: `--with-pcre-jit`, а також geoip, image_filter, xslt як динамічні модулі (офіційно вони теж є, але в окремих пакетах nginx-module-*);
  - `--with-http_v3_module` (HTTP/3) є лише в збірці для Debian 10: для QUIC потрібен OpenSSL 1.1.1+, на Debian 8 (1.0.1) і 9 (1.1.0) його немає.
  - Виняток: TLS 1.3-збірки (`single-tls13`, `debian-tls13`) для Debian 8/9 мають вбудований OpenSSL 3.5 і HTTP/3 у standalone. Тарбол OpenSSL перевіряється за підписом (`scripts/keys-openssl/`, відбиток з `doc/fingerprints.txt` у тезі openssl-3.5.10) і за `sources.sha256`.
- Повний `nginx -V` кожного бінарника записано в `BUILDINFO-*.txt`.
- Патчі (лише схема Debian, `scripts/debian/build-debian.sh`):
  - `0002-Make-sure-signature-stays-the-same-in-all-nginx-buil.patch` з Debian: однаковий module signature в усіх
    варіантах, щоб динамічні модулі вантажилися і в nginx-core, і в nginx-light;
  - патчі Debian для сторонніх модулів (`debian/modules/patches/*`: subs-filter, upstream-fair, cache-purge та ін.);
  - власна правка http-geoip2 під nginx ≥ 1.23 (`x_forwarded_for` став списком заголовків), 3 рядки через `sed`.
- Схема nginx.org, standalone і lite: без жодних патчів.
