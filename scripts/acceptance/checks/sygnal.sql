-- The Sygnal checks of AT-2, AT-3, AT-4, AT-14 and AT-15 (requirements.md section 3), on A's database,
-- after common.sql. Reads :'at', :'referral', :'b' (B's subscriber id) and :'centre' (the centre's).
-- A scenario checked in two stages has a second name for its first stage: AT-4a while B's ONIX is
-- stopped, AT-15a once the deviation is escalated. The flags the stubs received are checked by run.sh.
select :'at' = 'AT-2' as at2, :'at' = 'AT-3' as at3, :'at' = 'AT-4a' as at4a, :'at' = 'AT-4' as at4,
       :'at' = 'AT-14' as at14, :'at' = 'AT-15a' as at15a, :'at' = 'AT-15' as at15 \gset

-- Each outbox row of the referral as "<receiver> <reporterStatus> <status>", for a detail.
create temp view r_outbox_text as
  select string_agg(case o.receiver_id when :'b' then 'B' when :'centre' then 'centre' else o.receiver_id end
                    || ' ' || coalesce(o.payload -> 'message' ->> 'reporterStatus', '?')
                    || ' ' || o.status, ', ' order by o.created_at) as text
    from r_outbox o;

-- AT-2, not accepted: accepted OVERDUE; one SLA_BREACH, MEDIUM, OPEN deviation against B, sent to B
-- and acknowledged by B; no flag addressed to A itself.
\if :at2
select 'accepted OVERDUE', coalesce(bool_and(sla_status = 'OVERDUE'), false),
       coalesce(string_agg(step_status || '/' || coalesce(sla_status, '-'), ','), 'none')
  from r_step where action_id = 'accepted';
select 'one SLA_BREACH MEDIUM OPEN deviation for accepted',
       count(*) = 1 and bool_and(deviation_type = 'SLA_BREACH' and severity = 'MEDIUM'
                                 and reporter_status = 'OPEN' and expected_state = 'ACCEPTED'),
       coalesce(string_agg(deviation_type || ' ' || severity || ' ' || reporter_status || ' '
                           || expected_state, ', '), 'none')
  from r_sygnal;
select 'against B', coalesce(bool_and(counterparty_id = :'b'), false), coalesce(string_agg(counterparty_id, ','), 'none')
  from r_sygnal;
select 'flag SENT to B', count(*) filter (where receiver_id = :'b' and status = 'SENT') = 1,
       coalesce((select text from r_outbox_text), 'none') from r_outbox;
select 'respondentStatus ACKNOWLEDGED', coalesce(bool_and(respondent_status = 'ACKNOWLEDGED'), false),
       coalesce(string_agg(coalesce(respondent_status, 'none'), ','), 'none') from r_sygnal;
select 'no flag to A itself', count(*) filter (where receiver_id = participant_id) = 0,
       count(*) filter (where receiver_id = participant_id) || ' row(s)' from r_outbox;
\endif

-- AT-3, late acceptance: accepted COMPLETED with its OVERDUE kept; attended still due at +4 min; the
-- deviation CLOSED, and its closing flag SENT to B.
\if :at3
select 'accepted COMPLETED, still OVERDUE',
       coalesce(bool_or(step_status = 'COMPLETED' and sla_status = 'OVERDUE'), false),
       coalesce(string_agg(step_status || '/' || coalesce(sla_status, '-'), ','), 'none')
  from r_step where action_id = 'accepted';
select 'attended still due at +4 min',
       coalesce(bool_and(first_due = enrolled_at + interval '4 minutes'), false),
       coalesce(to_char(max(first_due - enrolled_at), 'MI:SS'), 'none')
  from r_step_summary where action_id = 'attended';
select 'deviation CLOSED', coalesce(bool_and(reporter_status = 'CLOSED'), false),
       coalesce(string_agg(expected_state || ' ' || reporter_status, ','), 'none')
  from r_sygnal where expected_state = 'ACCEPTED';
select 'closing flag SENT to B',
       count(*) filter (where receiver_id = :'b' and status = 'SENT'
                        and payload -> 'message' ->> 'reporterStatus' = 'CLOSED') = 1,
       coalesce((select text from r_outbox_text), 'none') from r_outbox;
