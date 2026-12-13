-- =====================================================================
-- Dojo Kaizen CRM · 07 · Resolve identities and create the starting segments
-- Run after 06_seed_sources.sql. Safe to run again: the second run resolves
-- nothing new and the segments are only inserted if they do not exist.
-- =====================================================================

select * from run_resolution();

insert into segment (name, description, criteria, is_journey)
select name, description, criteria, is_journey from (values
  (1, 'Trial class, never joined',
   'Conversion. People who took a free trial class and never paid a fee. They came through the sign-up sheets, which carry no email, so WhatsApp is the only channel we can legally use.',
   '{"has_type":"trial_class","lacks_type":"fee","channel":"whatsapp"}'::jsonb, false),
  (2, 'Former members to win back',
   'Reactivation. Paid fees in the past, stopped, nothing from them in 9+ months, email consent. Stop after 2 messages; whoever ignores both is suppressed for 12 months.',
   '{"lifecycle":["former_member"],"min_days_since_last":270,"channel":"email"}'::jsonb, false),
  (3, 'Judogi due for replacement',
   'Replenishment. Active members whose last judogi from our shop is 12+ months old.',
   '{"lifecycle":["member","veteran"],"bought_category":"judogi","min_months_since_judogi":12,"channel":"email"}'::jsonb, false),
  (4, 'Re-permission: email consent older than 24 months',
   'Consent collected long ago and never confirmed. Ask again before the law decides for us.',
   '{"min_months_since_consent":24,"channel":"email"}'::jsonb, false),
  (5, 'JOURNEY · Trial class → membership (14-day window)',
   'Trigger: a trial-class sign-up. Enters: took a trial class in the last 14 days, has never paid a fee, WhatsApp consent. Excluded: anyone who already pays a fee, no consent, merged ids, and the 20% control group. Success: share who pay a first fee within 30 days, treated vs control.',
   '{"has_type":"trial_class","lacks_type":"fee","max_days_since_trial":14,"channel":"whatsapp","exclude_control":true}'::jsonb, true)
) v(ord, name, description, criteria, is_journey)
where not exists (select 1 from segment s where s.name = v.name)
order by ord;

select segment_id, name, live_count from segment_live order by segment_id;
select * from data_quality order by ord;
