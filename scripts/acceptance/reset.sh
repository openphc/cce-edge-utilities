#!/usr/bin/env bash
# Puts the demonstration back to a clean start: removes every container and volume of compose project
# cce-demo (both databases, ONIX's rendered configuration, Redis), starts it again with the HMIS
# stubs, waits until the edges and stubs are healthy, posts the demonstration plan to both edges and
# waits one matcher cache refresh. About 2 minutes.
#
# It keeps the project's networks, which the browser console (deploy/demo/console) joins, so the console
# keeps running through a reset; the console's Clean start button runs this script.
#
#   scripts/acceptance/reset.sh
#
# Everything the earlier runs recorded is lost. deploy/demo/.env is kept.
set -u
source "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

log "removing the demonstration's containers and volumes"
compose rm --stop --force --volumes >/dev/null 2>&1
volumes=$(docker volume ls -q --filter label=com.docker.compose.project=cce-demo)
[ -z "$volumes" ] || docker volume rm $volumes >/dev/null
log "starting it again"
compose up -d >/dev/null 2>&1 || { log "docker compose up failed"; compose up -d; exit 1; }

healthy() { compose ps --format '{{.Service}} {{.Status}}' | grep -cE '^(edge-a|edge-b|hmis-a|hmis-b|centre) .*\(healthy\)'; }
for i in $(seq 60); do
  [ "$(healthy)" = 5 ] && break
  sleep 5
done
[ "$(healthy)" = 5 ] || { log "not healthy after 5 minutes:"; compose ps; exit 1; }
log "healthy"

for f in a b; do
  status=$(post_plan "$f" "$PLAN" | tail -1)
  log "plan posted to edge-$f: HTTP $status"
  [ "$status" = 201 ] || exit 1
done
log "waiting 65s for the matcher's cache refresh"
sleep 65
log "ready"
