#!/usr/bin/env bash
# Start the image, wait for the HEALTHCHECK (xrdp on 3389) to report
# healthy, and check that the xrdp daemons are running.
# Usage: smoke-test.sh <image>
set -euo pipefail

image="${1:?usage: smoke-test.sh <image>}"
name="smoke-${GITHUB_RUN_ID:-local}-$$"
timeout="${SMOKE_TIMEOUT:-180}"

cleanup() {
	docker rm -f "$name" >/dev/null 2>&1 || true
}
trap cleanup EXIT

docker run -d --name "$name" \
	--security-opt seccomp=unconfined \
	--shm-size 1g \
	-e PUID=1000 -e PGID=1000 -e TZ=Etc/UTC \
	-e RDP_PASSWORD=smoke-test \
	"$image" >/dev/null

echo "Waiting up to ${timeout}s for $name to become healthy..."
status=starting
for ((elapsed = 0; elapsed < timeout; elapsed += 5)); do
	status=$(docker inspect -f '{{.State.Health.Status}}' "$name" 2>/dev/null || echo missing)
	running=$(docker inspect -f '{{.State.Running}}' "$name" 2>/dev/null || echo false)
	if [ "$status" = healthy ] || [ "$running" != true ]; then
		break
	fi
	sleep 5
done

if [ "$status" != healthy ]; then
	echo "::error::Container did not become healthy (status: $status)"
	docker logs "$name" 2>&1 | tail -n 100
	exit 1
fi

for proc in xrdp xrdp-sesman; do
	if ! docker exec "$name" pgrep -x "$proc" >/dev/null; then
		echo "::error::Process $proc is not running"
		docker logs "$name" 2>&1 | tail -n 100
		exit 1
	fi
done

docker exec "$name" xrdp --version | head -n 1
echo "Smoke test passed."
