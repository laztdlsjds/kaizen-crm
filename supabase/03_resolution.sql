-- =====================================================================
-- Dojo Kaizen CRM · 03 · Identity resolution
--
-- THE RULE, in five passes, strongest signal first. A source row resolved in
-- an earlier pass is never reconsidered.
--
--   1  Same normalised email                       → same person (automatic)
--   2  No email, same normalised phone             → same person (automatic)
--   3  Two contacts share a phone, different email → merge, and FLAG it
--   4  Same full name + same town, nothing shared  → do NOT merge: review queue
--   5  No usable email or phone                    → own contact, counted
--
-- The name veto (applies to 1, 2 and 3): an email or phone PROPOSES a match,
-- the name can VETO it. If both rows carry a name and the first name or first
-- surname differ, the rows are not merged; the pair goes to the review queue.
-- That is what protects the family phone and the shared family email.
--
-- run_resolution() is idempotent: it only processes source rows that have no
-- link yet, so running it twice creates nothing the second time.
-- =====================================================================

alter table merge_log drop constraint if exists merge_log_merged_id_key;
alter table merge_log add column if not exists undone_at timestamptz;

-- Moves everything a contact owns to another contact. The loser is NOT
-- deleted: it stays in the table with merged_into pointing at the survivor,
-- so any old reference to its contact_id still resolves.
create or replace function merge_contacts(p_survivor bigint, p_loser bigint, p_pass int, p_reason text, p_flagged boolean)
returns void language plpgsql as $$
begin
  if p_survivor = p_loser then return; end if;

  insert into contact_identifier (kind, value, contact_id, first_seen)
    select kind, value, p_survivor, first_seen from contact_identifier where contact_id = p_loser
    on conflict do nothing;
  delete from contact_identifier where contact_id = p_loser;

  update contact_source_link set contact_id = p_survivor where contact_id = p_loser;
  update interaction         set contact_id = p_survivor where contact_id = p_loser;
  update consent_event       set contact_id = p_survivor where contact_id = p_loser;

  -- the pair itself, if it was waiting for review, is now settled
  update review_queue set status = 'merged'
   where contact_a = least(p_survivor, p_loser) and contact_b = greatest(p_survivor, p_loser) and status = 'pending';
  -- other pending review items that mentioned the loser now mention the survivor
  insert into review_queue (contact_a, contact_b, reason, evidence, status, created_at)
    select least(x, y), greatest(x, y), reason, evidence, status, created_at
    from (select case when contact_a = p_loser then p_survivor else contact_a end as x,
                 case when contact_b = p_loser then p_survivor else contact_b end as y,
                 reason, evidence, status, created_at
          from review_queue where (contact_a = p_loser or contact_b = p_loser) and status = 'pending') r
    where x <> y
    on conflict do nothing;
  delete from review_queue where (contact_a = p_loser or contact_b = p_loser) and status = 'pending';

  update contact set merged_into = p_survivor, updated_at = now() where contact_id = p_loser;
  update contact set merged_into = p_survivor where merged_into = p_loser;   -- no chains of dead ids

  insert into merge_log (survivor_id, merged_id, pass, reason, flagged)
  values (p_survivor, p_loser, p_pass, p_reason, p_flagged);
end $$;

