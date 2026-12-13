-- Unit tests for the normalisation functions (including the ugly cases).
-- Run after 02_normalisation.sql:   psql -f tests/normalisation_test.sql
-- Every line must say PASS; any FAIL stops the script with an error.
do $$
declare
  t record; failures int := 0;
begin
  for t in
    select * from (values
      -- email
      ('email: mixed case + trailing spaces', norm_email('  Elena.Santos17@CORREO.example  '), 'elena.santos17@correo.example'),
      ('email: missing tld is rejected',      norm_email('ana.gil@correo'),                  null),
      ('email: empty is null',                norm_email(''),                                 null),
      ('email: +tag is kept, not stripped',   norm_email('ana+dojo@mail.example'),           'ana+dojo@mail.example'),
      ('email: space inside is rejected',     norm_email('ana gil@mail.example'),            null),
      -- phone
      ('phone: plain 9 digits',               norm_phone('612345678'),                       '+34612345678'),
      ('phone: spaces',                       norm_phone('612 34 56 78'),                    '+34612345678'),
      ('phone: +34 and brackets',             norm_phone('(+34) 612 345678'),                '+34612345678'),
      ('phone: 0034 prefix',                  norm_phone('0034612345678'),                   '+34612345678'),
      ('phone: dashes',                       norm_phone('612-345-678'),                     '+34612345678'),
      ('phone: 8 digits is not padded',       norm_phone('61234567'),                        null),
      ('phone: letters rejected',             norm_phone('6123A5678'),                       null),
      ('phone: empty is null',                norm_phone(''),                                null),
      -- name
      ('name: accents + upper',               norm_name('MARÍA LÓPEZ'),                      'maria lopez'),
      ('name: extra spaces',                  norm_name('  María   López  García '),         'maria lopez garcia'),
      ('name: ñ',                             norm_name('Ana Muñoz'),                        'ana munoz'),
      ('name: phone typed in name → null',    norm_name('612 34 56 78'),                     null),
      ('name: email typed in name → null',    norm_name('ana@mail.example'),                 null)
    ) v(label, got, expected)
  loop
    if t.got is not distinct from t.expected then
      raise notice 'PASS  %', t.label;
    else
      raise notice 'FAIL  %  (got %, expected %)', t.label, t.got, t.expected;
      failures := failures + 1;
    end if;
  end loop;

  -- dates and amounts (different return types, checked separately)
  if parse_date_es('2026-03-07') <> date '2026-03-07' then failures := failures + 1; raise notice 'FAIL date iso'; else raise notice 'PASS  date: yyyy-mm-dd'; end if;
  if parse_date_es('07/03/2026') <> date '2026-03-07' then failures := failures + 1; raise notice 'FAIL date es'; else raise notice 'PASS  date: dd/mm/yyyy'; end if;
  if parse_date_es('31/02/2026') is not null then failures := failures + 1; raise notice 'FAIL impossible date'; else raise notice 'PASS  date: 31/02 is null, not 03/03'; end if;
  if parse_date_es('03-07-2026') is not null then failures := failures + 1; raise notice 'FAIL unknown format'; else raise notice 'PASS  date: unknown format is null'; end if;
  if parse_amount('135,00') <> 135.00 then failures := failures + 1; raise notice 'FAIL amount comma'; else raise notice 'PASS  amount: 135,00'; end if;
  if parse_amount('69.90') <> 69.90 then failures := failures + 1; raise notice 'FAIL amount dot'; else raise notice 'PASS  amount: 69.90'; end if;
  if parse_amount('12 €') is not null then failures := failures + 1; raise notice 'FAIL amount junk'; else raise notice 'PASS  amount: "12 €" is null'; end if;
  if parse_yes_no('') is not null then failures := failures + 1; raise notice 'FAIL yes/no blank'; else raise notice 'PASS  yes/no: blank is null, not no'; end if;
  -- the name veto
  if not names_compatible('maria lopez garcia', 'maria lopez') then failures := failures + 1; raise notice 'FAIL veto 1'; else raise notice 'PASS  veto: missing 2nd surname is compatible'; end if;
  if names_compatible('maria lopez', 'javier lopez') then failures := failures + 1; raise notice 'FAIL veto 2'; else raise notice 'PASS  veto: different first name contradicts'; end if;
  if names_compatible('maria lopez', 'maria ruiz') then failures := failures + 1; raise notice 'FAIL veto 3'; else raise notice 'PASS  veto: different surname contradicts'; end if;
  if not names_compatible(null, 'maria ruiz') then failures := failures + 1; raise notice 'FAIL veto 4'; else raise notice 'PASS  veto: missing name never contradicts'; end if;

  if failures > 0 then
    raise exception '% normalisation test(s) failed', failures;
  end if;
  raise notice 'All normalisation tests passed';
end $$;
