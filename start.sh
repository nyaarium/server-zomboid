#!/bin/bash

set -e
cd "$(dirname "$0")"

# Ensure data directories exist
mkdir -p data/zomboid data/workshop data/game

# First positional selects the service explicitly. The orchestrator
# (server-config.json5) always passes one of these.
mode="${1:-}"
shift || true

case "$mode" in
    game)
        # Long-lived game server: build + start the app container, then attach.
        docker compose up -d --build
        # A running game rewrites its ini, so apply the mod tables before each start.
        if [ -f data/zomboid/Server/servertest.ini ]; then
            ./write-mod-config.sh --force >/dev/null || echo "WARNING: mod tables not applied. Starting with the previous mod list." >&2
        fi
        exec docker exec -i app /usr/local/bin/docker-entrypoint.sh
        ;;
    *)
        echo "Usage: start.sh {game}" >&2
        exit 2
        ;;
esac
