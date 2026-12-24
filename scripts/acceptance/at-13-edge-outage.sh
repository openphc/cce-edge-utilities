#!/usr/bin/env bash
# AT-13, edge outage (requirements.md section 3): stops A's edge, has A send a confirm and B answer
# on_confirm, starts the edge again 20 seconds after the confirm, then checks that both events arrived
# through ONIX's retry of its export. If ONIX gave up, they are missing and the stages they report
# look unreached (L-1).
#
#   scripts/acceptance/at-13-edge-outage.sh
#
# Run it alone: every other scenario needs A's edge. Exit status: 0 passed, 1 failed.
set -u
source "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

log "AT-13: stopping A's edge"
compose stop edge-a >/dev/null 2>&1
stopped=$(date +%s)
REFERRAL=$(start AT-13) || { log "could not start AT-13 on A's stub"; compose start edge-a; exit 1; }
sent=$(date +%s)
log "AT-13: referral $REFERRAL, confirm sent $((sent - stopped))s after the stop"
wait_until $((sent + 20)) "the on_confirm is sent at +10 s"
log "AT-13: starting A's edge"
compose start edge-a >/dev/null 2>&1
for i in $(seq 30); do
  [ "$(docker inspect -f '{{.State.Health.Status}}' "$(compose ps -q edge-a)")" = healthy ] && break
  sleep 2
done
log "AT-13: edge-a healthy, down for $(($(date +%s) - stopped))s"
expect 180 a tracking.sql AT-13 "$REFERRAL"
log "AT-13 referral $REFERRAL"
summary
