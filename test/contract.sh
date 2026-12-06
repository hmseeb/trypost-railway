#!/usr/bin/env bash
# Contract test for the TryPost Railway wrapper image.
#
# Boots the image the way Railway does (no start command, so the image's own
# ENTRYPOINT runs) next to Postgres and Redis, with the same variables
# template.json sets, then checks the four things the wrapper exists for:
#   1. the browser bundle connects Reverb to the page's own host over wss,
#   2. the container boots in production without hand-made Passport keys,
#   3. the deployer can log in with TRYPOST_ADMIN_EMAIL/PASSWORD,
#   4. a restart keeps the same keys and does not seed a second user.
#
# Usage: IMAGE=trypost-railway:test test/contract.sh
set -euo pipefail

IMAGE=${IMAGE:-trypost-railway:test}
P=trypost-contract-$$
NET=$P-net
VOL=$P-storage
PORT=${HOST_PORT:-18080}
EMAIL=owner@example.com
PASS=Contract-Test-Password-42
JAR=$(mktemp)
fail() { echo "FAIL: $*" >&2; docker logs --tail 60 "$P-app" >&2 || true; exit 1; }
ok() { echo "ok    $*"; }
cleanup() {
  docker rm -f "$P-app" "$P-pg" "$P-redis" >/dev/null 2>&1 || true
  docker network rm "$NET" >/dev/null 2>&1 || true
  docker volume rm "$VOL" >/dev/null 2>&1 || true
  rm -f "$JAR"
}
trap cleanup EXIT

# 0. No whiteouts. Railway's runtime did not honor upstream's layer deletions
#    (.wh.packages.php): a Laravel manifest listing the dev-only Pail provider
#    came back and every boot died with 'Class "Laravel\Pail\PailServiceProvider"
#    not found', while local Docker booted fine. The image must be flat.
WH_TAR=$(mktemp)
docker save "$IMAGE" -o "$WH_TAR"
wh=$(python3 - "$WH_TAR" <<'PY'
import sys, tarfile
outer = tarfile.open(sys.argv[1])
hits = []
for m in outer.getmembers():
    if not m.isfile() or m.size < 1024:
        continue
    try:
        inner = tarfile.open(fileobj=outer.extractfile(m), mode="r:*")
        hits += [n for n in inner.getnames() if "/.wh." in "/" + n]
    except tarfile.TarError:
        pass  # config / manifest json blobs
print("\n".join(hits[:10]))
PY
)
rm -f "$WH_TAR"
[ -z "$wh" ] || fail "image layers contain whiteouts Railway will not honor: $wh"
ok "image has no whiteout entries"

# 1. Static: the compiled bundle must not point Echo at localhost:8080.
assets=$(docker run --rm --entrypoint sh "$IMAGE" -c 'cat public/build/assets/*.js')
grep -qF 'wsHost:`localhost`' <<<"$assets" && fail "bundle still has wsHost:\`localhost\`"
grep -qF 'wsHost:location.hostname' <<<"$assets" || fail "bundle lacks wsHost:location.hostname"
grep -qF 'forceTLS:location.protocol==`https:`' <<<"$assets" || fail "bundle lacks protocol-driven forceTLS"
ok "bundle: Echo uses the page host and protocol"

docker network create "$NET" >/dev/null
docker volume create "$VOL" >/dev/null
docker run -d --name "$P-pg" --network "$NET" --network-alias postgres \
  -e POSTGRES_USER=postgres -e POSTGRES_PASSWORD=pgpass -e POSTGRES_DB=railway postgres:18-alpine >/dev/null
docker run -d --name "$P-redis" --network "$NET" --network-alias redis \
  redis:8.2 redis-server --requirepass redispass >/dev/null

run_app() {
  # Mirrors template.json's TryPost variables (secrets replaced by literals).
  docker run -d --name "$P-app" --network "$NET" -p "$PORT:80" \
    -v "$VOL:/var/www/html/storage/app" \
    -e PORT=80 -e APP_NAME=TryPost -e APP_ENV=production -e APP_DEBUG=false \
    -e APP_KEY=abcdefghijklmnopqrstuvwxyz012345 -e APP_URL="http://localhost:$PORT" \
    -e SELF_HOSTED=true -e TRUSTED_PROXIES='*' -e LOG_CHANNEL=stderr -e LOG_LEVEL=info \
    -e DB_CONNECTION=pgsql -e DB_HOST=postgres -e DB_PORT=5432 -e DB_DATABASE=railway \
    -e DB_USERNAME=postgres -e DB_PASSWORD=pgpass \
    -e REDIS_HOST=redis -e REDIS_PORT=6379 -e REDIS_PASSWORD=redispass \
    -e QUEUE_CONNECTION=redis -e CACHE_STORE=redis -e SESSION_DRIVER=database \
    -e BROADCAST_CONNECTION=reverb -e REVERB_APP_ID=1001 -e REVERB_APP_KEY=trypost-reverb-key \
    -e REVERB_APP_SECRET=reverbsecret -e REVERB_HOST=localhost -e REVERB_PORT=8080 -e REVERB_SCHEME=http \
    -e FILESYSTEM_DISK=public -e MAIL_MAILER=log -e MAIL_FROM_ADDRESS=hello@example.com \
    -e TRYPOST_ADMIN_EMAIL="$EMAIL" -e TRYPOST_ADMIN_PASSWORD="$PASS" -e ADMIN_EMAILS="$EMAIL" \
    "$IMAGE" >/dev/null
}

