-- =====================================================================
-- Dojo Kaizen CRM · 04 · Derived attributes, segments, data quality
-- Everything here is computed from the data. Nothing is typed in by hand.
-- =====================================================================

-- ---------------------------------------------------------------------
-- One row per live person with every derived attribute.
-- Recency is measured against crm_settings.as_of_date (reproducible).
-- ---------------------------------------------------------------------
create or replace view contact_profile as
with asof as (select value::date as d from crm_settings where key = 'as_of_date'),
agg as (
  select contact_id,
         count(*)                                                         as n_interactions,
         min(occurred_at)::date                                           as first_seen,
         max(occurred_at)::date                                           as last_interaction,
         count(*) filter (where type = 'fee')                             as n_fees,
         count(*) filter (where type = 'shop_order')                      as n_orders,
         count(*) filter (where type in ('trial_class','seminar','championship')) as n_events,
         coalesce(sum(amount_eur), 0)                                     as total_spend,
         coalesce(sum(amount_eur) filter (where type = 'shop_order'), 0)  as shop_spend,
         (max(occurred_at) filter (where type = 'fee'))::date             as last_fee,
         (max(occurred_at) filter (where type = 'shop_order'))::date      as last_order,
         (max(occurred_at) filter (where type = 'trial_class'))::date     as last_trial,
         (max(occurred_at) filter (where type = 'shop_order' and category = 'judogi'))::date as last_judogi,
         coalesce(array_agg(distinct category) filter (where category is not null), '{}') as categories
    from interaction group by contact_id
),
src as (
  select contact_id,
         array_agg(distinct source_name order by source_name) as sources,
         count(*) filter (where match_method <> 'exact_duplicate') as n_source_rows
    from contact_source_link group by contact_id
),
first_src as (
  select distinct on (contact_id) contact_id, source_name as first_source
    from interaction order by contact_id, occurred_at, source_name
)
select c.contact_id, c.display_name, c.email_norm, c.phone_norm, c.city,
       c.lifecycle_stage, c.current_belt, c.current_plan, c.member_since,
       c.consent_email, c.consent_email_date, c.consent_whatsapp, c.consent_whatsapp_date,
       a.first_seen, a.last_interaction,
       (asof.d - a.last_interaction)                       as days_since_last,
       coalesce(a.n_interactions, 0)                       as n_interactions,
       coalesce(a.n_fees, 0)                               as n_fees,
       coalesce(a.n_orders, 0)                             as n_orders,
       coalesce(a.n_events, 0)                             as n_events,
       coalesce(a.total_spend, 0)                          as total_spend,
       coalesce(a.shop_spend, 0)                           as shop_spend,
       a.last_fee, a.last_order, a.last_trial, a.last_judogi,
       coalesce(a.categories, '{}')                        as categories,
       coalesce(s.sources, '{}')                           as sources,
       coalesce(s.n_source_rows, 0)                        as n_source_rows,
       f.first_source,
       (c.email_norm is not null and c.consent_email)      as reachable_email,
       (c.phone_norm is not null and c.consent_whatsapp)   as reachable_whatsapp,
       -- fixed 20 % holdout, deterministic per contact (same answer on every machine)
       (('x' || substr(md5('kaizen-holdout-' || c.contact_id), 1, 7))::bit(28)::int % 100) < 20 as in_control_group,
       c.name_norm
  from contact c
  cross join asof
  left join agg a       on a.contact_id = c.contact_id
  left join src s       on s.contact_id = c.contact_id
  left join first_src f on f.contact_id = c.contact_id
 where c.merged_into is null;

