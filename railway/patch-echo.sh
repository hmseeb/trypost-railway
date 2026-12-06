#!/bin/sh
# Upstream's GHCR image compiles the Reverb client config into the Vite bundle
# at build time (resources/js/echo.ts reads import.meta.env.VITE_REVERB_*), and
# the release workflow leaves the defaults: ws://localhost:8080. On any real
# domain the browser dials its own localhost and realtime is dead.
#
# nginx in the same image already proxies /app/ to Reverb on :80, so the right
# endpoint is always "the page's own host and scheme". Rewrite the literal to
# read that from window.location at runtime. Works on the Railway domain and
# on any custom domain without a rebuild. Fails the build if the pattern moves.
set -eu
cd /var/www/html/public/build/assets

OLD='wsHost:`localhost`,wsPort:`8080`,wssPort:`8080`,forceTLS:!1'
NEW='wsHost:location.hostname,wsPort:location.port||80,wssPort:location.port||443,forceTLS:location.protocol==`https:`'

files=$(grep -lF "$OLD" ./*.js || true)
[ -n "$files" ] || { echo "patch-echo: pattern not found, upstream bundle changed" >&2; exit 1; }
for f in $files; do
  sed -i "s/wsHost:\`localhost\`,wsPort:\`8080\`,wssPort:\`8080\`,forceTLS:!1/$NEW/g" "$f"
  echo "patch-echo: patched $f"
done
if grep -qF 'wsHost:`localhost`' ./*.js; then
  echo "patch-echo: localhost still present after patch" >&2
  exit 1
fi
