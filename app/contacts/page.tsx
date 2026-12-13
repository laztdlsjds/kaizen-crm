import Link from "next/link";
import { db } from "@/lib/supabase";
import { LIFECYCLE, SOURCE, fmtDate, eur, int, normText } from "@/lib/format";

export const dynamic = "force-dynamic";

const PAGE_SIZE = 25;

export default async function ContactsPage({
  searchParams,
}: {
  searchParams: Promise<{ [key: string]: string | undefined }>;
}) {
  const sp = await searchParams;
  // characters that would break a PostgREST filter are removed, not escaped
  const q = (sp.q || "").replace(/[,()%*\\:"']/g, " ").trim().slice(0, 60);
  const stage = sp.stage && LIFECYCLE[sp.stage] ? sp.stage : "";
  const page = Math.max(1, parseInt(sp.page || "1", 10) || 1);

  let query = db()
    .from("contact_profile")
    .select(
      "contact_id,display_name,email_norm,phone_norm,city,lifecycle_stage,consent_email,consent_whatsapp,reachable_email,reachable_whatsapp,sources,last_interaction,total_spend",
      { count: "exact" }
    )
    .order("contact_id")
    .range((page - 1) * PAGE_SIZE, page * PAGE_SIZE - 1);

  if (q) {
    const n = normText(q);
    const digits = q.replace(/\D/g, "");
    // values are double-quoted because emails contain dots, which PostgREST treats as separators
    const parts = [`name_norm.ilike."*${n}*"`, `email_norm.ilike."*${n}*"`, `city.ilike."*${q}*"`];
    if (digits.length >= 3) parts.push(`phone_norm.ilike."*${digits}*"`);
    if (/^\d+$/.test(q)) parts.push(`contact_id.eq.${q}`);
    query = query.or(parts.join(","));
  }
  if (stage) query = query.eq("lifecycle_stage", stage);

  const { data, count, error } = await query;
  if (error) throw new Error(error.message);
  const rows: any[] = data || [];
  const total = count || 0;
  const pages = Math.max(1, Math.ceil(total / PAGE_SIZE));

  const link = (p: number) => {
    const params = new URLSearchParams();
    if (q) params.set("q", q);
    if (stage) params.set("stage", stage);
    params.set("page", String(p));
    return `/contacts?${params.toString()}`;
  };

  return (
    <>
      <h1>Contacts</h1>
      <p className="muted">
        One row per person (merged ids are hidden; they redirect to the survivor). Consent is shown per channel: a person
        is <b>reachable</b> only with a usable address <i>and</i> consent on that channel.
      </p>

      <form className="inline" action="/contacts">
        <input name="q" defaultValue={q} placeholder="Name, email, phone, town or id" style={{ minWidth: 280 }} />
        <select name="stage" defaultValue={stage}>
          <option value="">All stages</option>
          {Object.keys(LIFECYCLE).map((k) => (
            <option key={k} value={k}>{LIFECYCLE[k].label}</option>
          ))}
        </select>
        <button type="submit">Search</button>
        {(q || stage) && <Link href="/contacts">Clear</Link>}
        <span className="muted small">{int(total)} contacts</span>
      </form>

      <div className="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Id</th>
              <th>Name</th>
              <th>Email · phone</th>
              <th>Stage</th>
              <th>Email</th>
              <th>WhatsApp</th>
              <th>Sources</th>
              <th>Last activity</th>
              <th className="num">Total spend</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((c) => (
              <tr key={c.contact_id}>
                <td><Link href={`/contacts/${c.contact_id}`}>#{c.contact_id}</Link></td>
                <td>
                  <Link href={`/contacts/${c.contact_id}`}>{c.display_name || <span className="muted">(no usable name)</span>}</Link>
                  <div className="small muted">{c.city || ""}</div>
                </td>
                <td className="small">
                  {c.email_norm || <span className="muted">no email</span>}
                  <br />
                  {c.phone_norm || <span className="muted">no phone</span>}
                </td>
                <td><span className="badge neutral">{LIFECYCLE[c.lifecycle_stage]?.label || c.lifecycle_stage}</span></td>
                <td><Consent reachable={c.reachable_email} consent={c.consent_email} /></td>
                <td><Consent reachable={c.reachable_whatsapp} consent={c.consent_whatsapp} /></td>
                <td className="small">{(c.sources || []).map((s: string) => SOURCE[s] || s).join(", ")}</td>
                <td>{fmtDate(c.last_interaction)}</td>
                <td className="num">{eur(c.total_spend)}</td>
              </tr>
            ))}
            {rows.length === 0 && (
              <tr><td colSpan={9} className="muted">Nobody matches that search.</td></tr>
            )}
          </tbody>
        </table>
      </div>

      <div className="pager">
        {page > 1 ? <Link href={link(page - 1)}>← Previous</Link> : <span className="muted">← Previous</span>}
        <span className="muted">Page {page} of {pages}</span>
        {page < pages ? <Link href={link(page + 1)}>Next →</Link> : <span className="muted">Next →</span>}
      </div>
    </>
  );
}

function Consent({ reachable, consent }: { reachable: boolean; consent: boolean }) {
  if (reachable) return <span className="badge ok">reachable</span>;
  if (consent) return <span className="badge warn">consent, no address</span>;
  return <span className="badge no">no consent</span>;
}
