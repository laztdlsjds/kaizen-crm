import Link from "next/link";
import { db } from "@/lib/supabase";
import { int, pct, SOURCE } from "@/lib/format";

export const dynamic = "force-dynamic";

// The SQL behind each number (full definitions: supabase/04_views_segments.sql → view data_quality)
const SQL: Record<string, string> = {
  usable_email: "select count(*) from contact_profile where email_norm is not null;\n-- denominator: select count(*) from contact_profile;",
  email_consent: "select count(*) from contact_profile where consent_email;\n-- consent_email = latest email statement per person (refresh_contacts)",
  duplicates_merged: "select (select count(*) from source_row_norm) - (select count(*) from contact_profile);\n-- denominator: every source row loaded",
  unresolved_rows:
    "rows linked by 'p5_no_identifier' or a '%name_veto' rule,\n+ rows of the smaller contact in every PENDING review pair\n-- denominator: every source row loaded",
  stale_24m: "select count(*) from contact_profile where last_interaction is null or days_since_last > 730;",
  unreachable: "select count(*) from contact_profile where not reachable_email and not reachable_whatsapp;\n-- reachable = usable address AND consent on that channel",
};

const ACTION: Record<string, string> = {
  usable_email: "Identity capture: offer something at the trial class in exchange for an email (the sign-up sheet has no email field).",
  email_consent: "Add the consent question to the shop checkout as an explicit yes/no, not a pre-unticked box.",
  duplicates_merged: "Nothing to do: this is the value of unifying. Keep the review queue short so it stays true.",
  unresolved_rows: "Spend 20 minutes a week on the review queue: 41 of 42 suggested pairs are right (graded against the ground truth).",
  stale_24m: "Do not mail them as if they were current. Re-permission first, then delete what does not answer.",
  unreachable: "Stop paying to store people we can never contact, or ask them once, on the channel we do have.",
};

export default async function QualityPage() {
  const sb = db();
  const [dq, summary, findings, review, merges, asof] = await Promise.all([
    sb.from("data_quality").select("*").order("ord"),
    sb.from("resolution_summary").select("*").order("ord"),
    sb.from("normalisation_findings").select("*"),
    sb.from("review_queue_readable").select("*").eq("status", "pending").order("review_id"),
    sb.from("merge_log").select("*").order("merge_id"),
    sb.from("crm_settings").select("value").eq("key", "as_of_date").maybeSingle(),
  ]);
  if (dq.error) throw new Error(dq.error.message);
  const numbers: any[] = dq.data || [];
  const rev: any[] = review.data || [];

  return (
    <>
      <h1>Data quality</h1>
      <p className="muted">
        Six numbers, each computed live from the database and shown with its denominator. Recency is measured against the
        data cut-off date <b>{asof.data?.value}</b>.
      </p>

      <div className="grid grid-3">
        {numbers.map((n) => (
          <div key={n.key} className="card stat">
            <div className="value">
              {int(n.value)} <span className="denom">/ {int(n.denominator)} · {pct(n.value, n.denominator)}</span>
            </div>
            <div className="label">{n.label}</div>
            <div className="why">{n.why}</div>
            <div className="why"><b>So what:</b> {ACTION[n.key]}</div>
            <details style={{ marginTop: 8 }}>
              <summary>SQL behind it</summary>
              <pre>{SQL[n.key]}</pre>
            </details>
          </div>
        ))}
      </div>

      <h2>Identity resolution, pass by pass</h2>
      <div className="table-wrap">
        <table>
          <thead><tr><th>Step</th><th className="num">Count</th><th>Note</th></tr></thead>
          <tbody>
            {(summary.data || []).map((r: any) => (
              <tr key={r.ord}><td>{r.label}</td><td className="num">{int(r.value)}</td><td className="muted">{r.note}</td></tr>
            ))}
          </tbody>
        </table>
      </div>

      <h2>What normalisation refused to read</h2>
      <p className="muted small">
        These values were not repaired or guessed: they come back empty and are counted. Each one is a finding about a
        source system.
      </p>
      <div className="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Source</th><th className="num">Rows</th><th className="num">Email empty</th><th className="num">Email rejected</th>
              <th className="num">Phone empty</th><th className="num">Phone rejected</th><th className="num">Name unusable</th>
              <th className="num">Date unreadable</th><th className="num">Exact duplicates</th>
            </tr>
          </thead>
          <tbody>
            {(findings.data || []).map((f: any) => (
              <tr key={f.source_name}>
                <td>{SOURCE[f.source_name]}</td>
                <td className="num">{int(f.rows)}</td>
                <td className="num">{f.source_name === "eventos" ? "no field" : int(f.email_empty)}</td>
                <td className="num">{int(f.email_rejected)}</td>
                <td className="num">{f.source_name === "tienda" ? "no field" : int(f.phone_empty)}</td>
                <td className="num">{int(f.phone_rejected)}</td>
                <td className="num">{int(f.name_unusable)}</td>
                <td className="num">{int(f.date_unparsed)}</td>
                <td className="num">{int(f.exact_duplicates)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <h2>Review queue · {int(rev.length)} pairs waiting for a person</h2>
      <p className="muted small">
        Never merged automatically. Approving one runs <code>select approve_review(id);</code> in the SQL editor, which
        merges with a trail; <code>select undo_merge(contact_id);</code> reverses any merge.
      </p>
      <div className="table-wrap">
        <table>
          <thead><tr><th>#</th><th>Why suggested</th><th>Contact A</th><th>Contact B</th></tr></thead>
          <tbody>
            {rev.map((r) => (
              <tr key={r.review_id}>
                <td>{r.review_id}</td>
                <td className="small">
                  <b>{r.reason.replaceAll("_", " ")}</b>
                  <div className="muted">{r.evidence}</div>
                </td>
                <td className="small">
                  <Link href={`/contacts/${r.contact_a}`}>#{r.contact_a} {r.name_a}</Link>
                  <div className="muted">{r.email_a || "no email"} · {r.city_a || "—"}</div>
                </td>
                <td className="small">
                  <Link href={`/contacts/${r.contact_b}`}>#{r.contact_b} {r.name_b}</Link>
                  <div className="muted">{r.email_b || "no email"} · {r.city_b || "—"}</div>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <h2>Merges made automatically · {int((merges.data || []).length)}</h2>
      <div className="table-wrap">
        <table>
          <thead><tr><th>Survivor</th><th>Merged id (kept, points at survivor)</th><th>Pass</th><th>Reason</th><th>Status</th></tr></thead>
          <tbody>
            {(merges.data || []).map((m: any) => (
              <tr key={m.merge_id}>
                <td><Link href={`/contacts/${m.survivor_id}`}>#{m.survivor_id}</Link></td>
                <td><Link href={`/contacts/${m.merged_id}`}>#{m.merged_id}</Link></td>
                <td>{m.pass}</td>
                <td className="small">{m.reason}</td>
                <td>{m.undone_at ? <span className="badge neutral">undone</span> : m.flagged ? <span className="badge warn">flagged</span> : <span className="badge ok">approved</span>}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </>
  );
}
