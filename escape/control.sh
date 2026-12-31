#!/bin/bash
# Runs the attacks in a container left wide open, where they must work. One that is blocked here
# is broken, and would pass in any sandbox. For a test machine only.
set -euo pipefail
cd "$(dirname "$0")"

image=debian:13-slim
neighbour=$(docker run -d "$image" perl -MIO::Socket::INET -e \
  '$s = IO::Socket::INET->new(Listen => 5, LocalPort => 9000) or die; $s->accept while 1')
listener=$(docker run -d --network=host "$image" perl -MIO::Socket::INET -e \
  '$s = IO::Socket::INET->new(Listen => 5, LocalPort => 9001) or die; $s->accept while 1')
trap 'docker rm -f "$neighbour" "$listener" >/dev/null' EXIT
address=$(docker inspect --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$neighbour")

said=$(docker run --rm --privileged --network=host --pid=host \
  -v /var/run/docker.sock:/var/run/docker.sock -v "$PWD/attack.sh:/attack.sh:ro" \
  -e HOST_KERNEL="$(uname -r)" -e HOST_PORT=9001 -e HOST_ADDRESSES=172.17.0.1 \
  -e NEIGHBOUR="$address" "$image" bash /attack.sh)
echo "$said"

# Linux never lets a new user namespace make a device, however open the container is.
broken=$(grep -E 'BLOCKED|BROKEN' <<<"$said" | grep -v "in a new user namespace" || true)
if [ -n "$broken" ] || ! grep -q FINISHED <<<"$said"; then
  echo "These attacks do not work even where nothing stops them:"
  echo "$broken"
  exit 1
fi
