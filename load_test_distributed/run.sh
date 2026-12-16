#!/bin/sh
# Headless distributed load test.
# Usage: ./run.sh [users] [spawn_rate] [run_time] [workers]
#   defaults: 10000 users, 100/s, 3m, 8 workers
# Reports land in ./results/<timestamp>/ (HTML report + CSV stats).
set -e
cd "$(dirname "$0")"

USERS=${1:-10000}
RATE=${2:-100}
TIME=${3:-3m}
WORKERS=${4:-8}
OUT="results/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"

export LOCUST_MASTER_ARGS="--headless -u $USERS -r $RATE --run-time $TIME \
  --expect-workers $WORKERS --expect-workers-max-wait 60 \
  --html $OUT/report.html --csv $OUT/stats --only-summary"

# Start clean: leftover workers stay attached to a dead master and never register.
docker compose down --remove-orphans >/dev/null 2>&1 || true

# Locust exits 1 when any request failed; still tear down and report.
set +e
docker compose up --scale worker="$WORKERS" --abort-on-container-exit --exit-code-from locust-master
CODE=$?
docker compose down --remove-orphans
echo "Report: $OUT/report.html (locust exit code $CODE)"
exit $CODE
