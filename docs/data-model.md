# Data model · Dojo Kaizen CRM

## What a customer is

For this club a customer is **one adult person** who trains, buys or signs up. Not a household and not a company. (The children's section is out of scope: there the payer is a parent and the trainee a child, which needs a family layer above the person. That is the first thing I would add.) Trial-class leads and paying members live in the **same table**, told apart by a derived `lifecycle_stage`, so the funnel is visible.

## Entities

```mermaid
erDiagram
  contact {
    bigint contact_id PK "minted by the CRM, never changes"
    text display_name
    text email_norm "preferred email (attribute, not key)"
    text phone_norm "preferred phone (attribute, not key)"
    text lifecycle_stage "derived"
    bool consent_email
    bool consent_whatsapp
    text current_belt "business layer"
    bigint merged_into FK "dead id points at survivor"
  }
  contact_identifier {
    text kind PK "email | phone"
    text value PK
    bigint contact_id PK, FK
  }
  contact_source_link {
    bigint link_id PK
    bigint contact_id FK "current owner"
    bigint resolved_contact_id FK "owner when resolved (undo)"
    text source_name "unique with source_row_id"
    bigint source_row_id
    text match_method
    numeric match_score
  }
  interaction {
    bigint interaction_id PK
    bigint contact_id FK
    timestamptz occurred_at
    text type
    numeric amount_eur
  }
  consent_event {
    bigint consent_event_id PK
    bigint contact_id FK
    text channel
    bool granted
    date recorded_at
  }
  source_cuotas {
    bigint _row PK "line in the CSV"
  }
  source_tienda {
    bigint _row PK "line in the CSV"
  }
  source_eventos {
    bigint _row PK "line in the CSV"
  }
  contact ||--o{ contact_identifier : "found by"
  contact ||--o{ contact_source_link : "resolved from"
  contact ||--o{ interaction : "did"
  contact ||--o{ consent_event : "stated"
  source_cuotas ||--o| contact_source_link : ""
  source_tienda ||--o| contact_source_link : ""
  source_eventos ||--o| contact_source_link : ""
```

| Table | One row is | Key | Notes |
|---|---|---|---|
| `source_cuotas` | one quarterly fee, as it arrived | `_row` | membership software: name, email, phone, town, plan, date, amount, email consent S/N |
| `source_tienda` | one online order, as it arrived | `_row` | email, shipping name and town, product, category, amount, newsletter box. **No phone** |
| `source_eventos` | one sign-up (trial class, seminar, championship) | `_row` | name, mobile, town, event, belt, date, WhatsApp consent S/N. **No email** |
| `contact` | one person | `contact_id` (minted) | golden record: display fields chosen by a survivorship rule, everything else derived |
| `contact_identifier` | one email or phone seen for a person | `kind + value + contact_id` | a value can belong to two people (family phone), which is why it is not a key |
| `contact_source_link` | one source row resolved into one person | `link_id`; `source_name + source_row_id` unique | records the pass (`match_method`) and a score |
| `interaction` | one thing that happened | `interaction_id`; one per source row | fee, shop order, trial class, seminar, championship |
| `consent_event` | one yes/no statement | `consent_event_id` | current consent = latest statement per channel |
| `merge_log` / `review_queue` | one merge / one open question | — | the trail and the human decisions |
| `segment` | one saved rule | `segment_id` | `criteria` JSON; the rows are never stored |

## Relationships, said out loud

- One contact has many interactions; one interaction belongs to exactly one contact.
- One contact has many source links; one source row resolves to **at most one** contact (unique constraint).
- The three source tables never point at a contact. They are joined only through the link table, because the join is a decision and decisions get recorded.
- One contact has many identifiers; one identifier value may belong to more than one contact.
- A merged contact is never deleted: `merged_into` points at the survivor and `resolved_contact_id` on each link remembers where the row was first placed, so a merge can be undone (`undo_merge`).

## Normalisation (on the way in, never in place)

The raw value stays in the source table. The comparable value is computed by pure SQL functions that return `NULL` instead of guessing (`supabase/02_normalisation.sql`, 30 tests in `tests/normalisation_test.sql`):

- **Email:** trim, lowercase, must look like `name@domain.tld`. Dots and `+tags` are *not* stripped.
- **Phone:** remove spaces, dashes, dots, brackets; unify `+34` / `0034`; must be 9 digits starting 6–9. An 8-digit number is rejected, not padded.
- **Name (for comparison only):** lowercase, accents removed, spaces collapsed. A name containing digits or `@` is not a name.
- **Dates:** `yyyy-mm-dd` or `dd/mm/yyyy`; anything else, or 31/02, is `NULL`.

## The identity rule

Passes run strongest first; a row resolved in one pass is never reconsidered.

| Pass | Rule | Confidence | Count |
|---|---|---|---|
| 1 | Same normalised email | high, automatic | 1,044 rows |
| 2 | No usable email, same normalised phone | high, automatic | 342 rows |
| 3 | Two contacts share a phone, different emails, names agree | medium, merge + flag | 12 merges (54 rows) |
| 4 | Same full name + same town, no identifier in common | low, **review only** | 42 pairs |
| 5 | No usable email or phone | — own contact | 21 rows |

**Name veto** (passes 1–3): if both rows carry a name and the first name or the first surname differ, the match is refused and the pair goes to review. 6 rows were kept apart this way (4 couples sharing a family phone).

**Survivorship** for display fields: membership file over shop over sign-up sheets, properly-cased value over SHOUTED, most recent first. Lifecycle, consent and all metrics are recomputed from interactions after every run.

**Idempotent:** only rows with no link are processed, so the second run creates nothing.

**Result against ground truth:** 1,476 rows, 314 real people, 376 contacts. 0 contacts mix two people. 61 people are split (41 already proposed in review; 15 differ by a shortened name; 7 have no usable identifier on one side).

## Lifecycle (derived)

| Stage | Rule |
|---|---|
| `lead` | known, never paid anything |
| `customer` | paid for gear or an event, never a fee |
| `member` | last quarterly fee started in the last 92 days |
| `veteran` | member with 4+ fees |
| `former_member` | paid fees, last one ended |

Measured against a fixed cut-off date (`crm_settings.as_of_date = 2026-12-14`) so the numbers are reproducible.