-- ---------------------------------------------------------------------
-- Segments. A segment is a JSON rule. Keys (all optional):
--   lifecycle            ["lead","customer","member","veteran","former_member"]
--   min_days_since_last  int      max_days_since_last  int
--   min_total_spend      number   max_total_spend      number
--   has_type / lacks_type          interaction type (trial_class, fee, shop_order, seminar, championship)
--   bought_category / not_bought_category   judogi, cinturon, protecciones, bolsa, textil
--   min_months_since_judogi  int  (replenishment)
--   min_months_since_consent int  (re-permission)
--   max_days_since_trial int      (journey trigger: trial class in the last N days)
--   first_source         cuotas | tienda | eventos
--   channel              email | whatsapp   (anything else is treated as email)
--   exclude_control      true → the 20 % holdout is kept out of the audience
--
-- _segment_rule applies the rule ONLY. It is not callable from the website.
-- ---------------------------------------------------------------------
create or replace function _segment_rule(criteria jsonb) returns setof contact_profile
language sql stable as $$
  select p.* from contact_profile p, crm_settings s
   where s.key = 'as_of_date'
     and (jsonb_typeof(criteria->'lifecycle') is distinct from 'array'
          or jsonb_array_length(criteria->'lifecycle') = 0
          or p.lifecycle_stage in (select jsonb_array_elements_text(criteria->'lifecycle')))
     and (nullif(criteria->>'min_days_since_last','') is null or p.days_since_last >= (criteria->>'min_days_since_last')::int)
     and (nullif(criteria->>'max_days_since_last','') is null or p.days_since_last <= (criteria->>'max_days_since_last')::int)
     and (nullif(criteria->>'min_total_spend','') is null or p.total_spend >= (criteria->>'min_total_spend')::numeric)
     and (nullif(criteria->>'max_total_spend','') is null or p.total_spend <= (criteria->>'max_total_spend')::numeric)
     and (nullif(criteria->>'has_type','') is null
          or exists (select 1 from interaction i where i.contact_id = p.contact_id and i.type = criteria->>'has_type'))
     and (nullif(criteria->>'lacks_type','') is null
          or not exists (select 1 from interaction i where i.contact_id = p.contact_id and i.type = criteria->>'lacks_type'))
     and (nullif(criteria->>'bought_category','') is null or (criteria->>'bought_category') = any (p.categories))
     and (nullif(criteria->>'not_bought_category','') is null or not ((criteria->>'not_bought_category') = any (p.categories)))
     and (nullif(criteria->>'min_months_since_judogi','') is null
          or p.last_judogi <= s.value::date - make_interval(months => (criteria->>'min_months_since_judogi')::int))
     and (nullif(criteria->>'min_months_since_consent','') is null
          or (case when criteria->>'channel' = 'whatsapp' then p.consent_whatsapp_date else p.consent_email_date end)
             <= s.value::date - make_interval(months => (criteria->>'min_months_since_consent')::int))
     and (nullif(criteria->>'max_days_since_trial','') is null
          or s.value::date - p.last_trial <= (criteria->>'max_days_since_trial')::int)
     and (nullif(criteria->>'first_source','') is null or p.first_source = criteria->>'first_source')
$$;

-- The audience. Consent is applied HERE, at the bottom of the query, and there
-- is no parameter to switch it off: no route through the website can return a
-- person who has not consented on the chosen channel.
create or replace function segment_members(criteria jsonb) returns setof contact_profile
language sql stable security definer set search_path = public as $$
  select p.* from _segment_rule(criteria) p
   where (case when criteria->>'channel' = 'whatsapp' then p.reachable_whatsapp else p.reachable_email end)
     and not (coalesce((criteria->>'exclude_control')::boolean, false) and p.in_control_group)
   order by p.contact_id
$$;

-- Counts only (no rows): how the rule narrows down to the audience.
create or replace function segment_funnel(criteria jsonb)
returns table (matching_rule bigint, reachable bigint, held_out bigint, audience bigint)
language sql stable security definer set search_path = public as $$
  with r as (select * from _segment_rule(criteria)),
       ok as (select * from r where case when criteria->>'channel' = 'whatsapp' then reachable_whatsapp else reachable_email end)
  select (select count(*) from r),
         (select count(*) from ok),
         (select count(*) from ok where coalesce((criteria->>'exclude_control')::boolean, false) and in_control_group),
         (select count(*) from segment_members(criteria))
$$;

-- Saved segments with their live count (re-run every time it is read).
create or replace view segment_live as
select s.segment_id, s.name, s.description, s.criteria, s.is_journey, s.created_at,
       (select audience from segment_funnel(s.criteria)) as live_count
  from segment s;

-- ---------------------------------------------------------------------
-- Resolution summary for the screens (cumulative, read from the tables,
-- so it is true whatever the last run returned).
-- ---------------------------------------------------------------------
create or replace view resolution_summary as
select 1 as ord, 'Source rows loaded' as label,
       (select count(*) from source_row_norm)::int as value, 'cuotas + tienda + eventos, as they arrived' as note
union all select 2, 'Pass 1 · same email',
       (select count(*) from contact_source_link where match_method in ('p1_email','p1_email_name_veto'))::int,
       'rows resolved by exact normalised email (automatic)'
union all select 3, 'Pass 2 · no email, same phone',
       (select count(*) from contact_source_link where match_method in ('p2_phone','p2_phone_name_veto'))::int,
       'rows resolved by exact normalised phone (automatic)'
union all select 4, 'Pass 3 · same phone, different email → merged & flagged',
       (select count(*) from merge_log where pass = 3 and undone_at is null)::int,
       'contacts merged into an older contact; rows moved: '
       || (select count(*) from contact_source_link where match_method = 'p3_phone_merge')
union all select 5, 'Name veto · email/phone matched but names contradict',
       (select count(*) from contact_source_link where match_method like '%name_veto')::int,
       'rows kept apart and sent to review (shared family phone or email)'
union all select 6, 'Pass 4 · same name + town → review queue',
       (select count(*) from review_queue where reason = 'same_name_and_city' and status = 'pending')::int,
       'pairs suggested, NOT merged'
