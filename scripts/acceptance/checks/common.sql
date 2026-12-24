-- The referral's rows, as temporary views for the check files, which include this file first. It reads
-- :'referral', the referral's coordination id. A check file prints one row per check:
-- check | t or f | detail.
\set QUIET on
\set ON_ERROR_STOP on

create temp view r_enrolment as
  select * from protocol_instance where patient_id = :'referral';

create temp view r_step as
  select s.*, p.enrolled_at
    from step_instance s join protocol_instance p on p.id = s.protocol_instance_id
   where p.patient_id = :'referral';

create temp view r_deviation as
  select d.*, s.action_id
    from deviation d join r_step s on s.id = d.step_instance_id;

create temp view r_sygnal as
  select * from sygnal_deviation where referral_id = :'referral';

create temp view r_outbox as
  select o.* from sygnal_outbox o join r_sygnal d on d.id = o.sygnal_deviation_id;

create temp view r_event as
  select * from matcher_event_log where data ->> 'referralId' = :'referral';

-- One row per step of the plan: its instances, how many are COMPLETED, and the latest instance.
create temp view r_step_summary as
  select action_id,
         count(*) as instances,
         count(*) filter (where step_status = 'COMPLETED') as completed,
         count(*) filter (where sla_status is distinct from 'MET') as not_met,
         (array_agg(step_status order by created_at desc))[1] as last_status,
         (array_agg(sla_status order by created_at desc))[1] as last_sla,
         min(due_date) as first_due,
         min(enrolled_at) as enrolled_at,
         max(completed_at) as last_completed_at
    from r_step group by action_id;

-- Each step as "<instances>x, last <status>/<sla>", for a check's detail.
create temp view r_step_text as
  select action_id,
         instances || 'x, last ' || last_status || '/' || coalesce(last_sla, '-') as text
    from r_step_summary;