wait_up() {
  for _ in $(seq 1 150); do
    curl -fsS -o /dev/null "http://localhost:$PORT/up" 2>/dev/null && return 0
    docker inspect -f '{{.State.Running}}' "$P-app" 2>/dev/null | grep -q true || fail "app container exited"
    sleep 2
  done
  fail "/up never answered 200"
}

wait_log() {
  for _ in $(seq 1 60); do
    docker logs "$P-app" 2>&1 | grep -qF "$1" && return 0
    sleep 2
  done
  fail "log line never appeared: $1"
}

login() {
  rm -f "$JAR"
  curl -fsS -c "$JAR" -b "$JAR" -o /dev/null "http://localhost:$PORT/login"
  local xsrf
  xsrf=$(awk '$6=="XSRF-TOKEN"{print $7}' "$JAR" | python3 -c 'import sys,urllib.parse;print(urllib.parse.unquote(sys.stdin.read().strip()))')
  curl -sS -c "$JAR" -b "$JAR" -o /dev/null -w '%{http_code} %{redirect_url}' \
    -H "X-XSRF-TOKEN: $xsrf" -H 'Accept: text/html' \
    --data-urlencode "email=$1" --data-urlencode "password=$2" "http://localhost:$PORT/login"
}

key_hash() { docker exec "$P-app" sh -c 'sha256sum storage/app/.railway/passport/oauth-private.key' | cut -d' ' -f1; }
users() { docker exec "$P-pg" psql -U postgres -d railway -tAc 'select count(*) from users'; }

# 2. Boot in production with no PASSPORT_* variables.
run_app
wait_up
ok "boots in production with no PASSPORT_* variables"
k1=$(key_hash); [ -n "$k1" ] || fail "no Passport key on the volume"
ok "Passport key pair persisted on the volume"

# 3. Deployer login works; signup stays closed; wrong password refused.
wait_log "admin account created for $EMAIL"
[ "$(users)" = 1 ] || fail "expected exactly 1 user, got $(users)"
r=$(login "$EMAIL" "$PASS"); [[ $r == 302* && $r != *"/login"* ]] || fail "admin login: $r"
ok "admin login redirects to ${r#302 }"
r=$(login "$EMAIL" wrong-password); [[ $r == 302*"/login"* || $r == 422* ]] || fail "wrong password accepted: $r"
ok "wrong password refused"
code=$(curl -s -o /dev/null -w '%{http_code}' "http://localhost:$PORT/register")
[ "$code" = 404 ] || fail "/register answered $code, expected 404"
ok "public signup stays closed (/register 404)"

# 4. Restart: same key, no second user, login still works.
docker rm -f "$P-app" >/dev/null
run_app
wait_up
[ "$(key_hash)" = "$k1" ] || fail "Passport key changed across restart"
wait_log "a user already exists"
[ "$(users)" = 1 ] || fail "restart seeded another user"
r=$(login "$EMAIL" "$PASS"); [[ $r == 302* && $r != *"/login"* ]] || fail "admin login after restart: $r"
ok "restart keeps keys, user and login"

# Reverb answers the Pusher handshake through nginx on the public port.
WS_NONCE='dGhlIHNhbXBsZSBub25jZQ==' # gitleaks:allow (RFC 6455 sample nonce, "the sample nonce")
code=$(curl -s -o /dev/null -w '%{http_code}' -H 'Connection: Upgrade' -H 'Upgrade: websocket' \
  -H 'Sec-WebSocket-Version: 13' -H "Sec-WebSocket-Key: $WS_NONCE" \
  --max-time 3 "http://localhost:$PORT/app/trypost-reverb-key?protocol=7&client=js&version=8.4.0" || true)
[ "$code" = 101 ] || fail "websocket upgrade on /app answered $code"
ok "Reverb websocket upgrade on :80/app"
echo "ALL GREEN"
