-- =====================================================================
-- Dojo Kaizen CRM · 05 · Access from the website
--
-- The website uses the public "anon" key. All data is synthetic, and the brief
-- asks for a CRM anybody can open, so:
--   · Row Level Security is ON for every table, with a READ policy for anon.
--   · The only thing the website may WRITE is a saved segment definition.
--   · Resolution, merges, undo and review approval cannot be called from the
--     website; they run from the Supabase SQL Editor only.
-- =====================================================================

do $$
declare t text;
begin
  foreach t in array array['crm_settings','source_cuotas','source_tienda','source_eventos','contact',
                           'contact_identifier','contact_source_link','merge_log','review_queue',
                           'interaction','consent_event','segment','resolution_run'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists read_all on %I', t);
    execute format('create policy read_all on %I for select to anon, authenticated using (true)', t);
  end loop;
end $$;

drop policy if exists insert_segment on segment;
create policy insert_segment on segment for insert to anon, authenticated
  with check (char_length(name) between 1 and 80 and jsonb_typeof(criteria) = 'object');

-- Supabase grants ALL on every table AND view to anon by default. A simple view
-- (segment_live) is auto-updatable and runs as its owner, which would let anyone
-- edit segments through it, bypassing RLS. So: take everything away, then give
-- back read access and the one insert.
revoke all on all tables in schema public from anon, authenticated;
grant select on all tables in schema public to anon, authenticated;
grant insert on segment to anon, authenticated;
grant usage on sequence segment_segment_id_seq to anon, authenticated;

-- Functions that change data, or that skip the consent rule, are not public.
revoke execute on function run_resolution()                               from public, anon, authenticated;
revoke execute on function refresh_contacts()                             from public, anon, authenticated;
revoke execute on function merge_contacts(bigint, bigint, int, text, boolean) from public, anon, authenticated;
revoke execute on function undo_merge(bigint)                             from public, anon, authenticated;
revoke execute on function approve_review(bigint)                         from public, anon, authenticated;
revoke execute on function reject_review(bigint)                          from public, anon, authenticated;
revoke execute on function _segment_rule(jsonb)                           from public, anon, authenticated;

-- What the website may call
grant execute on function segment_members(jsonb) to anon, authenticated;
grant execute on function segment_funnel(jsonb)  to anon, authenticated;
