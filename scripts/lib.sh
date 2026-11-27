# Shared helpers for the build scripts (sourced from /src/lib.sh inside the build containers).
# normalize_deb FILE: dpkg-deb before 1.18.11 (Debian 8) ignores SOURCE_DATE_EPOCH and stores the
# build time in the ar headers and the control.tar.gz header. Rewrite those parts deterministically
# (content is untouched), so jessie builds are reproducible like stretch/buster ones.
normalize_deb() {
  local f=$1 d; [ -n "${SOURCE_DATE_EPOCH:-}" ] || return 0
  if dpkg --compare-versions "$(dpkg-query -W -f '${Version}' dpkg)" ge 1.18.11; then return 0; fi
  d=$(mktemp -d); (cd "$d" && ar x "$f" && gzip -dc control.tar.gz | gzip -9n > c && mv c control.tar.gz \
    && touch -d @"$SOURCE_DATE_EPOCH" debian-binary control.tar.gz data.tar.* \
    && rm -f "$f" && ar rcD "$f" debian-binary control.tar.gz data.tar.*); rm -rf "$d"; }
