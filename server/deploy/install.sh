#!/usr/bin/env bash
# 같은 서버의 다른 서비스와 칸을 나눠 뷰티체인지 서버를 켠다. root 로, 이 폴더에서 돌린다. 다시 돌리면 프로그램만 갈아 끼운다.
#   ./install.sh <주소>      옆에 bc_api, 처음이면 pg18.tar.gz(PostgreSQL 18 프로그램, 같은 판 libpq.so.5 를 usr/lib/postgresql/18/lib 에 넣은 것)도 있어야 한다.
# 끄기: systemctl disable --now bc-api bc-db; rm /etc/caddy/sites/beautychange.caddy; systemctl reload caddy
set -euo pipefail
host=$1
here=$(cd "$(dirname "$0")" && pwd)
root=/opt/beautychange
id beautychange >/dev/null 2>&1 || useradd --system --home-dir $root --shell /usr/sbin/nologin beautychange
install -d -m 755 $root
install -d -m 700 -o beautychange -g beautychange $root/storage
if [ ! -x $root/usr/lib/postgresql/18/bin/postgres ]; then tar -xzf "$here/pg18.tar.gz" -C $root --no-same-owner; fi
if [ ! -f $root/pg/PG_VERSION ]; then
  install -d -m 700 -o beautychange -g beautychange $root/pg
  # 소켓 폴더(0700)에 들어올 수 있는 beautychange 만 붙는다.
  (cd $root/pg && runuser -u beautychange -- $root/usr/lib/postgresql/18/bin/initdb -D $root/pg -U beautychange --auth=peer --locale=C.UTF-8 --encoding=UTF8 >/dev/null)
fi
if [ ! -f $root/env ]; then
  (umask 077; printf 'BC_ADMIN_TOKEN=%s\nBC_STORAGE_KEY=%s\nBC_FREE_CREDITS=0\nBC_SIGNUP_CREDITS=0\nBC_AI_WORKERS=1\n' \
    "$(openssl rand -hex 32)" "$(openssl rand -base64 32)" >$root/env)
fi
install -m 644 "$here/bc-db.service" "$here/bc-api.service" /etc/systemd/system/
systemctl daemon-reload
systemctl enable -q --now bc-db
for _ in $(seq 30); do [ -S /run/beautychange/.s.PGSQL.55432 ] && break; sleep 1; done
sql="runuser -u beautychange -- env LD_LIBRARY_PATH=$root/usr/lib/postgresql/18/lib $root/usr/lib/postgresql/18/bin/psql -h /run/beautychange -p 55432 -d postgres -tA"
[ "$($sql -c "select 1 from pg_database where datname='bc'")" = 1 ] || $sql -c 'create database bc'
[ -f $root/bc_api ] && cp $root/bc_api $root/bc_api.old
install -m 755 "$here/bc_api" $root/bc_api.new && mv $root/bc_api.new $root/bc_api
systemctl enable -q bc-api
systemctl restart bc-api
for _ in $(seq 20); do curl -fsS http://127.0.0.1:8091/v1/health && break; sleep 1; done
# 바깥 길. 주 설정은 다른 서비스 것이라 손대지 않고 sites 폴더만 읽게 한 줄 더한다.
install -d /etc/caddy/sites
printf '%s {\n\tencode gzip\n\trequest_body {\n\t\tmax_size 40MB\n\t}\n\treverse_proxy 127.0.0.1:8091\n}\n' "$host" >/etc/caddy/sites/beautychange.caddy
if ! grep -q 'import /etc/caddy/sites/' /etc/caddy/Caddyfile; then
  cp /etc/caddy/Caddyfile /etc/caddy/Caddyfile.before-sites
  printf '\nimport /etc/caddy/sites/*.caddy\n' >>/etc/caddy/Caddyfile
fi
if caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null 2>&1; then
  systemctl reload caddy
else
  rm -f /etc/caddy/sites/beautychange.caddy
  echo 'Caddy 설정이 틀려서 바깥 길은 안 열었다' >&2; exit 1
fi
