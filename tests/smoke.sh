#!/usr/bin/env bash
# End-to-end smoke test, meant for CI (needs xvfb-run and ImageMagick; run ./install.sh first).
# It runs the real launcher, the real relay and the real Flash player against a public game
# server. Only the 7Road sign-in is replaced by a canned answer, so no account is involved:
# the launcher reads the "last played" server from it, the game loader starts, then stops
# at the game's own account check.
# Usage: tests/smoke.sh [output-dir]     Result: relay.log, launcher.log, screen.png
set -euo pipefail

OUT="${1:-$PWD/smoke-out}"
ORIGIN="${SMOKE_ORIGIN:-https://s1-r2game-sq.7road.net}"
INST="${WARTUNE_PREFIX:-$HOME/.local/opt/wartune}"
mkdir -p "$OUT"; : > "$OUT/relay.log"
fail() { echo "FAIL: $1" >&2; exit 1; }

# Fake sign-in: a curl wrapper that answers the two 7Road account calls itself.
BIN="$(mktemp -d)"; REALCURL="$(command -v curl)"
cat > "$BIN/curl" <<EOF
#!/usr/bin/env bash
case "\${*: -1}" in
  *7.wan.com/accounts/checklogin*)       echo '{"msg":"Success","state":"1","info":"login","datas":{"username":"smoke","recently":[{"gid":25,"sid":1}]}}' ;;
  *wartune.wan.com/index/get_game_url/?sid=1)  echo '{"err":0,"data":"$ORIGIN/client/game.jsp?user=smoke&key=smoke&site=smoke_1"}' ;;
  *)                                     exec "$REALCURL" "\$@" ;;
esac
EOF
chmod +x "$BIN/curl"

export PATH="$BIN:$PATH" WARTUNE_LANG=en WARTUNE_NO_STORE=1 WARTUNE_LOG="$OUT/relay.log"
export WARTUNE_USER=smoke WARTUNE_PASS=smoke
unset WARTUNE_SID

xvfb-run -a -s "-screen 0 1280x800x24" bash -c '
  "$1/wartune.sh" > "$2/launcher.log" 2>&1 &
  sleep "${SMOKE_WAIT:-45}"
  import -window root "$2/screen.png" || true
  pkill -x flashplayer || true
  wait || true
' _ "$INST" "$OUT"

echo "--- launcher output"; cat "$OUT/launcher.log"
echo "--- relay log";       cat "$OUT/relay.log"
grep -q 'Loading\.swf.* -> 200 ' "$OUT/relay.log" \
  || fail "the Flash player did not fetch the game loader through the relay"
N="$(grep -c ' -> 200 ' "$OUT/relay.log")"
[ "$N" -ge 2 ] || fail "the game loader started but requested nothing else ($N file)"
echo "OK: the Flash player ran the game loader through the relay ($N files fetched)."
