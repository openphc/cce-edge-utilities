#!/usr/bin/env bash
# Runs one acceptance scenario of requirements.md section 3 on deploy/demo and checks its outcome.
#
#   scripts/acceptance/run.sh AT-n [referral]
#
# Scenarios: AT-1 to AT-7, AT-9b, AT-14 and AT-15 here; AT-9 (a) is check-privacy.sh, AT-12 is
# at-12-plans.sh and AT-13 is at-13-edge-outage.sh. AT-11 is checked at B during AT-1, AT-2, AT-5 and
# AT-6. AT-3 goes on with the referral of an AT-2 run, given as the second argument; without one it
# runs AT-2 first.
#
# Before the first run the demonstration plan is posted to both edges, if neither has it, and the
# matcher's cache refresh is awaited. Each run starts the scenario on A's HMIS stub, which also drives
# B's, waits for the deadlines, then checks A's and B's tables and the stubs, printing PASS or FAIL
# per check. AT-1, AT-2, AT-3, AT-5, AT-6, AT-7 and AT-15 may run side by side; AT-4, AT-9b and AT-14
# change the stack and run alone. Exit status: 0 every check passed, 1 one failed, 2 bad usage.
set -u
source "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

[ $# -ge 1 ] || { sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
AT=$(echo "$1" | tr '[:lower:]' '[:upper:]')

# The subscriber ids, not secret, from deploy/demo/.env.
id_of() { sed -n "s/^$1=//p" "$DEMO_DIR/.env" | tr -d '"'; }
A_ID=$(id_of A_SUBSCRIBER_ID)
B_ID=$(id_of B_SUBSCRIBER_ID)
CENTRE_ID=$(id_of CENTRE_SUBSCRIBER_ID)

# ensure_plan: posts the demonstration plan to each edge that has no active version of it, then waits
# until the newest active plan is 65 s old, one matcher cache refresh, whoever posted it: a run
# started beside the one that posted must not place its referral before the matcher has the plan.
ensure_plan() {
  local f age wait=0
  for f in a b; do
    if [ "$(sql "$f" -c "select count(*) from protocol_definition where url = '$PLAN_URL' and status = 'ACTIVE'")" = 0 ]; then
      log "posting $PLAN_URL to edge-$f"
      post_plan "$f" "$PLAN" | tail -1
    fi
    age=$(sql "$f" -c "select coalesce(extract(epoch from now() - max(loaded_at))::int, 0)
                       from protocol_definition where url = '$PLAN_URL' and status = 'ACTIVE'")
    [ $((65 - age)) -gt "$wait" ] && wait=$((65 - age))
  done
  if [ "$wait" -gt 0 ]; then
    log "waiting ${wait}s for the matcher's cache refresh"
    sleep "$wait"
  fi
}

# begin <scenario> [referral]: starts the scenario and sets REFERRAL and PLACED (epoch seconds).
begin() {
  REFERRAL=$(start "$@") || { log "could not start $1 on A's stub"; exit 1; }
  local i
  for i in $(seq 30); do
    PLACED=$(placed_at "$REFERRAL")
    [ -n "$PLACED" ] && break
    sleep 2
  done
  [ -n "$PLACED" ] || { log "$REFERRAL: A has no enrolment after 60s"; exit 1; }
  log "$1: referral $REFERRAL placed at $(date -u -d "@$PLACED" +%H:%M:%S)"
}

# expect_flags <a|b|centre> <deviation id> <reporterStatus list, such as "OPEN CLOSED", or "none">
expect_flags() {
  local got
  got=$(flags "$1" "$2" | tr '\n' ' ' | sed 's/ $//')
  result "$1's stub received ${3}" "$([ "${got:-none}" = "$3" ] && echo t || echo f)" "got: ${got:-none}"
}

# deviation_for <expected state or deviation type>: the id of the referral's deviation, from A's
# sygnal_deviation, such as deviation_for ACCEPTED or deviation_for NOT_RECEIVED.
deviation_for() {
  sql a -c "select id from sygnal_deviation where referral_id = '$REFERRAL'
             and (expected_state = '$1' or deviation_type = '$1') order by created_at limit 1"
}

sygnal() { expect "$1" a sygnal.sql "$2" "$REFERRAL" "b=$B_ID" "centre=$CENTRE_ID"; }
provider_side() { expect 0 b tracking.sql AT-11 "$REFERRAL"; }

at1() {
  begin AT-1
  wait_until $((PLACED + 200)) "CLOSED is sent at +3 min"
  expect 120 a tracking.sql AT-1 "$REFERRAL"
  provider_side
}

at2() {
  begin AT-2
  wait_until $((PLACED + 130)) "accepted is due at +2 min"
  sygnal 120 AT-2
  local id; id=$(deviation_for ACCEPTED)
  expect_flags b "$id" OPEN
  expect_flags a "$id" none
  provider_side
  log "AT-3 goes on with: scripts/acceptance/run.sh AT-3 $REFERRAL"
}

at3() {
  if [ -z "${1:-}" ]; then at2; else REFERRAL=$1; fi
  begin AT-3 "$REFERRAL"
  sygnal 120 AT-3
  expect_flags b "$(deviation_for ACCEPTED)" "OPEN CLOSED"
}

at4() {
  log "stopping B's ONIX"
  compose stop onix-b >/dev/null 2>&1
  begin AT-4
  wait_until $((PLACED + 75)) "received is due at +1 min"
  sygnal 30 AT-4a
  wait_until $((PLACED + 180)) "B's ONIX stays stopped for 3 minutes"
  log "starting B's ONIX"
  compose start onix-b >/dev/null 2>&1
  sygnal 420 AT-4
  expect_flags b "$(deviation_for NOT_RECEIVED)" OPEN
}

at5() {
  begin AT-5
  wait_until $((PLACED + 140)) "accepted is due at +2 min"
  expect 120 a tracking.sql AT-5 "$REFERRAL"
  provider_side
}

at6() {
  begin AT-6
  wait_until $((PLACED + 150)) "accepted would be due at +2 min"
  expect 60 a tracking.sql AT-6 "$REFERRAL"
  provider_side
}

# The first part of AT-7: one audit export, sent twice to A's edge. It is the export-confirm.json
# fixture, a confirm A received from B under fresh ids, so A's matcher logs it with ZERO_MATCH (A
# tracks only the confirms it sends) and no referral is enrolled. The second send is a duplicate.
at7_export() {
  local work tx msg before after rows
  work=$(mktemp -d)
  tx=$(cat /proc/sys/kernel/random/uuid)
  msg=$(cat /proc/sys/kernel/random/uuid)
  unzip -qp "$ROOT/build/libs/cce-edge.jar" 'BOOT-INF/lib/opentelemetry-proto-*.jar' > "$work/proto.jar" \
    && (cd "$work" && unzip -qo proto.jar '*.proto') \
    || { result "AT-7 export: OTLP protos from build/libs/cce-edge.jar" f "run ./gradlew bootJar"; rm -rf "$work"; return; }
  sed -e "s/bap:trial-a.example.org/bap:@A@/g" -e "s/trial-a.example.org/@B@/g" -e "s/trial-b.example.org/@A@/g" \
      -e "s/@A@/$A_ID/g" -e "s/@B@/$B_ID/g" \
      -e "s/212d4dcf-d41d-4565-85ff-9829723074fa/$tx/g" -e "s/da5a412f-b4f6-437c-94a7-ac7e8a6359b2/$msg/g" \
      "$ROOT/src/test/resources/otlp/export-confirm.json" > "$work/export.json"
  chmod -R a+rX "$work"   # grpcurl's container runs as another user
  before=$(metric a cce_events_duplicate_total)
  local i
  for i in 1 2; do
    docker run --rm -i --network cce-demo_local-a -v "$work:/w:ro" fullstorydev/grpcurl:v1.9.1 \
      -plaintext -import-path /w -proto opentelemetry/proto/collector/logs/v1/logs_service.proto \
      -d @ edge-a:4317 opentelemetry.proto.collector.logs.v1.LogsService/Export < "$work/export.json" >/dev/null \
      || result "AT-7 export: send $i accepted" f "grpcurl failed"
  done
  sleep 5
  after=$(metric a cce_events_duplicate_total)
  rows=$(sql a -c "select count(*) from matcher_event_log where data ->> 'messageId' = '$msg'")
  result "a: export sent twice, one matcher_event_log row" "$([ "$rows" = 1 ] && echo t || echo f)" "$rows row(s)"
  result "a: duplicate counted" "$([ $((after - before)) -ge 1 ] && echo t || echo f)" \
    "cce_events_duplicate_total $before -> $after"
  rm -rf "$work"
}

at7() {
  begin AT-7
  at7_export
  wait_until $((PLACED + 90)) "the second BOOKING_CONFIRMED is sent at +70 s"
  expect 60 a tracking.sql AT-7 "$REFERRAL"
}

# AT-9 (b): A's ONIX without the audit fields file, so its records arrive in full; AT-2 again, then
# the privacy search. A's ONIX is put back as it was at the end.
at9b() {
  local override="$DEMO_DIR/.at9b.override.yml"
  # The same mounts as compose.yml, less the audit fields file.
  cat > "$override" <<'EOF'
services:
  onix-a:
    volumes: !override
      - onix-config-a:/app/config
      - ../../docs/contracts/sygnal:/app/config/sygnal:ro
      - ${HEALTH_SCHEMA_DIR:?set HEALTH_SCHEMA_DIR in .env}:/app/config/schema:ro
EOF
  log "restarting A's ONIX without the audit fields file"
  compose -f "$override" up -d --force-recreate onix-a >/dev/null 2>&1
  # The config volume keeps the empty file Docker made as the mount point: delete it, then restart.
  compose exec -T onix-a rm -f /app/config/audit-fields.yaml
  compose restart onix-a >/dev/null 2>&1
  sleep 15
  local present
  present=$(compose exec -T onix-a sh -c 'test -e /app/config/audit-fields.yaml && echo yes || echo no')
  result "a: ONIX has no audit fields file" "$([ "$present" = no ] && echo t || echo f)" "$present"
  # Without the file ONIX exports each message in full (beckn-cce-converter.md section 7, item 2).
  local failed
  failed=$(compose logs --no-color onix-a 2>/dev/null | grep -c 'audit: initial config load failed')
  result "a: ONIX exports in full" "$([ "$failed" -ge 1 ] && echo t || echo f)" \
    "'audit: initial config load failed' logged $failed time(s)"
  at2
  local full
  full=$(sql a -c "select count(*) from matcher_event_log where data ->> 'referralId' = '$REFERRAL'")
  result "a: the referral tracked from full records" "$([ "$full" -ge 2 ] && echo t || echo f)" "$full event(s)"
  if "$ACCEPTANCE_DIR/check-privacy.sh" "Zarina Qwertyson" "MRN-7Q4X-0099"; then
    result "AT-9 (b): no patient data in the edges' tables, logs or Sygnal messages" t
  else
    result "AT-9 (b): no patient data in the edges' tables, logs or Sygnal messages" f "see above"
  fi
  log "restoring A's ONIX"
  compose up -d --force-recreate onix-a >/dev/null 2>&1
  rm -f "$override"
}

# AT-14: A's edge's dedi-proxy-a switches to its stub (DEDI_MODE=stub), with B's record inactive, 30 s after the
# confirm, and back to passing the query to the real DeDi at the end. The edge queries it again after 15 s.
at14() {
  begin AT-14
  wait_until $((PLACED + 30)) "B's ONIX acknowledges the confirm"
  log "setting B's record to inactive: dedi-proxy-a answers as a stub"
  DEDI_MODE=stub B_DEDI_STATE=inactive compose up -d dedi-proxy-a >/dev/null 2>&1
  wait_until $((PLACED + 75)) "received is due at +1 min"
  sygnal 60 AT-14
  expect_flags b "$(deviation_for NOT_RECEIVED)" none
  log "dedi-proxy-a back to the real DeDi"
  compose up -d dedi-proxy-a >/dev/null 2>&1
}

at15() {
  begin AT-15
  wait_until $((PLACED + 130)) "accepted is due at +2 min"
  sygnal 120 AT-2
  log "moving the MISSED judgement of accepted to now (L-18)"
  sql a -v "referral=$REFERRAL" < "$ACCEPTANCE_DIR/at-15-missed.sql"
  sygnal 180 AT-15a
  local id; id=$(deviation_for ACCEPTED)
  expect_flags centre "$id" OPEN
  begin AT-3 "$REFERRAL"
  sygnal 120 AT-15
  expect_flags b "$id" "OPEN CLOSED"
  expect_flags centre "$id" "OPEN CLOSED"
}

ensure_plan
log "$AT"
case $AT in
  AT-1) at1 ;;
  AT-2) at2 ;;
  AT-3) at3 "${2:-}" ;;
  AT-4) at4 ;;
  AT-5) at5 ;;
  AT-6) at6 ;;
  AT-7) at7 ;;
  AT-7-EXPORT) at7_export ;;
  AT-9B) at9b ;;
  AT-14) at14 ;;
  AT-15) at15 ;;
  *) echo "no scenario $1 here; see the usage" >&2; exit 2 ;;
esac
log "$AT referral ${REFERRAL:-none}"
summary
