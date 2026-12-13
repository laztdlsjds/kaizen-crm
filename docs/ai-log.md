# AI log

**Tool used:** Claude (Anthropic), in a chat with a code workspace, for almost all of the code: data generator, SQL schema, normalisation, the resolution routine, the Next.js screens and first drafts of these documents. **Decisions that were mine:** the business (a judo club, because I have trained judo for years and know how members actually behave), which tools to use (based on what I have built with AI before), the club's name (I rejected two names it proposed and kept *Kaizen*), and the segments (it first picked two on its own; I corrected them later). A second Claude Code session helped me deploy it (build, database checks, GitHub, Vercel) and tidied the wording of this log from my notes.

How I worked: one task per prompt, schema pasted every time, and every number on screen checked against a ground truth. The data generator writes down who is really behind every row (`data/truth_rows.csv`), and `tests/evaluate_resolution.sql` grades the identity resolution against it. That test is what caught most of the mistakes below.

## What I asked for and got straight away

- The synthetic data generator with a fixed seed and an exact list of injected defects.
- Normalisation functions that return `NULL` instead of guessing, with tests (30 pass).
- The CSV-to-SQL loader, the four main screens, the CSV export.

## What it got confidently wrong, and how it was caught

1. **"Rows not resolved" was inflated four-fold.** The first version of the data-quality number counted *every* row of any contact sitting in a pending review pair: 296 of 1,476 rows (20 %). It looked plausible. Asking what exactly it counted gave the answer: a member with ten clean fee rows whose only open question is one shop order bought with a work email contributed eleven "unresolved" rows — but the ten fees were never in doubt, only the one order was. The definition was changed to count only the smaller side of each pending pair, plus rows with no usable identifier or kept apart by the name veto: **86 rows (5.8 %)**. Same data, a number that means something.
2. **The first identifier design made family phones impossible.** The plan was one row per email/phone value, unique, pointing at one contact. That silently assumes a phone belongs to one person — the exact assumption the brief warns about. Changed to allow the same value on several contacts, which is what lets the name veto keep the 4 couples that share a phone apart (0 of the 4 were wrongly merged).
3. **Search broke on emails.** The contact search built a PostgREST `or=` filter by pasting the text in; an email contains dots, which that syntax treats as separators. Fixed by quoting the values.
4. **Smaller ones:** the five starting segments were inserted in a random order (an anti-join does not keep order), and the segment builder nested a `<label>` inside a `<label>` (invalid HTML).
5. **The deployment guide it wrote failed at the database step.** The guide said the whole database could be created by pasting one file (`setup_all.sql`) into the Supabase SQL Editor and pressing *Run*. It failed straight away with `relation "an" does not exist`. The AI blamed a truncated paste and told me to run the seven files one by one. The real cause was a choice in the Supabase editor: *Run and enable RLS* changes what gets run, and that broke the script. I ran it again with *Run without RLS* and it worked first time. Nothing is left unprotected: the project's own security file (`05_security.sql`) switches Row Level Security on with read-only rules for the public key. The same guide also assumed `npm` was installed on my computer; it was not, so the app was built inside a Docker container instead.

## What the AI could not see on its own (design limits found by measuring)

- Pass 4 compares the **full** normalised name. Grading showed 15 real people split only because one source wrote the name without the second surname (*María López* vs *María López García*). Not fixed on purpose: a looser rule would add review noise; it is listed as the next improvement.
- 7 more people are split because one of their rows has no usable email or phone (a phone written in the name box, an 8-digit phone, an empty email in the shop). The CRM counts them instead of guessing — that is the honest outcome.

## What I fixed or decided by hand

- **I set the tools and the order of work.** I told the AI which stack to use and in what order: data first, then the database, then the screens, then deploying.
- **I chose the name.** It proposed two names for the club; I rejected both and kept *Kaizen*.
- **I corrected the segments.** It started with two segments it had chosen without asking me. I had forgotten to specify them, so I changed them afterwards.
- **I fixed the database setup myself.** When the one-paste setup failed in Supabase, I found that *Run without RLS* made it work (item 5 above).
- **I made it check before publishing.** Before deploying I asked for the build to be fixed without switching off type checking, and for the identity figures to be rerun on a local Postgres to confirm they matched the README. They did: 376 contacts, 0 wrong merges, 41 of 42 review suggestions right. I also asked it not to change the SQL logic or the figures without asking me first, and never to use the secret Supabase key.

## One thing I understand now that I did not before

How a live app can be published for free, and which parts of it are public. The code lives on GitHub; Vercel rebuilds the site on every push; the data lives in Supabase. The Supabase address and the public key are meant to be visible to every visitor, and they are not what keeps the data safe. The rules inside the database are: here, visitors can read and save a segment, but they cannot change or delete anything. That is why the public key can go into Vercel, the secret key is never used, and `.env.local` never goes into the repository.
