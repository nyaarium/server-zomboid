#!/bin/bash
# Usage: run.sh
# Tests the Extraction Mode server patch on this machine's server. Takes about 10 minutes.
# Never run it on a server people play on: it boots the server twice and edits raid records.
# Needs the server stopped, and a save where two players each own a hideout alone.
# Restores the save's mod data and the ini when it ends.
set -u
cd "$(dirname "$0")/../.." || exit 1
HERE=patch-tests/3785397275
OUT=temp/patch-test-3785397275
VERSION=$(basename "$(ls -d docker/patches/3785397275/mods/ExtractionMode/*/ | head -1)")
SERVER_LUA=/app/steamapps/workshop/content/108600/3785397275/mods/ExtractionMode/$VERSION/media/lua/server
SAVE=/root/Zomboid/Saves/Multiplayer/servertest
INI=/root/Zomboid/Server/servertest.ini
MARKER=/root/Zomboid/mod_storage/extractionmode/solotest_phase2.txt
mkdir -p "$OUT"

docker compose up -d --build >"$OUT/build.log" 2>&1 || { echo "Build failed. See $OUT/build.log"; exit 1; }
if docker exec app pgrep -f 'docker-entrypoint|start-server|ProjectZomboid' >/dev/null </dev/null; then
	echo "The server is running. Stop it first."
	exit 1
fi

restore() {
	docker exec app sh -c "
		rm -f $SERVER_LUA/0_0_TestCapture.lua $SERVER_LUA/zz_TestRun.lua $MARKER
		[ -f $SAVE/global_mod_data.bin.pre-test ] && mv -f $SAVE/global_mod_data.bin.pre-test $SAVE/global_mod_data.bin
		[ -f $INI.pre-test ] && mv -f $INI.pre-test $INI
	" </dev/null
}
trap restore EXIT

docker exec app sh -c "
	cp -p $SAVE/global_mod_data.bin $SAVE/global_mod_data.bin.pre-test &&
	cp -p $INI $INI.pre-test &&
	sed -i 's/^PauseEmpty=.*/PauseEmpty=false/' $INI &&
	rm -f $MARKER
" </dev/null || { echo "Could not prepare the save."; exit 1; }
docker cp "$HERE/0_0_TestCapture.lua" "app:$SERVER_LUA/" >/dev/null || exit 1
docker cp "$HERE/zz_TestRun.lua" "app:$SERVER_LUA/" >/dev/null || exit 1

# boot <log> <regex that ends the boot>
boot() {
	local fifo=$OUT/console.fifo
	rm -f "$fifo"
	mkfifo "$fifo"
	# Read-write open keeps the fifo from hitting EOF.
	exec 3<>"$fifo"
	docker exec -i app /usr/local/bin/docker-entrypoint.sh <&3 >"$1" 2>&1 &
	local pid=$!
	for _ in $(seq 1 900); do
		grep -qE "$2" "$1" 2>/dev/null && break
		kill -0 "$pid" 2>/dev/null || break
		sleep 1
	done
	echo quit >&3
	wait "$pid"
	exec 3>&-
	rm -f "$fifo"
}

echo "Boot 1 of 2..."
boot "$OUT/boot1.log" '\[SoloTest\] (phase 1 done|ABORT)'
echo "Boot 2 of 2..."
boot "$OUT/boot2.log" '\[SoloTest\] phase 2 done'

grep -hE '\[SoloTest\]|\[ServerPatch\] ExtractionMode' "$OUT/boot1.log" "$OUT/boot2.log" | sed -E 's/^.*> //' >"$OUT/result.txt"
echo
cat "$OUT/result.txt"
echo
if diff "$HERE/expected.txt" "$OUT/result.txt" >"$OUT/diff.txt"; then
	echo "PASS"
else
	echo "FAIL. Left is expected.txt, right is this run:"
	cat "$OUT/diff.txt"
	exit 1
fi