-- Undo a merge: everything that was first resolved into the loser goes back to
-- it, and the pair is marked 'rejected' so later runs never merge it again.
create or replace function undo_merge(p_loser bigint) returns void language plpgsql as $$
declare v_survivor bigint;
begin
  select merged_into into v_survivor from contact where contact_id = p_loser;
  if v_survivor is null then raise exception 'contact % is not merged', p_loser; end if;

  update contact set merged_into = null, updated_at = now() where contact_id = p_loser;
  update contact_source_link set contact_id = p_loser where resolved_contact_id = p_loser;
  update interaction i set contact_id = p_loser
    from contact_source_link l
   where l.resolved_contact_id = p_loser and i.source_name = l.source_name and i.source_row_id = l.source_row_id;
  update consent_event e set contact_id = p_loser
    from contact_source_link l
   where l.resolved_contact_id = p_loser and e.source_name = l.source_name and e.source_row_id = l.source_row_id;

  -- rebuild the identifiers of both from the rows they now own
  delete from contact_identifier where contact_id in (p_loser, v_survivor);
  insert into contact_identifier (kind, value, contact_id, first_seen)
    select 'email', s.email_norm, l.contact_id, min(s.occurred_on)
      from contact_source_link l join source_row_norm s using (source_name, source_row_id)
     where l.contact_id in (p_loser, v_survivor) and s.email_norm is not null group by 2, 3
    union all
    select 'phone', s.phone_norm, l.contact_id, min(s.occurred_on)
      from contact_source_link l join source_row_norm s using (source_name, source_row_id)
     where l.contact_id in (p_loser, v_survivor) and s.phone_norm is not null group by 2, 3
    on conflict do nothing;

  update merge_log set undone_at = now() where merged_id = p_loser and undone_at is null;
  insert into review_queue (contact_a, contact_b, reason, evidence, status)
  values (least(p_loser, v_survivor), greatest(p_loser, v_survivor), 'merge_undone', 'merge reversed by a person', 'rejected')
  on conflict (contact_a, contact_b) do update set status = 'rejected';

  perform refresh_contacts();
end $$;

-- A human approves or rejects a review item (run from the SQL Editor).
create or replace function approve_review(p_review_id bigint) returns void language plpgsql as $$
declare q record;
begin
  select * into q from review_queue where review_id = p_review_id and status = 'pending';
  if not found then raise exception 'review % is not pending', p_review_id; end if;
  perform merge_contacts(q.contact_a, q.contact_b, 4, 'approved in review: ' || q.reason, false);
  perform refresh_contacts();
end $$;

create or replace function reject_review(p_review_id bigint) returns void language sql as $$
  update review_queue set status = 'rejected' where review_id = p_review_id and status = 'pending';
$$;

