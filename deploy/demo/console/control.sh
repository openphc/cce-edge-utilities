#!/usr/bin/env bash
# demo-control: runs the job the console asked for, on the server, where Docker is. The console writes
# the job's name to <control>/request; systemd starts this when it appears (setup.sh). It writes
# <control>/job.json, the job's state, and <control>/job.log, its output, which the console shows.
#
#   reset     scripts/acceptance/reset.sh: a clean demonstration, about 2 minutes
#   privacy   scripts/acceptance/check-privacy.sh with the stubs' patient name and identifier (AT-9)
set -u
CONTROL=${CONTROL_DIR:-$HOME/demo/control}
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)
PATIENT_NAME=${PATIENT_NAME:-Zarina Qwertyson}
PATIENT_IDENTIFIER=${PATIENT_IDENTIFIER:-MRN-7Q4X-0099}

[ -f "$CONTROL/request" ] || exit 0
job=$(head -1 "$CONTROL/request" | tr -cd 'a-z')
started=$(date -u +%FT%TZ)

state() {
  printf '{"job":"%s","status":"%s","startedAt":"%s","finishedAt":%s,"exitCode":%s}\n' \
    "$job" "$1" "$started" "$2" "$3" > "$CONTROL/.job.json"
  mv -f "$CONTROL/.job.json" "$CONTROL/job.json"
}

: > "$CONTROL/job.log"
state running null null
rm -f "$CONTROL/request"

case "$job" in
  reset)   "$ROOT/scripts/acceptance/reset.sh" >> "$CONTROL/job.log" 2>&1 ;;
  privacy) "$ROOT/scripts/acceptance/check-privacy.sh" "$PATIENT_NAME" "$PATIENT_IDENTIFIER" >> "$CONTROL/job.log" 2>&1 ;;
  *)       echo "no job '$job'" >> "$CONTROL/job.log"; false ;;
esac
rc=$?
state "$([ "$rc" -eq 0 ] && echo passed || echo failed)" "\"$(date -u +%FT%TZ)\"" "$rc"
