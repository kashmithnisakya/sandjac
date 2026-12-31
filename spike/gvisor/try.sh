#!/bin/bash
# Runs one agent in a sandbox shaped as Flowline's. try.sh <runtime> <image> claude|codex
set -u
here=$(cd "$(dirname "$0")" && pwd)
docker run --rm --runtime="$1" --init --network=none \
  --cap-drop=ALL --cap-add=SETUID --cap-add=SETGID --cap-add=SETPCAP --cap-add=KILL \
  --security-opt=no-new-privileges --memory=4096m --memory-swap=4096m --cpus=2 --pids-limit=512 \
  -v "$here/agent.mjs:/opt/agent.mjs:ro" "$2" \
  bash -c '(umask 077; echo hidden > /run/flowline/secret); exec node /opt/agent.mjs '"$3"
