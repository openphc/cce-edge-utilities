#!/bin/sh
# AT-9: no patient data leaves the HMIS (R-27). Searches the demonstration's installations A and B
# for each string given, in:
#
#   - every table of the edge's database (a data-only dump), the Sygnal outbox included,
#   - the logs of the edge (its audit converter included), PostgreSQL and Redis,
#   - every Sygnal flag the HMIS stubs of B and the centre received, when deploy/demo/compose.stubs.yml
#     is up (their ports 9082 and 9083).
#
# AT-9 (b) runs it again after A's ONIX has lost its audit fields file (run.sh AT-9b).
#
# The HMIS itself is not searched: the patient data is its own. Nor is ONIX's log, which may hold
# patient data: at info it logs every request body (D-34).
#
#   scripts/acceptance/check-privacy.sh "<patient name>" "<patient identifier>" ...
#
# Run it after the scenarios, while deploy/demo is up. It prints where each string was found, never
# the line around it. Exit status: 0 nothing found, 1 something found, 2 the search could not run.
set -u

[ $# -gt 0 ] || { echo "usage: $0 <string> [string ...]" >&2; exit 2; }

DEMO_DIR=$(CDPATH="" cd -- "$(dirname -- "$0")/../../deploy/demo" && pwd)

compose() { docker compose --project-directory "$DEMO_DIR" -f "$DEMO_DIR/compose.yml" "$@"; }

found=0
unusable=0
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# search <place> <file>: reports each string found in the file.
search() {
  place=$1; file=$2; shift 2
  for s in "$@"; do
    n=$(grep -cF -- "$s" "$file")
    if [ "$n" -gt 0 ]; then
      echo "FOUND     $place: \"$s\" on $n line(s)"
      found=1
    fi
  done
}

for f in a b; do
  for service in onix edge postgres redis; do
    if [ -z "$(compose ps -q --status running "$service-$f" 2>/dev/null)" ]; then
      echo "UNUSABLE  $service-$f is not running" >&2
      unusable=1
    fi
  done
  [ "$unusable" -eq 0 ] || continue

  if compose exec -T "postgres-$f" pg_dump --data-only -U cce_user ccedb > "$work/tables-$f" 2>"$work/err"; then
    search "tables of $f" "$work/tables-$f" "$@"
  else
    echo "UNUSABLE  tables of $f: $(head -1 "$work/err")" >&2
    unusable=1
  fi

  compose logs --no-color "edge-$f" "postgres-$f" "redis-$f" > "$work/logs-$f" 2>&1
  search "logs of $f" "$work/logs-$f" "$@"

  echo "searched  $f: $(wc -l < "$work/tables-$f") table lines, $(wc -l < "$work/logs-$f") log lines"
done

# The Sygnal messages as they arrived: the flags B's and the centre's stubs recorded.
for stub in b:9082 centre:9083; do
  if curl -sf "http://127.0.0.1:${stub#*:}/received?path=/sygnal/deviation/flag" > "$work/flags-${stub%%:*}"; then
    search "flags received by ${stub%%:*}'s stub" "$work/flags-${stub%%:*}" "$@"
    echo "searched  ${stub%%:*}'s stub: $(grep -o '"path"' "$work/flags-${stub%%:*}" | wc -l) flag(s)"
  else
    echo "skipped   ${stub%%:*}'s stub: not reachable on port ${stub#*:}"
  fi
done

if [ "$unusable" -ne 0 ]; then
  echo "Not checked: start the demonstration first (deploy/demo/README.md)." >&2
  exit 2
fi
if [ "$found" -ne 0 ]; then
  echo "AT-9 FAILED: patient data found."
  exit 1
fi
echo "AT-9 passed: none of the $# string(s) found."
