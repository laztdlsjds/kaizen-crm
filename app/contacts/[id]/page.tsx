import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { db } from "@/lib/supabase";
import { LIFECYCLE, METHOD, SOURCE, TYPE, fmtDate, eur, int } from "@/lib/format";

export const dynamic = "force-dynamic";

export default async function ContactPage({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ [key: string]: string | undefined }>;
}) {
  const { id } = await params;
  const sp = await searchParams;
  if (!/^\d+$/.test(id)) notFound();
  const sb = db();

  const { data: c, error } = await sb.from("contact").select("*").eq("contact_id", id).maybeSingle();
  if (error) throw new Error(error.message);
  if (!c) notFound();
  // A dead id is never a dead end: it resolves to the contact that absorbed it.
  if (c.merged_into) redirect(`/contacts/${c.merged_into}?from=${c.contact_id}`);

  const [profile, interactions, sources, absorbed, consents, reviews] = await Promise.all([
    sb.from("contact_profile").select("*").eq("contact_id", id).maybeSingle(),
    sb.from("interaction").select("*").eq("contact_id", id).order("occurred_at", { ascending: false }),
    sb.from("contact_source_detail").select("*").eq("contact_id", id).order("source_name").order("source_row_id"),
    sb.from("merge_log").select("*").eq("survivor_id", id).order("merge_id"),
    sb.from("consent_event").select("*").eq("contact_id", id).order("recorded_at", { ascending: false }),
    sb.from("review_queue_readable").select("*").or(`contact_a.eq.${id},contact_b.eq.${id}`),
  ]);
  const p: any = profile.data || {};
  const inter: any[] = interactions.data || [];
  const src: any[] = sources.data || [];
  const merges: any[] = absorbed.data || [];
  const cons: any[] = consents.data || [];
  const revs: any[] = (reviews.data || []).filter((r: any) => r.status === "pending");

  return (
    <>
      <p className="small"><Link href="/contacts">← All contacts</Link></p>
      {sp.from && (
        <div className="notice info">
          You opened <b>#{sp.from}</b>. That id was merged into <b>#{c.contact_id}</b>; it is kept, pointing here, so
          nothing linked to the old number breaks.
        </div>
      )}
      <h1>
        {c.display_name || "(no usable name)"} <span className="muted">#{c.contact_id}</span>
      </h1>
      <p>
        <span className="badge neutral">{LIFECYCLE[c.lifecycle_stage]?.label}</span>{" "}
        <span className="muted small">{LIFECYCLE[c.lifecycle_stage]?.help}</span>
      </p>

      <div className="grid grid-2">
        <div className="card">
          <h3 style={{ marginTop: 0 }}>Who</h3>
          <dl className="kv">
            <dt>Preferred email</dt><dd>{c.email_norm || <span className="muted">none usable</span>}</dd>
            <dt>Preferred phone</dt><dd>{c.phone_norm || <span className="muted">none usable</span>}</dd>
            <dt>Town</dt><dd>{c.city || "—"}</dd>
            <dt>Belt</dt><dd>{c.current_belt || <span className="muted">unknown (no sign-up sheet)</span>}</dd>
            <dt>Plan</dt><dd>{c.current_plan || "—"}</dd>
            <dt>First fee on record</dt><dd>{fmtDate(c.member_since)}</dd>
          </dl>
          <h3>Consent (latest statement wins)</h3>
          <dl className="kv">
            <dt>Email</dt>
            <dd>
              {c.consent_email ? <span className="badge ok">yes</span> : <span className="badge no">no</span>}{" "}
              <span className="small muted">{c.consent_email_date ? `stated ${fmtDate(c.consent_email_date)}` : "never stated"}</span>
              {p.reachable_email ? "" : c.consent_email ? <span className="small"> · but no usable email</span> : ""}
            </dd>
            <dt>WhatsApp</dt>
            <dd>
              {c.consent_whatsapp ? <span className="badge ok">yes</span> : <span className="badge no">no</span>}{" "}
              <span className="small muted">{c.consent_whatsapp_date ? `stated ${fmtDate(c.consent_whatsapp_date)}` : "never stated"}</span>
            </dd>
          </dl>
        </div>

        <div className="card">
          <h3 style={{ marginTop: 0 }}>Computed from the data (never typed in)</h3>
          <dl className="kv">
            <dt>First seen</dt><dd>{fmtDate(p.first_seen)}</dd>
            <dt>Last activity</dt><dd>{fmtDate(p.last_interaction)} {p.days_since_last != null && <span className="muted small">({int(p.days_since_last)} days ago)</span>}</dd>
            <dt>Frequency</dt><dd>{int(p.n_fees)} fees · {int(p.n_orders)} shop orders · {int(p.n_events)} events</dd>
            <dt>Value</dt><dd>{eur(p.total_spend)} <span className="muted small">(shop {eur(p.shop_spend)})</span></dd>
            <dt>Categories bought</dt><dd>{(p.categories || []).join(", ") || "—"}</dd>
            <dt>Came in through</dt><dd>{SOURCE[p.first_source] || "—"}</dd>
            <dt>Control group</dt><dd>{p.in_control_group ? "yes — held out of journeys" : "no"}</dd>
          </dl>
        </div>
      </div>

      {(merges.length > 0 || revs.length > 0) && (
        <>
          <h2>Merges and open questions</h2>
          {merges.map((m) => (
            <div key={m.merge_id} className="notice">
              Absorbed <Link href={`/contacts/${m.merged_id}`}>#{m.merged_id}</Link> in pass {m.pass} — {m.reason}
              {m.flagged ? " · flagged for a human to check" : ""}
              {m.undone_at ? " · undone" : ""}
            </div>
          ))}
          {revs.map((r) => {
            const other = String(r.contact_a) === id ? { id: r.contact_b, name: r.name_b, email: r.email_b } : { id: r.contact_a, name: r.name_a, email: r.email_a };
            return (
              <div key={r.review_id} className="notice">
                Possibly the same person as <Link href={`/contacts/${other.id}`}>#{other.id} {other.name}</Link>{" "}
                ({other.email || "no email"}) — <b>{r.reason.replaceAll("_", " ")}</b>: {r.evidence}. Not merged: a person
                decides (review #{r.review_id}).
              </div>
            );
          })}
        </>
      )}

      <h2>Timeline · every source on one line</h2>
      <div className="table-wrap">
        <table>
          <thead>
            <tr><th>Date</th><th>What</th><th>Detail</th><th>Source</th><th className="num">Amount</th></tr>
          </thead>
          <tbody>
            {inter.map((i) => (
              <tr key={i.interaction_id}>
                <td>{fmtDate(i.occurred_at)}</td>
                <td>{TYPE[i.type] || i.type}</td>
                <td>{i.detail}{i.category ? <span className="muted small"> · {i.category}</span> : null}</td>
                <td className="small">{SOURCE[i.source_name]}</td>
                <td className="num">{i.amount_eur != null && Number(i.amount_eur) > 0 ? eur(i.amount_eur) : "—"}</td>
              </tr>
            ))}
            {inter.length === 0 && <tr><td colSpan={5} className="muted">No dated interactions.</td></tr>}
          </tbody>
        </table>
      </div>

      <h2>Sources resolved into this contact</h2>
      <p className="muted small">
        Raw values exactly as they arrived, and the rule that attached each row to this person. This is the answer to
        “why do you think these are the same person?”.
      </p>
      <div className="table-wrap">
        <table>
          <thead>
            <tr><th>Source</th><th>Record</th><th>Name as typed</th><th>Email as typed</th><th>Phone as typed</th><th>Rule</th><th className="num">Score</th></tr>
          </thead>
          <tbody>
            {src.map((s) => (
              <tr key={`${s.source_name}-${s.source_row_id}`}>
                <td className="small">{SOURCE[s.source_name]}</td>
                <td className="small">{s.source_record_id}<div className="muted">row {s.source_row_id}</div></td>
                <td><code>{s.raw_name || "∅"}</code></td>
                <td><code>{s.raw_email || (s.source_name === "eventos" ? "(no field)" : "∅")}</code></td>
                <td><code>{s.raw_phone || (s.source_name === "tienda" ? "(no field)" : "∅")}</code></td>
                <td className="small">
                  {METHOD[s.match_method] || s.match_method}
                  {String(s.resolved_contact_id) !== id && <div className="muted">first resolved to #{s.resolved_contact_id}</div>}
                </td>
                <td className="num">{s.match_score}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      {cons.length > 0 && (
        <>
          <h2>Consent history</h2>
          <div className="table-wrap">
            <table>
              <thead><tr><th>Date</th><th>Channel</th><th>Answer</th><th>Source</th></tr></thead>
              <tbody>
                {cons.map((e) => (
                  <tr key={e.consent_event_id}>
                    <td>{fmtDate(e.recorded_at)}</td>
                    <td>{e.channel}</td>
                    <td>{e.granted ? <span className="badge ok">yes</span> : <span className="badge no">no</span>}</td>
                    <td className="small">{SOURCE[e.source_name]} · row {e.source_row_id}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </>
      )}
    </>
  );
}
