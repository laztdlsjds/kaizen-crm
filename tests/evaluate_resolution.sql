-- Grades the identity resolution against the ground truth written by the
-- data generator (data/truth_rows.csv). The app never reads this file.
-- Run from the repository root with psql:
--   psql "$DATABASE_URL" -f tests/evaluate_resolution.sql
create temp table truth (source_name text, file_row bigint, source_id text, true_person int);
\copy truth from 'data/truth_rows.csv' with (format csv, header true)

create temp view graded as
select l.contact_id, t.true_person, l.match_method
  from contact_source_link l
  join truth t on t.source_name = l.source_name and t.file_row = l.source_row_id;

\echo '--- 1. Real people vs contacts'
select (select count(distinct true_person) from truth)                    as real_people,
       (select count(*) from contact where merged_into is null)           as live_contacts,
       (select count(*) from contact where merged_into is not null)       as merged_away;

\echo '--- 2. False merges (a contact that holds rows of 2+ different real people). Must be 0.'
select count(*) as contacts_mixing_people
  from (select contact_id from graded group by contact_id having count(distinct true_person) > 1) x;

\echo '--- 3. Split people (one real person spread over 2+ contacts) and why'
select count(*) as people_split, sum(n_contacts - 1) as extra_contacts
  from (select true_person, count(distinct contact_id) as n_contacts from graded group by true_person
        having count(distinct contact_id) > 1) x;

\echo '--- 4. Of the split people, how many the review queue already proposes'
with split_pairs as (
  select distinct least(a.contact_id, b.contact_id) as ca, greatest(a.contact_id, b.contact_id) as cb
    from graded a join graded b on a.true_person = b.true_person and a.contact_id < b.contact_id
)
select count(*) as true_pairs_missing,
       count(*) filter (where exists (select 1 from review_queue q where q.contact_a = ca and q.contact_b = cb)) as of_which_in_review
  from split_pairs;

\echo '--- 5. Review queue precision: pending pairs that really are the same person'
select q.reason, count(*) as pending,
       count(*) filter (where exists (select 1 from graded a join graded b on a.true_person = b.true_person
                                        where a.contact_id = q.contact_a and b.contact_id = q.contact_b)) as really_same_person
  from review_queue q where q.status = 'pending' group by q.reason order by 1;

\echo '--- 6. Rows by match method'
select match_method, count(*) from contact_source_link group by 1 order by 2 desc;
