#!/usr/bin/env bash
# Runs inside the smoke-test container (see ../test-appimage.sh): starts the
# AppImage on a virtual screen, presses Play (on a fresh data dir the launcher
# makes an instance of the latest release; otherwise the instance played last
# is selected), waits for Minecraft to start, then quits it. Screenshots go to /out.
set -uo pipefail

shot() { xwd -root -silent > "/out/$1.xwd"; echo "screenshot: $1"; }
fail() { echo "FAIL: $*"; shot failure; exit 1; }

Xvfb :99 -screen 0 1280x800x24 >/dev/null 2>&1 &
export DISPLAY=:99
sleep 2

/app/MinePractice.AppImage --appimage-extract-and-run > /out/launcher.log 2>&1 &
timeout 60 xdotool search --sync --onlyvisible --name '^MinePractice$' >/dev/null || fail "launcher window never appeared"
sleep 10  # let the instances load (and the first one be made)
grep -qE 'Could not|Exception' /out/launcher.log && fail "launcher reported an error"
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
