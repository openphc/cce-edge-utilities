-- The tracking checks of AT-1, AT-5, AT-6, AT-7, AT-11 and AT-13 (requirements.md section 3), after
-- common.sql. Run on A's database, except AT-11, which runs on B's. Reads :'at' and :'referral'.
select :'at' = 'AT-1' as at1, :'at' = 'AT-5' as at5, :'at' = 'AT-6' as at6, :'at' = 'AT-7' as at7,
       :'at' = 'AT-11' as at11, :'at' = 'AT-13' as at13 \gset

-- AT-1, on time: one enrolment, still ACTIVE (L-8); every step instance COMPLETED and MET, with more
-- than one instance of received, accepted and attended (L-9); no deviation; nothing in the outbox.
\if :at1
select 'enrolled once', count(*) = 1, count(*) || ' enrolment(s)' from r_enrolment;
select 'enrolment stays ACTIVE', coalesce(bool_and(status = 'ACTIVE'), false), string_agg(status, ',')
  from r_enrolment;
select 'every step COMPLETED and MET',
       count(*) > 0 and count(*) filter (where step_status = 'COMPLETED' and sla_status = 'MET') = count(*),
       count(*) filter (where step_status = 'COMPLETED' and sla_status = 'MET') || ' of ' || count(*)
  from r_step;
select 'completed reached', count(*) filter (where step_status = 'COMPLETED') > 0,
       count(*) filter (where step_status = 'COMPLETED') || ' completed instance(s)' from r_step where action_id = 'completed';
select 'received, accepted, attended repeated (L-9)',
       count(*) = 3 and bool_and(instances > 1),
       string_agg(action_id || ' ' || instances || 'x', ', ' order by action_id)
  from r_step_summary where action_id in ('received', 'accepted', 'attended');
select 'no deviation', count(*) = 0, count(*) || ' row(s)' from r_deviation;
select 'nothing in the outbox', count(*) = 0, count(*) || ' sygnal_deviation row(s)' from r_sygnal;
\endif

-- AT-5, declined at receipt: received and declined COMPLETED; the enrolment stays ACTIVE; accepted
-- OVERDUE, with a deviation row the notifier has judged, but no sygnal_deviation and no outbox row
-- (L-8).
\if :at5
select 'received COMPLETED', coalesce(bool_or(step_status = 'COMPLETED'), false), coalesce(string_agg(step_status, ','), 'none')
  from r_step where action_id = 'received';
select 'declined COMPLETED', coalesce(bool_or(step_status = 'COMPLETED'), false), coalesce(string_agg(step_status, ','), 'none')
  from r_step where action_id = 'declined';
select 'enrolment stays ACTIVE', coalesce(bool_and(status = 'ACTIVE'), false), string_agg(status, ',')
  from r_enrolment;
select 'accepted OVERDUE', coalesce(bool_and(sla_status = 'OVERDUE'), false),
       coalesce(string_agg(step_status || '/' || coalesce(sla_status, '-'), ','), 'none')
  from r_step where action_id = 'accepted';
select 'deviation row recorded and judged', count(*) filter (where reported_at is not null) > 0,
       coalesce(string_agg(deviation_type || ' ' || action_id
                           || case when reported_at is null then ' (not yet judged)' else '' end, ', '), 'none')
  from r_deviation;
select 'no sygnal_deviation', count(*) = 0, count(*) || ' row(s)' from r_sygnal;
select 'nothing in the outbox', count(*) = 0, count(*) || ' row(s)' from r_outbox;
\endif

-- AT-6, skipped acceptance: accepted and attended COMPLETED at the same time, both MET; no
-- ORDER_VIOLATION, no deviation, no flag.
\if :at6
select 'accepted COMPLETED and MET',
       coalesce(bool_or(step_status = 'COMPLETED' and sla_status = 'MET'), false),
       coalesce(string_agg(step_status || '/' || coalesce(sla_status, '-'), ','), 'none')
  from r_step where action_id = 'accepted';
select 'attended COMPLETED and MET',
       coalesce(bool_or(step_status = 'COMPLETED' and sla_status = 'MET'), false),
       coalesce(string_agg(step_status || '/' || coalesce(sla_status, '-'), ','), 'none')
  from r_step where action_id = 'attended';
select 'completed at the same time',
       count(distinct completed_at) = 1 and count(*) = 2,
       coalesce(string_agg(action_id || ' ' || to_char(completed_at, 'HH24:MI:SS.MS'), ', '), 'none')
  from r_step where action_id in ('accepted', 'attended') and step_status = 'COMPLETED';
select 'no ORDER_VIOLATION', count(*) filter (where deviation_type = 'ORDER_VIOLATION') = 0,
       count(*) filter (where deviation_type = 'ORDER_VIOLATION') || ' row(s)' from r_deviation;
select 'no deviation', count(*) = 0, count(*) || ' row(s)' from r_deviation;
select 'no flag', count(*) = 0, count(*) || ' sygnal_deviation row(s)' from r_sygnal;
\endif

-- AT-7, repeats: the second on_status BOOKING_CONFIRMED adds a completed received and a completed
-- accepted, all MET (L-9): received 3 (on_confirm and both on_status), accepted 2. attended keeps one
-- instance, due 4 minutes after placement. No deviation.
\if :at7
select 'received 3 instances, all MET', coalesce(bool_and(completed = 3 and not_met = 0), false),
       coalesce((select text from r_step_text where action_id = 'received'), 'none')
  from r_step_summary where action_id = 'received';
select 'accepted 2 instances, all MET', coalesce(bool_and(completed = 2 and not_met = 0), false),
       coalesce((select text from r_step_text where action_id = 'accepted'), 'none')
  from r_step_summary where action_id = 'accepted';
select 'attended one instance, due at +4 min',
       coalesce(bool_and(instances = 1 and first_due = enrolled_at + interval '4 minutes'), false),
       coalesce(max(instances) || 'x, due +' || to_char(max(first_due - enrolled_at), 'MI:SS'), 'none')
  from r_step_summary where action_id = 'attended';
select 'no deviation', count(*) = 0, count(*) || ' row(s)' from r_deviation;
\endif

-- AT-11, provider side, on B: no enrolment for the referral; B's events ZERO_MATCH; B holds no
-- deviation (also AT-2's check at B).
\if :at11
select 'B has no enrolment', count(*) = 0, count(*) || ' enrolment(s)' from r_enrolment;
select 'B logged the events, all ZERO_MATCH',
       count(*) > 0 and count(*) filter (where processing_status = 'ZERO_MATCH') = count(*),
       count(*) filter (where processing_status = 'ZERO_MATCH') || ' of ' || count(*) || ' ZERO_MATCH'
  from r_event;
select 'B holds no deviation', count(*) = 0, count(*) || ' sygnal_deviation row(s)' from r_sygnal;
\endif

-- AT-13, edge outage: the confirm and on_confirm A's ONIX exported while A's edge was down arrived
-- through ONIX's retry, and the referral is enrolled once. If ONIX gave up, they are missing (L-1).
\if :at13
select 'confirm and on_confirm arrived',
       count(distinct data ->> 'action') filter (where data ->> 'action' in ('confirm', 'on_confirm')) = 2,
       coalesce(string_agg(data ->> 'action' || ' ' || processing_status, ', ' order by received_at), 'none')
  from r_event;
select 'enrolled once', count(*) = 1, count(*) || ' enrolment(s)' from r_enrolment;
\endif
