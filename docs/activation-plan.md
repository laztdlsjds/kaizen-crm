# Activation plan · Dojo Kaizen CRM

All segments are saved as rules (JSON in `segment.criteria`) and re-run every time they are opened. Every audience goes through `segment_members()`, which keeps only people with a usable address **and** consent on the chosen channel; there is no switch to turn that off. Counts below are as of the data cut-off (14/12/2026).

## Segment 1 · Trial class, never joined — *conversion*

- **Brief row:** prospect with consent who never bought → conversion sequence.
- **Rule:** has a `trial_class` interaction, has no `fee` interaction, channel WhatsApp.
- **Count:** 110 match the rule → **78** reachable.
- **Why WhatsApp:** the trial-class sign-up sheet asks for a mobile, not an email. Before the CRM nobody could see that this whole funnel is invisible to email.
- **What we send:** an invitation to a second free class at the same weekday and time they tried, then the first-month offer. This is the only audience where a discount is justified.

## Segment 2 · Former members to win back — *reactivation*

- **Brief row:** consented, no interaction in nine months → reactivation, with a defined stop and a suppression.
- **Rule:** `lifecycle = former_member`, inactive ≥ 270 days, channel email.
- **Count:** 13 match → **9** reachable.
- **Stop rule:** two messages, three weeks apart. Whoever ignores both is suppressed from reactivation for 12 months.

## Segment 3 · Judogi due for replacement — *replenishment*

- **Brief row:** bought a product with a known replacement cycle.
- **Rule:** member or veteran, bought category `judogi`, last judogi ≥ 12 months ago, channel email.
- **Count:** 13 match → **12** reachable.

## Segment 4 · Re-permission — *governance*

- **Rule:** email consent stated ≥ 24 months ago, channel email. **Count:** 59 → **48**.
- **What we send:** one message asking them to confirm. Whoever does not confirm is treated as no consent.

## Journey trigger · Trial class → membership

| | |
|---|---|
| **Event that starts it** | a new sign-up of type `clase_prueba` lands in the sign-up sheet |
| **Who enters** | the person took a trial class in the last 14 days and has never paid a fee |
| **Who is excluded** | anyone who already pays a fee; no WhatsApp consent or no usable phone; merged ids (only live contacts exist in the view); the control group |
| **Control group** | a fixed 20 % of contacts, chosen by a hash of `contact_id` (`in_control_group`), so the same person is always in the same group and it does not depend on who builds the list |
| **Messages** | day 1: thanks + photo of the class + same slot next week; day 7: first-month offer; stop as soon as a fee appears |
| **How we know it worked** | conversion = share who pay a first fee within 30 days of the trial class, **treated vs control**. The lift is the difference. With about 5 trial classes a month the club needs several months of data before reading it |
| **Saved as** | `JOURNEY · Trial class → membership (14-day window)` — today: 4 match → 3 reachable → 1 held out → **2** enter |

## Export

The CSV (button on /segments) contains only `contact_id`, `first_name` and the one address for the chosen channel. `contact_id` lets the results be read back into the CRM; the first name personalises; nothing else leaves the system. Surname, town, spend, belt and history are not needed to send a message, so they are not exported. The number of rows always equals the audience count on screen, because both come from the same function.