-- ---------------------------------------------------------------------
-- Golden record: recompute every derived field of every live contact
-- from the rows linked to it. Survivorship rule for display fields:
-- fee file > shop > sign-up sheets, properly-cased value first, then most recent.
-- ---------------------------------------------------------------------
create or replace function refresh_contacts() returns void language plpgsql as $$
declare v_asof date := (select value::date from crm_settings where key = 'as_of_date');
begin
  create temp table _rows on commit drop as
    select l.contact_id, s.*
      from contact_source_link l
      join source_row_norm s using (source_name, source_row_id)
      join contact c on c.contact_id = l.contact_id and c.merged_into is null
     where l.match_method <> 'exact_duplicate';

  update contact c set display_name = b.display, name_norm = b.name_norm
    from (select distinct on (contact_id) contact_id, name_norm,
                 initcap(regexp_replace(btrim(raw_name), '\s+', ' ', 'g')) as display
            from _rows where name_norm is not null
           order by contact_id, source_priority,
                    (raw_name ~ '[a-zñáéíóú]' and raw_name ~ '[A-ZÁÉÍÓÚÑ]') desc,
                    occurred_on desc nulls last) b
   where b.contact_id = c.contact_id;

  update contact c set email_norm = b.email_norm
    from (select distinct on (contact_id) contact_id, email_norm from _rows where email_norm is not null
           order by contact_id, occurred_on desc nulls last, source_priority) b
   where b.contact_id = c.contact_id;

  update contact c set phone_norm = b.phone_norm
    from (select distinct on (contact_id) contact_id, phone_norm from _rows where phone_norm is not null
           order by contact_id, occurred_on desc nulls last, source_priority) b
   where b.contact_id = c.contact_id;

  update contact c set city = b.city, city_norm = b.city_norm
    from (select distinct on (contact_id) contact_id, city_norm,
                 initcap(regexp_replace(btrim(raw_city), '\s+', ' ', 'g')) as city
            from _rows where city_norm is not null
           order by contact_id, source_priority, occurred_on desc nulls last) b
   where b.contact_id = c.contact_id;

  -- business layer: belt (from sign-up sheets), plan and first fee (from the fee file)
  update contact c set current_belt = b.cinturon
    from (select distinct on (r.contact_id) r.contact_id, lower(btrim(e.cinturon)) as cinturon
            from _rows r join source_eventos e on r.source_name = 'eventos' and e._row = r.source_row_id
           where nullif(btrim(e.cinturon), '') is not null
           order by r.contact_id, r.occurred_on desc nulls last) b
   where b.contact_id = c.contact_id;

  update contact c set current_plan = b.plan, member_since = b.first_fee
    from (select r.contact_id,
                 (array_agg(q.plan order by r.occurred_on desc))[1] as plan,
                 min(r.occurred_on) as first_fee
            from _rows r join source_cuotas q on r.source_name = 'cuotas' and q._row = r.source_row_id
           group by r.contact_id) b
   where b.contact_id = c.contact_id;

  -- lifecycle, derived from interactions (never typed in)
  update contact c set lifecycle_stage = case
      when f.n_fees > 0 and f.last_fee >= v_asof - 92 then case when f.n_fees >= 4 then 'veteran' else 'member' end
      when f.n_fees > 0 then 'former_member'
      when f.n_paid > 0 then 'customer'
      else 'lead' end,
      updated_at = now()
    from (select c2.contact_id,
                 count(i.*) filter (where i.type = 'fee') as n_fees,
                 (max(i.occurred_at) filter (where i.type = 'fee'))::date as last_fee,
                 count(i.*) filter (where i.type <> 'fee' and i.amount_eur > 0) as n_paid
            from contact c2 left join interaction i on i.contact_id = c2.contact_id
           where c2.merged_into is null group by c2.contact_id) f
   where f.contact_id = c.contact_id;

  -- consent: the latest statement per channel wins (a later "no" beats an older "yes")
  update contact c set
      consent_email         = coalesce(e.granted, false),
      consent_email_date    = e.recorded_at,
      consent_whatsapp      = coalesce(w.granted, false),
      consent_whatsapp_date = w.recorded_at
    from contact c2
    left join lateral (select granted, recorded_at from consent_event x
                        where x.contact_id = c2.contact_id and x.channel = 'email'
                        order by recorded_at desc, source_name, source_row_id desc limit 1) e on true
    left join lateral (select granted, recorded_at from consent_event x
                        where x.contact_id = c2.contact_id and x.channel = 'whatsapp'
                        order by recorded_at desc, source_name, source_row_id desc limit 1) w on true
   where c2.contact_id = c.contact_id and c2.merged_into is null;

  drop table _rows;
end $$;

-- ---------------------------------------------------------------------
-- The routine
-- ---------------------------------------------------------------------
create or replace function run_resolution()
returns table (pass text, source_rows int, contacts_created int, merges int, review_items int)
language plpgsql as $$
declare
  r record; cand record; pr record;
  v_cid bigint; v_vetoed bigint; n int;
  p1_rows int := 0; p1_new int := 0; p1_rev int := 0;
  p2_rows int := 0; p2_new int := 0; p2_rev int := 0;
  p3_merges int := 0; p3_rev int := 0; p4_rev int := 0;
  p5_rows int := 0; dup_rows int := 0;
