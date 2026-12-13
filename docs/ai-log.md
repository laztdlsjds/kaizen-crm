# AI log

**Tool used:** Claude (Anthropic), in a chat with a code workspace, for almost all of the code: data generator, SQL schema, normalisation, the resolution routine, the Next.js screens and first drafts of these documents. **Decisions that were mine:** the business (a judo club, because I have trained judo for years and know how members actually behave), and *(complete: which other decisions you made or changed — e.g. lifecycle stages, which segments, the name veto, what goes in the export)*.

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

## What the AI could not see on its own (design limits found by measuring)

- Pass 4 compares the **full** normalised name. Grading showed 15 real people split only because one source wrote the name without the second surname (*María López* vs *María López García*). Not fixed on purpose: a looser rule would add review noise; it is listed as the next improvement.
- 7 more people are split because one of their rows has no usable email or phone (a phone written in the name box, an 8-digit phone, an empty email in the shop). The CRM counts them instead of guessing — that is the honest outcome.

## What I fixed or decided by hand

*(Write this yourself, in your own words. Only what you actually did.)*

## One thing I understand now that I did not before

*(Write this yourself. A suggestion to think about: why the email is an attribute and not the key, or why the join between a source row and a person has to be a recorded decision.)*
