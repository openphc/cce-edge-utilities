-- AT-15: brings the MISSED judgement of the referral's accepted step forward to now, in place of
-- waiting the 1-day grace (L-18). Run on A's database once accepted is OVERDUE, with :'referral' set:
--
--   psql -v referral=<coordination id> < at-15-missed.sql
--
-- The SLA observer then marks accepted MISSED at its next pass, and the notifier escalates.
\set ON_ERROR_STOP on
update step_sla_state_transition t
   set process_by = now(), next_attempt_at = now()
  from step_instance s join protocol_instance p on p.id = s.protocol_instance_id
 where t.step_instance_id = s.id
   and p.patient_id = :'referral'
   and s.action_id = 'accepted'
   and t.transition_type = 'MISSED_DATE_REACHED'
   and not t.is_processed
returning 'moved MISSED_DATE_REACHED of accepted to ' || to_char(t.process_by, 'HH24:MI:SS');
