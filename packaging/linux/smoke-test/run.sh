#!/usr/bin/env bash
# Runs inside the smoke-test container (see ../test-appimage.sh): starts the
# AppImage on a virtual screen, presses Play (the latest release is selected
# by default), waits for Minecraft to start, then quits it. Screenshots go to /out.
set -uo pipefail

shot() { xwd -root -silent > "/out/$1.xwd"; echo "screenshot: $1"; }
fail() { echo "FAIL: $*"; shot failure; exit 1; }

Xvfb :99 -screen 0 1280x800x24 >/dev/null 2>&1 &
export DISPLAY=:99
sleep 2

/app/MinePractice.AppImage --appimage-extract-and-run > /out/launcher.log 2>&1 &
timeout 60 xdotool search --sync --onlyvisible --name '^MinePractice$' >/dev/null || fail "launcher window never appeared"
sleep 10  # let the version list load
grep -qE 'Could not|Exception' /out/launcher.log && fail "launcher reported an error"
shot 1-launcher

# No window manager, so the window sits at 0,0. Play is at (796, 185) in it.
xdotool mousemove 796 185 click 1
echo "clicked Play"

for _ in $(seq 1 180); do
  grep -q 'Sound engine started' /data/logs/game-latest.log 2>/dev/null && break
  sleep 1
done
grep -q 'Sound engine started' /data/logs/game-latest.log 2>/dev/null || fail "Minecraft did not finish loading"
echo "Minecraft loaded: $(grep -o 'Setting user: [A-Za-z0-9_]*' /data/logs/game-latest.log | head -1)"
sleep 5
shot 2-playing

pkill -f 'net.minecraft.client.main.Main' && echo "stopped Minecraft"
sleep 4
shot 3-after-game
echo "PASS"
