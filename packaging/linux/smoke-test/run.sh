#!/usr/bin/env bash
# Runs inside the smoke-test container (see ../test-appimage.sh): makes a
# 1.8.9 instance, starts the AppImage on a virtual screen, presses Play, waits
# for Minecraft to start, then quits it. Screenshots go to /out.
#
# 1.8.9 rather than the latest release: current versions (26.x, SDL 3) find no
# usable GLX visual on Xvfb with Mesa's software renderer and don't start here.
set -uo pipefail

shot() { xwd -root -silent > "/out/$1.xwd"; echo "screenshot: $1"; }
fail() { echo "FAIL: $*"; shot failure; exit 1; }

Xvfb :99 -screen 0 1280x800x24 >/dev/null 2>&1 &
export DISPLAY=:99
sleep 2

(cd /tmp && /app/MinePractice.AppImage --appimage-extract >/dev/null) || fail "could not unpack the AppImage"
app=/tmp/squashfs-root
# The bundled Ruby needs this system's CA bundle; look for it like AppRun does.
for ca in /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt \
          /etc/ssl/ca-bundle.pem /etc/ssl/cert.pem; do
  [[ -f "$ca" ]] && break
done
LD_LIBRARY_PATH="$app/usr/lib" SSL_CERT_FILE="$ca" \
  "$app/usr/lib/minepractice/backend/ruby/bin/ruby" "$app/usr/lib/minepractice/backend/bin/mp" \
  instances create 1.8.9 --name "Smoke test" || fail "could not create the 1.8.9 instance"

# The command line runs from the AppImage itself, as players use it.
cli_version=$(/app/MinePractice.AppImage --appimage-extract-and-run mp version 2>&1) ||
  fail "\`MinePractice.AppImage mp version\` failed: $cli_version"
echo "mp from the AppImage: $cli_version"

# mp-helper runs on this system and the backend can use it (Server status).
features=$(echo '{"id":1,"method":"features.list"}' | LD_LIBRARY_PATH="$app/usr/lib" \
  "$app/usr/lib/minepractice/backend/ruby/bin/ruby" "$app/usr/lib/minepractice/backend/bin/mp" serve)
grep -q '"available":true' <<<"$features" || fail "mp-helper is not available: $features"
echo "mp-helper is available"

# The bundled Java runs here. (The game this test plays, 1.8.9, uses Java 8;
# current versions, which use the bundled one, can't start on this screen.)
"$app/usr/share/minepractice/java/bin/java" -version 2>&1 | grep -q Temurin || fail "the bundled Java doesn't run"
echo "bundled Java: $("$app/usr/share/minepractice/java/bin/java" -version 2>&1 | sed -n 2p)"

"$app/AppRun" > /out/launcher.log 2>&1 &
timeout 60 xdotool search --sync --onlyvisible --name '^MinePractice$' >/dev/null || fail "launcher window never appeared"
sleep 10  # let the instances load
grep -qE 'Could not|Exception' /out/launcher.log && fail "launcher reported an error"
grep -qE 'No logo|No window icon' /out/launcher.log && fail "the logo didn't load"
shot 1-launcher

# No window manager, so the window sits at 0,0. Play is at (796, 155) in it.
touch /tmp/before-play
xdotool mousemove 796 155 click 1
echo "clicked Play"

# Each instance logs to /data/logs/<instance id>.log; find the one this run writes.
loaded() {
  log=$(find /data/logs -name '*.log' -newer /tmp/before-play 2>/dev/null | head -1)
  [[ -n "$log" ]] && grep -q 'Sound engine started' "$log"
}
for _ in $(seq 1 240); do
  loaded && break
  sleep 1
done
loaded || fail "Minecraft did not finish loading"
echo "Minecraft loaded ($log): $(grep -o 'Setting user: [A-Za-z0-9_]*' "$log" | head -1)"
sleep 5
shot 2-playing

pkill -f 'net.minecraft.client.main.Main' && echo "stopped Minecraft"
sleep 4
shot 3-after-game
echo "PASS"
