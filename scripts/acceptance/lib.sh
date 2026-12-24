# Helpers for the acceptance scripts (requirements.md section 3), sourced by run.sh and the AT scripts.
# They drive deploy/demo, compose project cce-demo, which must be up with its stubs:
#
#   docker compose --project-directory deploy/demo -f compose.yml -f compose.stubs.yml up -d
#
# Nothing here prints a key or a .env value.

ACCEPTANCE_DIR=$(CDPATH="" cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(CDPATH="" cd -- "$ACCEPTANCE_DIR/../.." && pwd)
DEMO_DIR=$ROOT/deploy/demo
CHECKS=$ACCEPTANCE_DIR/checks
# The demonstration server's copy of the repository's demonstration plan, with faster deadlines: received
# 1 min, accepted 2, attended 4, completed 6, in place of 2, 5, 15 and 25. Same url and version.
PLAN=$ROOT/deploy/demo/plans/referral-routine-demo.json
PLAN_URL=urn:cce-edge:plan:referral-routine-demo

FAILURES=0

compose() {
  docker compose --project-directory "$DEMO_DIR" -f "$DEMO_DIR/compose.yml" -f "$DEMO_DIR/compose.stubs.yml" "$@"
}

log() { printf '%s  %s\n' "$(date -u +%H:%M:%S)" "$*"; }

# sql <a|b> [psql args]: psql on the facility's database, unaligned, no headers, stopping on an error.
sql() {
  local f=$1; shift
  compose exec -T "postgres-$f" psql -U cce_user -d ccedb -At -v ON_ERROR_STOP=1 "$@"
}

# stub <a|b|centre>: the base URL of the facility's HMIS stub, as the host reaches it.
stub() {
  case $1 in
    a) echo http://127.0.0.1:9081 ;;
    b) echo http://127.0.0.1:9082 ;;
    centre) echo http://127.0.0.1:9083 ;;
  esac
}

# metric <a|b> <series>: the sum of every sample of the edge's metric whose line starts with <series>,
# such as 'cce_events_duplicate_total' or 'cce_edge_outbox_failed_total{application="cce-edge",reason="GAVE_UP"}'.
# 0 when it has none. The counters restart from 0 with the edge.
metric() {
  compose exec -T "edge-$1" wget -qO- http://127.0.0.1:8090/actuator/prometheus \
    | awk -v p="$2" 'index($0, p) == 1 { s += $NF } END { printf "%d\n", s }'
}

# start <scenario> [referral]: starts the scenario on A's stub, which also drives B's stub, and prints
# the referral's coordination id. A continuation (AT-3) is given the referral it goes on with.
start() {
  local url
  url="$(stub a)/scenarios/$1"
  [ -z "${2:-}" ] || url="$url?referral=$2"
  curl -sf -X POST "$url" | jq -er '.referral.coordinationId'
}

# flags <a|b|centre> <deviation id>: the reporterStatus of every flag the stub received for the
# deviation, in order, one per line.
flags() {
  curl -sf "$(stub "$1")/received?path=/sygnal/deviation/flag" \
    | jq -r --arg id "$2" '.[] | select(.body.message.id == $id) | .body.message.reporterStatus'
}

# result <check> <t|f> [detail]: records one check's result.
result() {
  if [ "$2" = t ]; then
    printf '  PASS  %-50s %s\n' "$1" "${3:-}"
  else
    printf '  FAIL  %-50s %s\n' "$1" "${3:-}"
    FAILURES=$((FAILURES + 1))
  fi
}

# checks <a|b> <file> <AT-n> <referral> [name=value ...]: runs the file's checks for the scenario once,
# after checks/common.sql, and prints their rows, check|t or f|detail. The file reads :'at',
# :'referral' and any name given. psql runs in the database's container, so the files go in on stdin.
checks() {
  local f=$1 file=$2 at=$3 referral=$4; shift 4
  local args=(-F '|' -v "at=$at" -v "referral=$referral")
  local v
  for v in "$@"; do args+=(-v "$v"); done
  cat "$CHECKS/common.sql" "$CHECKS/$file" | sql "$f" "${args[@]}"
}

# expect <seconds> <a|b> <file> <AT-n> <referral> [name=value ...]: runs the checks again every 10
# seconds until all pass or the time is up, then records the last result. With 0 seconds, runs once.
expect() {
  local seconds=$1; shift
  local end=$((SECONDS + seconds)) out
  while :; do
    if ! out=$(checks "$@" 2>&1); then
      result "$3 checks on $1" f "$(echo "$out" | head -1)"
      return
    fi
    echo "$out" | awk -F'|' '$2 != "t" { bad = 1 } END { exit bad }' && break
    [ "$SECONDS" -lt "$end" ] || break
    sleep 10
  done
  local name ok detail
  while IFS='|' read -r name ok detail; do
    [ -n "$name" ] && result "$1: $name" "$ok" "$detail"
  done <<< "$out"
}

# wait_until <epoch seconds> <why>: sleeps until then.
wait_until() {
  local now; now=$(date +%s)
  if [ "$1" -gt "$now" ]; then
    log "waiting $(($1 - now))s: $2"
    sleep $(($1 - now))
  fi
}

# placed_at <referral>: when A placed the referral, as epoch seconds, from A's enrolment.
placed_at() {
  sql a -c "select extract(epoch from enrolled_at)::bigint from protocol_instance where patient_id = '$1'"
}

# deviation_ids <referral> [deviation_type]: A's sygnal_deviation ids for the referral, oldest first.
deviation_ids() {
  sql a -c "select id from sygnal_deviation where referral_id = '$1' ${2:+and deviation_type = '$2'} order by created_at"
}

# post_plan <a|b> <plan file>: posts the plan to the edge, as scripts/post-plans.sh does, from a curl
# container on the facility's own network (the edge publishes no port). Prints the HTTP status, then
# the answer's body.
post_plan() {
  jq -n --rawfile plan "$2" '{planDefinitionJson: $plan}' \
    | docker run --rm -i --network "cce-demo_local-$1" curlimages/curl:8.11.1 -s -w '\n%{http_code}\n' \
        -H 'Content-Type: application/json' --data-binary @- \
        "http://edge-$1:8090/v1/protocol/protocol-definitions"
}

# summary: prints the outcome and exits 0 when every check passed.
summary() {
  if [ "$FAILURES" -eq 0 ]; then
    log "PASSED"
    exit 0
  fi
  log "FAILED: $FAILURES check(s)"
  exit 1
}