union all select 7, 'Pass 5 · no usable email or phone',
       (select count(*) from contact_source_link where match_method = 'p5_no_identifier')::int,
       'rows that became their own contact; reachable on no channel'
union all select 8, 'Exact duplicate rows',
       (select count(*) from contact_source_link where match_method = 'exact_duplicate')::int,
       'same id and content twice; linked, nothing created'
union all select 9, 'Live contacts (people)',
       (select count(*) from contact where merged_into is null)::int,
       'one contact_id each, minted by the CRM'
union all select 10, 'Contacts backed by a single source row',
       (select count(*) from contact_profile where n_source_rows = 1)::int,
       'matched nothing else: the size of the identity problem';

-- ---------------------------------------------------------------------
-- The six data-quality numbers, each with its denominator.
-- ---------------------------------------------------------------------
create or replace view data_quality as
with base as (select * from contact_profile),
     t as (select count(*)::numeric as n from base),
     rows_all as (select count(*)::numeric as n from source_row_norm),
     -- for each pending review pair, the "fragment" is the side with fewer source rows
     fragments as (
       select case when ra.n < rb.n or (ra.n = rb.n and q.contact_a > q.contact_b) then q.contact_a
                   else q.contact_b end as contact_id
         from review_queue q
         join lateral (select count(*) as n from contact_source_link
                        where contact_id = q.contact_a and match_method <> 'exact_duplicate') ra on true
         join lateral (select count(*) as n from contact_source_link
                        where contact_id = q.contact_b and match_method <> 'exact_duplicate') rb on true
        where q.status = 'pending'
     ),
     unresolved as (
       select distinct l.source_name, l.source_row_id
         from contact_source_link l
        where l.match_method = 'p5_no_identifier'
           or l.match_method like '%name_veto'
           or (l.contact_id in (select contact_id from fragments) and l.match_method <> 'exact_duplicate')
     )
select 1 as ord, 'usable_email' as key, 'Contacts with a usable email' as label,
       (select count(*) from base where email_norm is not null) as value, (select n from t) as denominator,
       'Caps every email audience we will ever build' as why
union all
select 2, 'email_consent', 'Contacts with email consent',
       (select count(*) from base where consent_email), (select n from t),
       'Caps it again — legally this is the real ceiling'
union all
select 3, 'duplicates_merged', 'Source records recognised as someone we already had',
       (select n from rows_all)::bigint - (select count(*) from base), (select n from rows_all),
       'What the CRM bought us on day one: records → people'
union all
select 4, 'unresolved_rows', 'Source rows not resolved with certainty',
       (select count(*) from unresolved), (select n from rows_all),
       'No usable identifier, kept apart by the name veto, or the smaller side of a pair waiting for review'
union all
select 5, 'stale_24m', 'Contacts with no interaction in 24 months',
       (select count(*) from base where last_interaction is null or days_since_last > 730), (select n from t),
       'Our stale base'
union all
select 6, 'unreachable', 'Contacts reachable on no channel',
       (select count(*) from base where not reachable_email and not reachable_whatsapp), (select n from t),
       'Stored, but we cannot legally contact them';

-- What normalisation refused to read, per source and field (findings, not errors).
create or replace view normalisation_findings as
select source_name,
       count(*)                                                                    as rows,
       count(*) filter (where nullif(btrim(raw_email), '') is null and source_name <> 'eventos') as email_empty,
       count(*) filter (where nullif(btrim(raw_email), '') is not null and email_norm is null)    as email_rejected,
       count(*) filter (where nullif(btrim(raw_phone), '') is null and source_name <> 'tienda')  as phone_empty,
       count(*) filter (where nullif(btrim(raw_phone), '') is not null and phone_norm is null)    as phone_rejected,
       count(*) filter (where name_norm is null)                                   as name_unusable,
       count(*) filter (where occurred_on is null)                                 as date_unparsed,
       count(*) filter (where dup_of is not null)                                  as exact_duplicates
  from source_row_norm group by source_name;

-- The pending review queue, readable.
create or replace view review_queue_readable as
select q.review_id, q.reason, q.evidence, q.status,
       q.contact_a, a.display_name as name_a, a.email_norm as email_a, a.city as city_a,
       q.contact_b, b.display_name as name_b, b.email_norm as email_b, b.city as city_b
  from review_queue q
  join contact a on a.contact_id = q.contact_a
  join contact b on b.contact_id = q.contact_b;

-- Every source row behind a contact, raw values next to normalised ones (contact detail screen).
create or replace view contact_source_detail as
select l.contact_id, l.resolved_contact_id, l.source_name, l.source_row_id, l.source_record_id,
       l.match_method, l.match_score,
       s.raw_name, s.raw_email, s.raw_phone, s.raw_city, s.raw_date,
       s.email_norm, s.phone_norm, s.name_norm, s.occurred_on
  from contact_source_link l
  join source_row_norm s using (source_name, source_row_id);
