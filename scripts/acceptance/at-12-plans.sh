#!/usr/bin/env bash
# AT-12, plans (requirements.md section 3), on A's edge.
#
#   scripts/acceptance/at-12-plans.sh ab    (a) a plan with a before-start relatedAction, and (b) the
#                                           demonstration plan again, same version: both refused,
#                                           no row added
#   scripts/acceptance/at-12-plans.sh c     (c) retire the demonstration plan, post its version 1.1.0
#                                           with accepted at 7 minutes, wait for one cache refresh,
#                                           place R2: R2's accepted due at +7 min, and the retired
#                                           version matches no event
#
# (c) needs every deadline of version 1.0.0 judged (R-11), which the 1-day grace of MISSED puts a day
# after the last referral. Run it last, on a fresh stack (docker compose down -v, then up), with the
# plan posted. Exit status: 0 passed, 1 failed, 2 bad usage.
set -u
source "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

plans() { sql a -c "select count(*) from protocol_definition"; }

# refused <check> <plan file>: posts the plan to A's edge and records whether it was refused with no
# row added.
refused() {
  local before after answer status
  before=$(plans)
  answer=$(post_plan a "$2")
  status=$(echo "$answer" | tail -1)
  after=$(plans)
  result "$1: refused" "$([ "${status:0:1}" = 4 ] && echo t || echo f)" \
    "HTTP $status: $(echo "$answer" | head -n -1 | jq -r '.message // .detail // .' 2>/dev/null | head -c 150)"
  result "$1: no row added" "$([ "$before" = "$after" ] && echo t || echo f)" "$before -> $after plans"
}

ab() {
  log "AT-12 (a): a relatedAction with before-start"
  jq '.url = "urn:cce-edge:plan:at-12-before-start"
      | .action |= map(if .id == "accepted" then .relatedAction[0].relationship = "before-start" else . end)' \
    "$PLAN" > "$work/before-start.json"
  refused "AT-12 (a) before-start" "$work/before-start.json"
  log "AT-12 (b): the demonstration plan again, same version"
  refused "AT-12 (b) same version" "$PLAN"
}

c() {
  local id answer status
  id=$(sql a -c "select id from protocol_definition where url = '$PLAN_URL' and version = '1.0.0' and status = 'ACTIVE'")
  [ -n "$id" ] || { result "AT-12 (c): version 1.0.0 active on A" f "post it first"; return; }
  local open
  open=$(sql a -c "select count(*) from protocol_instance where protocol_definition_id = '$id' and status = 'ACTIVE'")
  [ "$open" = 0 ] || log "AT-12 (c): warning, $open referral(s) of 1.0.0 still ACTIVE (R-11)"

  log "AT-12 (c): retiring 1.0.0 ($id)"
  answer=$(docker run --rm --network cce-demo_local-a curlimages/curl:8.11.1 -s -w '\n%{http_code}\n' \
             -X POST "http://edge-a:8090/v1/protocol/protocol-definitions/$id/retire")
  status=$(echo "$answer" | tail -1)
  result "AT-12 (c): 1.0.0 retired" "$([ "$status" = 200 ] && echo t || echo f)" "HTTP $status"

  log "AT-12 (c): posting 1.1.0, accepted at 7 minutes"
  jq '.version = "1.1.0"
      | .action |= map(if .id == "accepted" then .relatedAction[0].offsetDuration.value = 7 else . end)' \
    "$PLAN" > "$work/v1.1.0.json"
  answer=$(post_plan a "$work/v1.1.0.json")
  status=$(echo "$answer" | tail -1)
  result "AT-12 (c): 1.1.0 stored" "$([ "${status:0:1}" = 2 ] && echo t || echo f)" "HTTP $status"
  log "AT-12 (c): waiting 65s for the matcher's cache refresh"
  sleep 65

  local r2 placed i
  r2=$(start AT-2) || { result "AT-12 (c): R2 placed" f "could not start AT-2 on A's stub"; return; }
  for i in $(seq 30); do
    placed=$(placed_at "$r2")
    [ -n "$placed" ] && break
    sleep 2
  done
  log "AT-12 (c): R2 is $r2"
  local name ok detail
  while IFS='|' read -r name ok detail; do
    result "AT-12 (c): $name" "$ok" "$detail"
  done < <(sql a -F '|' -c "
    select 'R2 enrolled under 1.1.0', count(*) = 1 and bool_and(d.version = '1.1.0'),
           coalesce(string_agg(d.version || ' ' || d.status, ','), 'none')
      from protocol_instance p join protocol_definition d on d.id = p.protocol_definition_id
     where p.patient_id = '$r2';
    select 'R2 accepted due at +7 min', coalesce(bool_and(s.due_date = p.enrolled_at + interval '7 minutes'), false),
           coalesce(string_agg(to_char(s.due_date - p.enrolled_at, 'MI:SS'), ','), 'none')
      from step_instance s join protocol_instance p on p.id = s.protocol_instance_id
     where p.patient_id = '$r2' and s.action_id = 'accepted';
    select 'retired 1.0.0 matches no event', count(*) = 0, count(*) || ' enrolment(s) under 1.0.0 since'
      from protocol_instance p
     where p.protocol_definition_id = '$id'
       and p.enrolled_at > (select updated_at from protocol_definition where id = '$id');")
}

case ${1:-} in
  ab) ab ;;
  c) c ;;
  *) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
summary
