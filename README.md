# Dojo Kaizen CRM

**Live:** https://kaizen-crm-ochre.vercel.app  ·  **Code:** this repository  ·  All data is invented.

## The business and the problem

Dojo Kaizen is a small judo and self-defence club in Madrid. Its customers come back again and again: they take a free trial class, join, pay a fee every quarter, buy a judogi in the online shop, sign up for a seminar or a championship. Each of those lands in a different system — the **membership software** (email + phone), the **online shop** (email, no phone) and the **paper/WhatsApp sign-up sheets** (phone, no email). No two systems share an id.

So today the club cannot answer the questions it lives on: *who took a trial class and never joined?*, *who stopped coming?*, *which of our "1,476 customers" are actually 376 people?* and *who are we legally allowed to message, on which channel?* This CRM gives every person **one id minted by the CRM**, joins the three sources to it with a rule anyone can read, and turns the result into audiences that respect consent.

## What it answers now

| Question | Answer (live in the app) |
|---|---|
| How many people do we really have? | 1,476 source records → **376 people** |
| Who took a trial class and never paid a fee — and can we reach them? | **110** did; **78** can be messaged, and only by WhatsApp: the sign-up sheet has no email field |
| Which former members can we win back? | **13** stopped 9+ months ago; **9** have email consent |
| Who is due a new judogi? | **12** active members whose last judogi is 12+ months old |
| Whose consent is too old to trust? | **48** with email consent older than 24 months |

## The model in one picture

```mermaid
erDiagram
  source_cuotas ||--o| contact_source_link : "resolved by"
  source_tienda ||--o| contact_source_link : "resolved by"
  source_eventos ||--o| contact_source_link : "resolved by"
  contact ||--o{ contact_source_link : "has"
  contact ||--o{ contact_identifier : "is found by"
  contact ||--o{ interaction : "did"
  contact ||--o{ consent_event : "said yes/no"
  contact |o--o| contact : "merged_into"
```

The person (`contact`) is at the centre. The raw sources are kept untouched and never point at a person directly: they are joined only through `contact_source_link`, which records **which rule** made each join. Full detail: [docs/data-model.md](docs/data-model.md).

## The identity rule in five lines

1. **Same email** → same person.
2. **No email, same phone** → same person.
3. **Same phone, different emails** → merge and **flag** (people change email).
4. **Same full name + same town, nothing else in common** → **never merged automatically**; a person reviews it.
5. **No usable email or phone** → its own contact, counted.

*An email or phone proposes a match; the name can veto it.* If both rows have a name and the first name or first surname differ, they stay apart. That is what stops a family's shared phone from turning a couple into one person.

| Pass | Result |
|---|---|
| 1 · same email | 1,044 rows |
| 2 · no email, same phone | 342 rows (6 of them kept apart by the name veto) |
| 3 · same phone, different email | 12 merges (54 rows moved), all flagged |
| 4 · same name + town | 42 pairs in the review queue, none merged |
| 5 · no usable email or phone | 21 rows → 21 contacts |
| exact duplicate rows | 15, linked, nothing created |

**Graded against the ground truth** (the generator knows who is behind every row): **0 wrong merges**; the 12 email changes merged; the 4 couples sharing a phone kept apart; 41 of the 42 review suggestions are right. 61 real people are still split across two contacts: 41 of them are already in the review queue, the other 22 pairs differ only in a shortened name or have no usable identifier. `tests/evaluate_resolution.sql` reproduces all of this.

## Six health numbers (live on /quality)

| Number | Value | Share |
|---|---|---|
| Contacts with a usable email | 213 / 376 | 56.6 % |
| Contacts with email consent | 152 / 376 | 40.4 % |
| Source records recognised as someone we already had | 1,100 / 1,476 | 74.5 % |
| Source rows not resolved with certainty | 86 / 1,476 | 5.8 % |
| Contacts with no interaction in 24 months | 68 / 376 | 18.1 % |
| Contacts reachable on no channel | 111 / 376 | 29.5 % |

**What the club should do:** 111 people (3 in 10) cannot legally be contacted on any channel. The trial-class sign-up sheet asks for a phone but not an email: adding one email box plus a clear yes/no is the cheapest fix in the whole CRM.

## Activation

Two working segments, a replenishment and a re-permission segment, plus one journey trigger (*trial class → membership*, with a 20 % control group). Saved segments store the rule, not the rows; consent is applied inside the database and cannot be switched off from the screen. Details: [docs/activation-plan.md](docs/activation-plan.md).

## What I would build next

- A review screen with *approve / reject* buttons (today: `select approve_review(id);` in the SQL editor).
- A weaker review signal for first name + first surname, to catch the 15 shortened names.
- A family layer above the person, for the children's section (the parent pays; the child trains).

## How to run it

Stack: Next.js on Vercel, Postgres on Supabase. In the Supabase SQL Editor paste and run `supabase/setup_all.sql` (one file), or the parts in order: `supabase/01_schema.sql` → `02_normalisation.sql` → `03_resolution.sql` → `04_views_segments.sql` → `05_security.sql` → `06_seed_sources.sql` → `07_run.sql`. Then set `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_ANON_KEY` (locally in `.env.local`, on Vercel in Settings → Environment Variables) and `npm install && npm run dev`.

The data is regenerated with `python3 scripts/generate_data.py` (fixed seed) and turned into SQL with `python3 scripts/csv_to_sql.py`. The defects injected on purpose are listed in [data/defects_injected.md](data/defects_injected.md).

Other documents: [AI log](docs/ai-log.md) · [video script](docs/video-script.md).
