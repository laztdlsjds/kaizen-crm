-- =====================================================================
-- Dojo Kaizen CRM · 02 · Normalisation
-- Pure functions. Each one returns NULL when the input is unusable.
-- None of them guesses or repairs: a value that cannot be read is a finding.
-- Tests: tests/normalisation_test.sql
-- =====================================================================

-- Email: trim, lowercase, must look like local@domain.tld.
-- Decision: Gmail-style dots and +tags are NOT stripped. Stripping them is only
-- correct for some providers, and a wrong strip merges two different people.
create or replace function norm_email(raw text) returns text
language sql immutable as $$
  select case
    when v ~ '^[a-z0-9._%+-]+@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}$' then v
    else null end
  from (select lower(btrim(raw, E' \t\r\n')) as v) s
$$;

-- Phone (Spain): strip spaces, dashes, dots and brackets; accept +34 / 0034 prefix;
-- must then be 9 digits starting 6, 7, 8 or 9. Stored as +34XXXXXXXXX.
-- An 8-digit or 10-digit number is NOT padded or trimmed: it returns NULL.
create or replace function norm_phone(raw text) returns text
language sql immutable as $$
  select case when d ~ '^[6789][0-9]{8}$' then '+34' || d else null end
  from (
    select case
      when x like '+34%'  then substr(x, 4)
      when x like '0034%' then substr(x, 5)
      else x end as d
    from (select regexp_replace(coalesce(raw, ''), '[\s\-\.\(\)]', '', 'g') as x) a
  ) b
$$;

-- Name, for COMPARISON only (the original is kept for display):
-- lowercase, accents removed, spaces collapsed. A "name" containing digits or
-- an @ is not a name (someone typed a phone or email in the box): NULL.
create or replace function norm_name(raw text) returns text
language sql immutable as $$
  select case
    when raw is null or raw ~ '[0-9@]' then null
    else nullif(regexp_replace(btrim(lower(translate(raw,
      'ÁÉÍÓÚÀÈÌÒÙÄËÏÖÜÂÊÎÔÛÑÇáéíóúàèìòùäëïöüâêîôûñç',
      'AEIOUAEIOUAEIOUAEIOUNCaeiouaeiouaeiouaeiounc'))), '\s+', ' ', 'g'), '')
  end
$$;

-- Date: accepts yyyy-mm-dd or dd/mm/yyyy. Anything else, or an impossible
-- date (31/02/2026), returns NULL.
create or replace function parse_date_es(raw text) returns date
language plpgsql immutable as $$
declare v text := btrim(coalesce(raw, ''));
begin
  if v ~ '^\d{4}-\d{2}-\d{2}$' then
    return make_date(substr(v,1,4)::int, substr(v,6,2)::int, substr(v,9,2)::int);
  elsif v ~ '^\d{2}/\d{2}/\d{4}$' then
    return make_date(substr(v,7,4)::int, substr(v,4,2)::int, substr(v,1,2)::int);
  end if;
  return null;
exception when others then
  return null;
end $$;

-- Amount: '135,00' or '69.90' → numeric. Anything else → NULL.
create or replace function parse_amount(raw text) returns numeric
language sql immutable as $$
  select case when v ~ '^[0-9]+(\.[0-9]{1,2})?$' then v::numeric else null end
  from (select replace(btrim(coalesce(raw, '')), ',', '.') as v) s
$$;

-- Yes/no answers from forms. Blank or unknown → NULL (and NULL never means yes).
create or replace function parse_yes_no(raw text) returns boolean
language sql immutable as $$
  select case lower(btrim(coalesce(raw, '')))
    when 's' then true when 'si' then true when 'sí' then true when 'true' then true
    when 'yes' then true when '1' then true
    when 'n' then false when 'no' then false when 'false' then false when '0' then false
    else null end
$$;

-- The name veto used by identity resolution. Two normalised names CONTRADICT
-- each other when both are present and their first word differs, or when both
-- have a surname and the first surname differs. Missing names never contradict.
create or replace function names_compatible(a text, b text) returns boolean
language sql immutable as $$
  select case
    when a is null or b is null then true
    when split_part(a, ' ', 1) <> split_part(b, ' ', 1) then false
    when split_part(a, ' ', 2) <> '' and split_part(b, ' ', 2) <> ''
         and split_part(a, ' ', 2) <> split_part(b, ' ', 2) then false
    else true end
$$;

-- ---------------------------------------------------------------------
-- Every source row, normalised on the way in, in one shape.
-- dup_of: if this row is an exact copy of an earlier row in the same file,
-- the _row of that earlier row (the copy is linked, but creates nothing).
-- ---------------------------------------------------------------------
create or replace view source_row_norm as
with u as (
  select 'cuotas'::text as source_name, 1 as source_priority, _row as source_row_id, cuota_id as source_record_id,
         nombre as raw_name, email as raw_email, telefono as raw_phone, municipio as raw_city,
         periodo_inicio as raw_date, md5(row(cuota_id, nombre, email, telefono, municipio, plan, periodo_inicio,
         importe_eur, acepta_comunicaciones, fecha_consentimiento)::text) as content_hash
  from source_cuotas
  union all
  select 'tienda', 2, _row, pedido_id, nombre_envio, email_cliente, null, ciudad_envio, fecha,
         md5(row(pedido_id, email_cliente, nombre_envio, ciudad_envio, fecha, producto, categoria, importe_eur,
         newsletter)::text)
  from source_tienda
  union all
  select 'eventos', 3, _row, inscripcion_id, nombre_completo, null, movil, localidad, fecha,
         md5(row(inscripcion_id, nombre_completo, movil, localidad, evento, tipo, cinturon, fecha, precio,
         acepta_whatsapp)::text)
  from source_eventos
)
select u.source_name, u.source_priority, u.source_row_id, u.source_record_id,
       u.raw_name, u.raw_email, u.raw_phone, u.raw_city, u.raw_date,
       norm_email(u.raw_email)  as email_norm,
       norm_phone(u.raw_phone)  as phone_norm,
       norm_name(u.raw_name)    as name_norm,
       norm_name(u.raw_city)    as city_norm,
       parse_date_es(u.raw_date) as occurred_on,
       nullif(min(u.source_row_id) over (partition by u.source_name, u.content_hash), u.source_row_id) as dup_of
from u;
