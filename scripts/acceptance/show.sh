#!/usr/bin/env bash
# Shows one referral as the demonstration's audience should see it: A's steps and their deadlines,
# A's deviations and the flags it sent, what B's and the centre's HMIS stubs received, and B's view.
#
#   scripts/acceptance/show.sh <referral>       such as ref-23a642bb
#   scripts/acceptance/show.sh                  lists the referrals A's stub placed
#
# Times are minutes:seconds after placement. Read-only: it changes nothing.
set -u
source "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

table() { compose exec -T "postgres-$1" psql -U cce_user -d ccedb -P pager=off -P footer=off -q -v "referral=$2"; }

if [ $# -eq 0 ]; then
  curl -sf "$(stub a)/referrals" \
    | jq -r '.[] | "\(.referral.coordinationId)  \(.messages | length) message(s), last: \(.messages[-1].action // "-") \(.messages[-1].lifecycleState // "")"'
  exit 0
fi
R=$1

echo "== Referral $R at A (the seeker): steps"
table a "$R" <<'SQL'
select s.action_id as step, s.step_status as status, coalesce(s.sla_status, '') as sla,
       to_char(s.due_date - p.enrolled_at, 'MI:SS') as due,
       coalesce(to_char(s.completed_at - p.enrolled_at, 'MI:SS'), '') as done
  from step_instance s join protocol_instance p on p.id = s.protocol_instance_id
 where p.patient_id = :'referral'
 order by s.created_at;
SQL

echo "== Deviations A reported (Sygnal)"
table a "$R" <<'SQL'
select d.deviation_type as type, d.severity, coalesce(d.expected_state, '') as expected,
       coalesce(d.observed_state, '') as observed, d.reporter_status as status,
       coalesce(d.respondent_status, '') as answer,
       coalesce(to_char(d.escalated_at - p.enrolled_at, 'MI:SS'), '') as escalated,
       left(d.id::text, 8) as id
  from sygnal_deviation d join protocol_instance p on p.patient_id = d.referral_id
 where d.referral_id = :'referral'
 order by d.created_at;
SQL

echo "== Flags A sent (outbox)"
table a "$R" <<'SQL'
select left(o.sygnal_deviation_id::text, 8) as id, o.receiver_id as receiver,
       o.payload -> 'message' ->> 'reporterStatus' as flag, o.status, o.attempts,
       coalesce(o.failure_reason, '') as failure,
       coalesce(to_char(o.sent_at - p.enrolled_at, 'MI:SS'), '') as sent
  from sygnal_outbox o join sygnal_deviation d on d.id = o.sygnal_deviation_id
  join protocol_instance p on p.patient_id = d.referral_id
 where d.referral_id = :'referral'
 order by o.created_at;
SQL

echo "== Flags the HMIS stubs received"
for who in b centre; do
  for id in $(deviation_ids "$R"); do
    got=$(flags "$who" "$id" | tr '\n' ' ')
    [ -n "$got" ] && echo "  $who: ${id:0:8} $got"
  done
done

echo "== B (the provider): its own record of the referral"
table b "$R" <<'SQL'
select count(*) filter (where processing_status = 'ZERO_MATCH') as "events, not tracked",
       (select count(*) from protocol_instance where patient_id = :'referral') as enrolments,
       (select count(*) from sygnal_deviation where referral_id = :'referral') as deviations
  from matcher_event_log where data ->> 'referralId' = :'referral';
SQL