begin
  perform pg_advisory_xact_lock(4242);   -- never two runs at once

  drop table if exists _todo;
  create temp table _todo on commit drop as
    select s.* from source_row_norm s
     where s.dup_of is null
       and not exists (select 1 from contact_source_link l
                        where l.source_name = s.source_name and l.source_row_id = s.source_row_id);

  -- PASS 1 · exact normalised email ------------------------------------
  for r in select * from _todo where email_norm is not null
           order by occurred_on nulls last, source_priority, source_row_id loop
    v_cid := null; v_vetoed := null;
    for cand in select c.contact_id, c.name_norm
                  from contact_identifier i join contact c on c.contact_id = i.contact_id
                 where i.kind = 'email' and i.value = r.email_norm and c.merged_into is null
                 order by c.contact_id loop
      if names_compatible(r.name_norm, cand.name_norm) then v_cid := cand.contact_id; exit; end if;
      v_vetoed := coalesce(v_vetoed, cand.contact_id);
    end loop;

    if v_cid is null then
      insert into contact (created_by_pass, name_norm, city_norm) values (1, r.name_norm, r.city_norm)
      returning contact_id into v_cid;
      p1_new := p1_new + 1;
    end if;
    if v_vetoed is not null and v_cid <> v_vetoed then
      insert into review_queue (contact_a, contact_b, reason, evidence)
      values (least(v_cid, v_vetoed), greatest(v_cid, v_vetoed), 'shared_email_names_differ', 'email ' || r.email_norm)
      on conflict do nothing;
      p1_rev := p1_rev + 1;
    end if;

    insert into contact_source_link (contact_id, resolved_contact_id, source_name, source_row_id, source_record_id, match_method, match_score)
    values (v_cid, v_cid, r.source_name, r.source_row_id, r.source_record_id,
            case when v_vetoed is not null and v_cid <> v_vetoed then 'p1_email_name_veto' else 'p1_email' end,
            case when v_vetoed is not null and v_cid <> v_vetoed then 0.5 else 1.0 end);
    insert into contact_identifier values ('email', r.email_norm, v_cid, r.occurred_on) on conflict do nothing;
    if r.phone_norm is not null then
      insert into contact_identifier values ('phone', r.phone_norm, v_cid, r.occurred_on) on conflict do nothing;
    end if;
    update contact set name_norm = coalesce(name_norm, r.name_norm), city_norm = coalesce(city_norm, r.city_norm)
     where contact_id = v_cid;
    p1_rows := p1_rows + 1;
  end loop;

  -- PASS 2 · no usable email, exact normalised phone -------------------
  for r in select * from _todo where email_norm is null and phone_norm is not null
           order by occurred_on nulls last, source_priority, source_row_id loop
    v_cid := null; v_vetoed := null;
    for cand in select c.contact_id, c.name_norm
                  from contact_identifier i join contact c on c.contact_id = i.contact_id
                 where i.kind = 'phone' and i.value = r.phone_norm and c.merged_into is null
                 order by c.contact_id loop
      if names_compatible(r.name_norm, cand.name_norm) then v_cid := cand.contact_id; exit; end if;
      v_vetoed := coalesce(v_vetoed, cand.contact_id);
    end loop;

    if v_cid is null then
      insert into contact (created_by_pass, name_norm, city_norm) values (2, r.name_norm, r.city_norm)
      returning contact_id into v_cid;
      p2_new := p2_new + 1;
    end if;
    if v_vetoed is not null and v_cid <> v_vetoed then
      insert into review_queue (contact_a, contact_b, reason, evidence)
      values (least(v_cid, v_vetoed), greatest(v_cid, v_vetoed), 'shared_phone_names_differ', 'phone ' || r.phone_norm)
      on conflict do nothing;
      p2_rev := p2_rev + 1;
    end if;

    insert into contact_source_link (contact_id, resolved_contact_id, source_name, source_row_id, source_record_id, match_method, match_score)
    values (v_cid, v_cid, r.source_name, r.source_row_id, r.source_record_id,
            case when v_vetoed is not null and v_cid <> v_vetoed then 'p2_phone_name_veto' else 'p2_phone' end,
            case when v_vetoed is not null and v_cid <> v_vetoed then 0.5 else 0.95 end);
    insert into contact_identifier values ('phone', r.phone_norm, v_cid, r.occurred_on) on conflict do nothing;
    update contact set name_norm = coalesce(name_norm, r.name_norm), city_norm = coalesce(city_norm, r.city_norm)
     where contact_id = v_cid;
    p2_rows := p2_rows + 1;
  end loop;

  -- PASS 3 · two live contacts share a phone (they have different emails) --
  -- compatible names → merge, flagged. Contradicting names → review queue.
  loop
    select a.contact_id as a_id, b.contact_id as b_id, a.value as phone into pr
      from contact_identifier a
      join contact_identifier b on b.kind = 'phone' and b.value = a.value and b.contact_id > a.contact_id
      join contact ca on ca.contact_id = a.contact_id and ca.merged_into is null
      join contact cb on cb.contact_id = b.contact_id and cb.merged_into is null
     where a.kind = 'phone'
       and names_compatible(ca.name_norm, cb.name_norm)
       and not exists (select 1 from review_queue q
                        where q.contact_a = a.contact_id and q.contact_b = b.contact_id and q.status = 'rejected')
     order by a.contact_id, b.contact_id
     limit 1;
    exit when not found;
    perform merge_contacts(pr.a_id, pr.b_id, 3, 'same phone ' || pr.phone || ', different email', true);
    update contact_source_link set match_method = 'p3_phone_merge', match_score = 0.8
     where resolved_contact_id = pr.b_id;
    p3_merges := p3_merges + 1;
  end loop;

  insert into review_queue (contact_a, contact_b, reason, evidence)
  select a.contact_id, b.contact_id, 'shared_phone_names_differ', 'phone ' || min(a.value)
    from contact_identifier a
    join contact_identifier b on b.kind = 'phone' and b.value = a.value and b.contact_id > a.contact_id
    join contact ca on ca.contact_id = a.contact_id and ca.merged_into is null
    join contact cb on cb.contact_id = b.contact_id and cb.merged_into is null
   where a.kind = 'phone' and not names_compatible(ca.name_norm, cb.name_norm)
   group by a.contact_id, b.contact_id
  on conflict do nothing;
  get diagnostics p3_rev = row_count;

  -- PASS 5 · rows with no usable email and no usable phone: own contact ----
  -- (run before pass 4 so that pass 4 can suggest a match for them)
  for r in select t.* from _todo t
            where t.email_norm is null and t.phone_norm is null
            order by occurred_on nulls last, source_priority, source_row_id loop
    insert into contact (created_by_pass, name_norm, city_norm) values (5, r.name_norm, r.city_norm)
    returning contact_id into v_cid;
    insert into contact_source_link (contact_id, resolved_contact_id, source_name, source_row_id, source_record_id, match_method, match_score)
    values (v_cid, v_cid, r.source_name, r.source_row_id, r.source_record_id, 'p5_no_identifier', 0);
    p5_rows := p5_rows + 1;
  end loop;

  -- PASS 4 · same full name + same town, no email or phone in common ------
  -- NEVER merged automatically: two María López García in Madrid are common.
  insert into review_queue (contact_a, contact_b, reason, evidence)
  with names as (
    select distinct l.contact_id, s.name_norm, s.city_norm
      from contact_source_link l
      join source_row_norm s using (source_name, source_row_id)
      join contact c on c.contact_id = l.contact_id and c.merged_into is null
     where s.name_norm like '% %' and s.city_norm is not null
  )
  select a.contact_id, b.contact_id, 'same_name_and_city', min(a.name_norm || ' · ' || a.city_norm)
    from names a
    join names b on b.name_norm = a.name_norm and b.city_norm = a.city_norm and b.contact_id > a.contact_id
   where not exists (select 1 from contact_identifier x
                       join contact_identifier y on y.kind = x.kind and y.value = x.value
                      where x.contact_id = a.contact_id and y.contact_id = b.contact_id)
   group by a.contact_id, b.contact_id
  on conflict do nothing;
  get diagnostics p4_rev = row_count;

  -- Exact duplicate rows: linked to the contact of the original, create nothing
  insert into contact_source_link (contact_id, resolved_contact_id, source_name, source_row_id, source_record_id, match_method, match_score)
  select l.contact_id, l.contact_id, s.source_name, s.source_row_id, s.source_record_id, 'exact_duplicate', 1
    from source_row_norm s
    join contact_source_link l on l.source_name = s.source_name and l.source_row_id = s.dup_of
   where s.dup_of is not null
  on conflict (source_name, source_row_id) do nothing;
  get diagnostics dup_rows = row_count;

  -- Interactions: one per resolved (non-duplicate) source row, on the contact it belongs to
  insert into interaction (contact_id, occurred_at, type, amount_eur, channel, detail, category, source_name, source_row_id)
  select l.contact_id, parse_date_es(q.periodo_inicio), 'fee', parse_amount(q.importe_eur), 'club', q.plan, null, 'cuotas', q._row
    from contact_source_link l join source_cuotas q on l.source_name = 'cuotas' and q._row = l.source_row_id
   where l.match_method <> 'exact_duplicate' and parse_date_es(q.periodo_inicio) is not null
  union all
  select l.contact_id, parse_date_es(t.fecha), 'shop_order', parse_amount(t.importe_eur), 'online', t.producto,
         lower(btrim(t.categoria)), 'tienda', t._row
    from contact_source_link l join source_tienda t on l.source_name = 'tienda' and t._row = l.source_row_id
   where l.match_method <> 'exact_duplicate' and parse_date_es(t.fecha) is not null
  union all
  select l.contact_id, parse_date_es(e.fecha),
         case lower(btrim(e.tipo)) when 'clase_prueba' then 'trial_class' when 'seminario' then 'seminar'
                                   when 'campeonato' then 'championship' end,
         parse_amount(e.precio), 'event', e.evento, null, 'eventos', e._row
    from contact_source_link l join source_eventos e on l.source_name = 'eventos' and e._row = l.source_row_id
   where l.match_method <> 'exact_duplicate' and parse_date_es(e.fecha) is not null
     and lower(btrim(e.tipo)) in ('clase_prueba', 'seminario', 'campeonato')
  on conflict (source_name, source_row_id) do nothing;

  -- Consent statements. Decision: an unticked newsletter box at checkout is NOT
  -- a withdrawal (nobody asked); only explicit S/N answers on forms count both ways.
  insert into consent_event (contact_id, channel, granted, recorded_at, source_name, source_row_id)
  select l.contact_id, 'email', parse_yes_no(q.acepta_comunicaciones),
         coalesce(parse_date_es(q.fecha_consentimiento), parse_date_es(q.periodo_inicio)), 'cuotas', q._row
    from contact_source_link l join source_cuotas q on l.source_name = 'cuotas' and q._row = l.source_row_id
   where l.match_method <> 'exact_duplicate' and parse_yes_no(q.acepta_comunicaciones) is not null
     and coalesce(parse_date_es(q.fecha_consentimiento), parse_date_es(q.periodo_inicio)) is not null
  union all
  select l.contact_id, 'email', true, parse_date_es(t.fecha), 'tienda', t._row
    from contact_source_link l join source_tienda t on l.source_name = 'tienda' and t._row = l.source_row_id
   where l.match_method <> 'exact_duplicate' and parse_yes_no(t.newsletter) is true and parse_date_es(t.fecha) is not null
  union all
  select l.contact_id, 'whatsapp', parse_yes_no(e.acepta_whatsapp), parse_date_es(e.fecha), 'eventos', e._row
    from contact_source_link l join source_eventos e on l.source_name = 'eventos' and e._row = l.source_row_id
   where l.match_method <> 'exact_duplicate' and parse_yes_no(e.acepta_whatsapp) is not null
     and parse_date_es(e.fecha) is not null
  on conflict (source_name, source_row_id, channel) do nothing;

  perform refresh_contacts();

  insert into resolution_run (counts) values (jsonb_build_object(
    'p1_rows', p1_rows, 'p1_new', p1_new, 'p1_review', p1_rev,
    'p2_rows', p2_rows, 'p2_new', p2_new, 'p2_review', p2_rev,
    'p3_merges', p3_merges, 'p3_review', p3_rev, 'p4_review', p4_rev,
    'p5_rows', p5_rows, 'exact_duplicates', dup_rows));

  return query values
    ('1 · same email',                     p1_rows, p1_new, 0,         p1_rev),
    ('2 · no email, same phone',           p2_rows, p2_new, 0,         p2_rev),
    ('3 · same phone, different email',    0,       0,      p3_merges, p3_rev),
    ('4 · same name + town (review only)', 0,       0,      0,         p4_rev),
    ('5 · no usable email or phone',       p5_rows, p5_rows, 0,        0),
    ('· exact duplicate rows',             dup_rows, 0,     0,         0);
end $$;
