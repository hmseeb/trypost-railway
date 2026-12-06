#!/bin/sh
# Railway boot wrapper around upstream's /usr/local/bin/entrypoint.sh.
#
# 1. Passport keys. Upstream's entrypoint exits in production unless
#    PASSPORT_PRIVATE_KEY and PASSPORT_PUBLIC_KEY are set, and a template
#    cannot generate an RSA pair. Generate one once onto the volume and export
#    it, so API keys and MCP tokens survive redeploys. Explicit variables win.
# 2. First account. Once the app answers /up (migrations done), seed the
#    deployer's account if, and only if, the users table is empty.
set -eu
cd /var/www/html

KEY_DIR=${TRYPOST_PASSPORT_KEY_DIR:-/var/www/html/storage/app/.railway/passport}

if [ -z "${PASSPORT_PRIVATE_KEY:-}" ] || [ -z "${PASSPORT_PUBLIC_KEY:-}" ]; then
  if [ ! -s "$KEY_DIR/oauth-private.key" ] || [ ! -s "$KEY_DIR/oauth-public.key" ]; then
    mkdir -p "$KEY_DIR"
    rm -f "$KEY_DIR/oauth-private.key.tmp" "$KEY_DIR/oauth-public.key.tmp"
    (umask 077 && openssl genrsa -out "$KEY_DIR/oauth-private.key.tmp" 4096 2>/dev/null)
    openssl rsa -in "$KEY_DIR/oauth-private.key.tmp" -pubout -out "$KEY_DIR/oauth-public.key.tmp" 2>/dev/null
    mv "$KEY_DIR/oauth-public.key.tmp" "$KEY_DIR/oauth-public.key"
    mv "$KEY_DIR/oauth-private.key.tmp" "$KEY_DIR/oauth-private.key"
    echo "[railway-boot] generated a Passport key pair in $KEY_DIR"
  else
    echo "[railway-boot] using the Passport key pair in $KEY_DIR"
  fi
  PASSPORT_PRIVATE_KEY=$(cat "$KEY_DIR/oauth-private.key")
  PASSPORT_PUBLIC_KEY=$(cat "$KEY_DIR/oauth-public.key")
  export PASSPORT_PRIVATE_KEY PASSPORT_PUBLIC_KEY
fi

if [ -n "${TRYPOST_ADMIN_EMAIL:-}" ]; then
  (
    i=0
    until curl -fsS -o /dev/null http://127.0.0.1/up 2>/dev/null; do
      i=$((i + 1))
      [ "$i" -ge 300 ] && { echo "[railway-boot] app never answered /up, admin seeding skipped" >&2; exit 0; }
      sleep 2
    done
    php /usr/local/share/railway/create-admin.php || echo "[railway-boot] admin seeding failed" >&2
  ) &
fi

exec /usr/local/bin/entrypoint.sh "$@"
