-- =====================================================================
-- Dojo Kaizen CRM · 01 · Schema
-- Run in the Supabase SQL Editor, in order: 01 → 02 → 03 → 04 → 05 → seed → 07
-- Safe to re-run: it drops and recreates everything (synthetic data only).
-- =====================================================================

drop table if exists segment, review_queue, merge_log, consent_event, interaction,
  contact_source_link, contact_identifier, contact, resolution_run,
  source_cuotas, source_tienda, source_eventos, crm_settings cascade;

-- Fixed cut-off date of the synthetic data. Recency is measured against this
-- date, not against today, so every number on screen is reproducible.
create table crm_settings (
  key   text primary key,
  value text not null
);
insert into crm_settings values ('as_of_date', '2026-12-14');

-- ---------------------------------------------------------------------
-- 1 · RAW SOURCES — exactly as they arrived. Every column is text.
--     Nothing is ever cleaned in place. _row is the line number in the CSV.
-- ---------------------------------------------------------------------

-- Membership software: one row per quarterly fee. Carries email AND phone.
create table source_cuotas (
  _row                  bigint primary key,
  cuota_id              text,
  nombre                text,
  email                 text,
  telefono              text,
  municipio             text,
  plan                  text,
  periodo_inicio        text,   -- yyyy-mm-dd
  importe_eur           text,   -- '135,00'
  acepta_comunicaciones text,   -- S / N, asked on every renewal form
  fecha_consentimiento  text,
  _loaded_at            timestamptz default now()
);

-- Online shop: one row per order. Email only, NO phone.
create table source_tienda (
  _row          bigint primary key,
  pedido_id     text,
  email_cliente text,
  nombre_envio  text,
  ciudad_envio  text,
  fecha         text,           -- dd/mm/yyyy
  producto      text,
  categoria     text,
  importe_eur   text,           -- '69.90'
  newsletter    text,           -- true / false (box ticked at checkout)
  _loaded_at    timestamptz default now()
);

-- Sign-up sheets (paper / WhatsApp): trial classes, seminars, championships.
-- Phone only, NO email.
create table source_eventos (
  _row            bigint primary key,
  inscripcion_id  text,
  nombre_completo text,
  movil           text,
  localidad       text,
  evento          text,
  tipo            text,         -- clase_prueba / seminario / campeonato
  cinturon        text,         -- belt at the time of the event
  fecha           text,         -- dd/mm/yyyy
  precio          text,
  acepta_whatsapp text,         -- S / N
  _loaded_at      timestamptz default now()
);

-- ---------------------------------------------------------------------
-- 2 · THE PERSON — one row per human. contact_id is minted here and
--     belongs to no source. Email and phone are attributes, not keys.
-- ---------------------------------------------------------------------
create table contact (
  contact_id        bigserial primary key,
  display_name      text,
  name_norm         text,
  email_norm        text,          -- preferred email (most recent); all emails live in contact_identifier
  phone_norm        text,          -- preferred phone (most recent)
  city              text,
  city_norm         text,
  lifecycle_stage   text not null default 'lead'
                    check (lifecycle_stage in ('lead','customer','member','veteran','former_member')),
  consent_email          boolean not null default false,
  consent_email_date     date,
  consent_whatsapp       boolean not null default false,
  consent_whatsapp_date  date,
  -- business layer (judo club), derived from the sources, never typed in
  current_belt      text,
  current_plan      text,
  member_since      date,
  -- merge trail: a contact that lost a merge stays here, pointing at the survivor
  merged_into       bigint references contact(contact_id),
  created_by_pass   int,
  created_at        timestamptz default now(),
  updated_at        timestamptz default now()
);
create index on contact (merged_into);
create index on contact (name_norm, city_norm);

-- Every email and phone ever seen for a contact. A value may belong to more
-- than one contact (a family phone), which is exactly why it cannot be a key.
create table contact_identifier (
  kind        text not null check (kind in ('email','phone')),
  value       text not null,
  contact_id  bigint not null references contact(contact_id),
  first_seen  date,
  primary key (kind, value, contact_id)
);
create index on contact_identifier (contact_id);

-- ---------------------------------------------------------------------
-- 3 · THE LINK — which source row became which person, and by which rule.
--     The sources never point at a contact directly.
-- ---------------------------------------------------------------------
create table contact_source_link (
  link_id             bigserial primary key,
  contact_id          bigint not null references contact(contact_id),   -- current owner (after merges)
  resolved_contact_id bigint not null references contact(contact_id),   -- owner when first resolved (lets a merge be undone)
  source_name         text not null check (source_name in ('cuotas','tienda','eventos')),
  source_row_id       bigint not null,         -- _row in the source table
  source_record_id    text,                    -- the source's own id (C-5001, WEB-10200, EV-0001)
  match_method        text not null,
  match_score         numeric not null,
  resolved_at         timestamptz default now(),
  unique (source_name, source_row_id)          -- a source row resolves to at most one contact
);
create index on contact_source_link (contact_id);

-- Merges are logged, never silent.
create table merge_log (
  merge_id     bigserial primary key,
  survivor_id  bigint not null references contact(contact_id),
  merged_id    bigint not null unique references contact(contact_id),
  pass         int not null,
  reason       text not null,
  flagged      boolean not null default true,
  merged_at    timestamptz default now()
);

-- Pairs the rules refuse to merge on their own. A human decides.
create table review_queue (
  review_id   bigserial primary key,
  contact_a   bigint not null references contact(contact_id),
  contact_b   bigint not null references contact(contact_id),
  reason      text not null,
  evidence    text,
  status      text not null default 'pending' check (status in ('pending','merged','rejected')),
  created_at  timestamptz default now(),
  check (contact_a < contact_b),
  unique (contact_a, contact_b)
);

-- ---------------------------------------------------------------------
-- 4 · THE THINGS THAT HAPPEN — many rows per person, each with a date.
-- ---------------------------------------------------------------------
create table interaction (
  interaction_id  bigserial primary key,
  contact_id      bigint not null references contact(contact_id),
  occurred_at     timestamptz not null,
  type            text not null check (type in ('fee','shop_order','trial_class','seminar','championship')),
  amount_eur      numeric,
  channel         text,           -- club / online / event
  detail          text,           -- plan, product or event name
  category        text,           -- product category (shop only)
  source_name     text not null,
  source_row_id   bigint not null,
  unique (source_name, source_row_id)
);
create index on interaction (contact_id, occurred_at desc);

-- Consent is a history of statements; the current state is the latest one.
create table consent_event (
  consent_event_id bigserial primary key,
  contact_id       bigint not null references contact(contact_id),
  channel          text not null check (channel in ('email','whatsapp')),
  granted          boolean not null,
  recorded_at      date not null,
  source_name      text not null,
  source_row_id    bigint not null,
  unique (source_name, source_row_id, channel)
);
create index on consent_event (contact_id, channel, recorded_at desc);

-- ---------------------------------------------------------------------
-- 5 · SEGMENTS — a saved segment is a rule (JSON), never a list of rows.
-- ---------------------------------------------------------------------
create table segment (
  segment_id   bigserial primary key,
  name         text not null check (char_length(name) between 1 and 80),
  description  text check (char_length(description) <= 500),
  criteria     jsonb not null,
  is_journey   boolean not null default false,
  created_at   timestamptz default now()
);

-- One row per execution of run_resolution(), with the counts it produced.
create table resolution_run (
  run_id   bigserial primary key,
  ran_at   timestamptz default now(),
  counts   jsonb not null
);