\endif

-- AT-4, not received. AT-4a, B's ONIX stopped: received OVERDUE and a NOT_RECEIVED deviation, its
-- flag not yet sent. AT-4, B's ONIX back: the flag SENT after more than one attempt.
\if :at4a
select 'enrolled', count(*) = 1, count(*) || ' enrolment(s)' from r_enrolment;
select 'received OVERDUE', coalesce(bool_and(sla_status = 'OVERDUE'), false),
       coalesce(string_agg(step_status || '/' || coalesce(sla_status, '-'), ','), 'none')
  from r_step where action_id = 'received';
select 'NOT_RECEIVED deviation recorded', count(*) filter (where deviation_type = 'NOT_RECEIVED') = 1,
       coalesce(string_agg(deviation_type || ' ' || severity, ','), 'none') from r_sygnal;
select 'flag waiting, retried', coalesce(bool_and(status = 'PENDING' and attempts >= 1), false),
       coalesce(string_agg(status || ' after ' || attempts || ' attempt(s), last '
                           || coalesce(last_status_code::text, 'no answer'), ','), 'none')
  from r_outbox;
\endif
\if :at4
select 'flag SENT to B after retries',
       count(*) filter (where receiver_id = :'b' and status = 'SENT' and attempts > 1) = 1,
       coalesce(string_agg(receiver_id || ' ' || status || ' after ' || attempts || ' attempt(s)', ','), 'none')
  from r_outbox;
\endif

-- AT-14, counter-party not live: the NOT_RECEIVED deviation recorded; its outbox row FAILED with
-- NOT_REGISTERED, never sent.
\if :at14
select 'NOT_RECEIVED deviation recorded', count(*) filter (where deviation_type = 'NOT_RECEIVED') = 1,
       coalesce(string_agg(deviation_type || ' ' || severity, ','), 'none') from r_sygnal;
select 'outbox FAILED NOT_REGISTERED',
       count(*) = 1 and bool_and(status = 'FAILED' and failure_reason = 'NOT_REGISTERED'),
       coalesce(string_agg(status || ' ' || coalesce(failure_reason, '-'), ','), 'none') from r_outbox;
select 'nothing sent through ONIX', coalesce(bool_and(sent_at is null and last_status_code is null), false),
       coalesce(string_agg('sent_at ' || coalesce(sent_at::text, 'none') || ', status '
                           || coalesce(last_status_code::text, 'none'), ','), 'none') from r_outbox;
\endif

-- AT-15, missed and escalated. AT-15a, once the MISSED_DATE_REACHED row is due: accepted MISSED; the
-- deviation escalated, its flag SENT to the centre. AT-15, after B's late acceptance: the deviation
-- CLOSED, and the closing flag SENT to both B and the centre.
\if :at15a
select 'accepted MISSED', coalesce(bool_and(sla_status = 'MISSED'), false),
       coalesce(string_agg(step_status || '/' || coalesce(sla_status, '-'), ','), 'none')
  from r_step where action_id = 'accepted';
select 'deviation escalated', coalesce(bool_and(escalated_at is not null), false),
       coalesce(string_agg(reporter_status || ', escalated ' || coalesce(to_char(escalated_at, 'HH24:MI:SS'), 'no'), ','), 'none')
  from r_sygnal where expected_state = 'ACCEPTED';
select 'flag SENT to the centre',
       count(*) filter (where receiver_id = :'centre' and status = 'SENT'
                        and payload -> 'message' ->> 'reporterStatus' = 'OPEN') = 1,
       coalesce((select text from r_outbox_text), 'none') from r_outbox;
\endif
\if :at15
select 'deviation CLOSED', coalesce(bool_and(reporter_status = 'CLOSED'), false),
       coalesce(string_agg(expected_state || ' ' || reporter_status, ','), 'none')
  from r_sygnal where expected_state = 'ACCEPTED';
select 'closing flag SENT to B and the centre',
       count(*) filter (where receiver_id in (:'b', :'centre') and status = 'SENT'
                        and payload -> 'message' ->> 'reporterStatus' = 'CLOSED') = 2,
       coalesce((select text from r_outbox_text), 'none') from r_outbox;
\endif
