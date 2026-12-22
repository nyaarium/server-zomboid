#!/bin/bash

set -e

/usr/local/bin/install.sh

cd /app

# Server-only patches, overlaid onto installed workshop items each boot.
for patch in /usr/local/share/server-patches/*/; do
	item=/app/steamapps/workshop/content/108600/$(basename "$patch")
	if [ -d "$item" ]; then cp -r "$patch". "$item"/; fi
done

# The engine lowercases x_extends paths; provide lowercase aliases on case-sensitive filesystems.
find /app/steamapps/workshop/content/108600 -type d -name AnimSets 2>/dev/null | while read -r dir; do
	link="$(dirname "$dir")/animsets"
	[ -e "$link" ] || ln -s AnimSets "$link"
done

# Mods using x_extends: lowercase aliases for the mod folder and AnimSets entries.
WS_DIR=/app/steamapps/workshop/content/108600
grep -rlF --include='*.xml' x_extends "$WS_DIR" 2>/dev/null | sed -E "s#^($WS_DIR/[0-9]+/mods/[^/]+)/.*#\1#" | sort -u | while read -r mod; do
	mod_lower="$(dirname "$mod")/$(basename "$mod" | tr 'A-Z' 'a-z')"
	[ -e "$mod_lower" ] || ln -s "$(basename "$mod")" "$mod_lower"
	find "$mod" -path '*/AnimSets/*' -name '*[A-Z]*' | while read -r path; do
		name="$(basename "$path")"
		lower="$(dirname "$path")/$(printf '%s' "$name" | tr 'A-Z' 'a-z')"
		[ -e "$lower" ] || ln -s "$name" "$lower"
	done
done

# ZombieBuddy Java agent. Headless server, so no approval prompts.
ZB_JAR=/app/steamapps/workshop/content/108600/3619862853/mods/ZombieBuddy/libs/ZombieBuddy.jar
JVM_ARGS=()
[ -f "$ZB_JAR" ] && cp -u "$ZB_JAR" /app/ZombieBuddy.jar
if [ -f /app/ZombieBuddy.jar ]; then
	JVM_ARGS=(-javaagent:ZombieBuddy.jar=policy=allow-all --)
else
	echo "WARNING: ZombieBuddy.jar missing. Java mods stay off until the next boot." >&2
fi

# Tail this boot's player log onto stdout; exit with the server process.
/usr/local/bin/player-log-tail.sh /root/Zomboid/Logs "$$" </dev/null &

# Start the server and handle first-boot administration through stdin.
exec ./start-server.sh "${JVM_ARGS[@]}" -servername servertest
