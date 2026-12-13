import { db } from "@/lib/supabase";
import { LIFECYCLE, int } from "@/lib/format";

export const dynamic = "force-dynamic";

export default async function ModelPage() {
  const { data } = await db().from("resolution_summary").select("*").order("ord");
  const v = (n: number) => int((data || []).find((r: any) => r.ord === n)?.value);

  return (
    <>
      <h1>Model &amp; identity rule</h1>

      <h2>The identity rule</h2>
      <div className="card">
        <p style={{ marginTop: 0 }}>
          The CRM mints its own <code>contact_id</code> the first time a person appears. It belongs to no source system
          and never changes. Emails and phones are <b>attributes used to find someone</b>, never the key: people change
          email, couples share a phone, the sign-up sheets have no email and the shop has no phone.
        </p>
        <p>
          <b>An email or phone proposes a match; the name can veto it.</b> If both rows carry a name and the first name
          or first surname differ, they are not merged — the pair goes to a person.
        </p>
        <ol className="rule">
          <li><span className="n">1</span><div><b>Same normalised email</b> → same person, automatic.<div className="small muted">lower-case, trimmed; must look like name@domain.tld</div></div><span className="badge ok">{v(2)} rows</span></li>
          <li><span className="n">2</span><div><b>No usable email, same normalised phone</b> → same person, automatic.<div className="small muted">spaces, dashes, brackets removed; +34/0034 unified; 9 digits</div></div><span className="badge ok">{v(3)} rows</span></li>
          <li><span className="n">3</span><div><b>Two contacts share a phone but have different emails</b> → merged and <b>flagged</b>.<div className="small muted">typically someone who changed email; names must agree (otherwise: a family phone → review)</div></div><span className="badge warn">{v(4)} merges</span></li>
          <li><span className="n">4</span><div><b>Same full name and same town, nothing else in common</b> → <b>never merged</b>, queued for review.<div className="small muted">two “María López García” in Madrid is normal; a wrong merge mixes two people’s consent</div></div><span className="badge warn">{v(6)} pairs</span></li>
          <li><span className="n">5</span><div><b>No usable email or phone</b> → own contact, counted.<div className="small muted">e.g. a phone written in the name box: we do not guess, we count it</div></div><span className="badge neutral">{v(7)} rows</span></li>
        </ol>
        <p className="small muted" style={{ marginBottom: 0 }}>
          Passes run in this order and a row resolved in an earlier pass is never reconsidered. Every row gets a line in
          <code> contact_source_link</code> with the pass and a score. When two contacts merge, the older id survives; the
          other stays in the table with <code>merged_into</code> pointing at the survivor, so old references still resolve and
          the merge can be undone. Running the routine twice creates nothing the second time.
        </p>
      </div>

      <h2>The data model</h2>
      <div className="model">
        <div className="entity">
          <h4>source_cuotas</h4>
          <div className="small muted">membership software · 1 row = 1 quarterly fee</div>
          <ul><li className="pk">_row</li><li>cuota_id, nombre, email, telefono</li><li>municipio, plan, periodo_inicio, importe</li><li>acepta_comunicaciones (S/N)</li></ul>
        </div>
        <div className="entity">
          <h4>source_tienda</h4>
          <div className="small muted">online shop · 1 row = 1 order · no phone</div>
          <ul><li className="pk">_row</li><li>pedido_id, email_cliente, nombre_envio</li><li>ciudad_envio, fecha, producto, categoria</li><li>newsletter</li></ul>
        </div>
        <div className="entity">
          <h4>source_eventos</h4>
          <div className="small muted">sign-up sheets · 1 row = 1 sign-up · no email</div>
          <ul><li className="pk">_row</li><li>inscripcion_id, nombre_completo, movil</li><li>localidad, evento, tipo, cinturon, fecha</li><li>acepta_whatsapp (S/N)</li></ul>
        </div>
        <div className="entity core">
          <h4>contact_source_link</h4>
          <div className="small muted">which source row became which person, and why</div>
          <ul><li className="pk">link_id</li><li>contact_id → contact</li><li>source_name + source_row_id (unique)</li><li>match_method, match_score</li><li>resolved_contact_id (for undo)</li></ul>
        </div>
        <div className="entity core">
          <h4>contact</h4>
          <div className="small muted">one row per human</div>
          <ul><li className="pk">contact_id (minted)</li><li>display_name, email_norm, phone_norm, city</li><li>lifecycle_stage (derived)</li><li>consent_email / _whatsapp + date</li><li>belt, plan, member_since</li><li>merged_into → contact</li></ul>
        </div>
        <div className="entity">
          <h4>contact_identifier</h4>
          <div className="small muted">every email/phone ever seen</div>
          <ul><li className="pk">kind + value + contact_id</li><li>a phone may belong to 2 people</li></ul>
        </div>
        <div className="entity">
          <h4>interaction</h4>
          <div className="small muted">many per person, each dated</div>
          <ul><li className="pk">interaction_id</li><li>contact_id → contact</li><li>occurred_at, type, amount, channel</li><li>source_name + source_row_id</li></ul>
        </div>
        <div className="entity">
          <h4>consent_event</h4>
          <div className="small muted">history of yes/no; latest wins</div>
          <ul><li className="pk">consent_event_id</li><li>contact_id → contact</li><li>channel, granted, recorded_at</li></ul>
        </div>
        <div className="entity">
          <h4>segment · review_queue · merge_log</h4>
          <div className="small muted">rules, open questions, trail</div>
          <ul><li>segment.criteria (JSON rule)</li><li>review_queue: pair + reason</li><li>merge_log: survivor, merged, pass</li></ul>
        </div>
      </div>
      <div className="card small" style={{ marginTop: 12 }}>
        <b>How they connect, out loud.</b> One contact has many interactions; one interaction belongs to exactly one
        contact. One contact has many source links; one source row resolves to at most one contact. The three source
        tables never point at a contact directly: they are joined only through the link table, because the join is a
        decision and decisions get recorded. A row that matched nothing becomes its own contact and is counted.
      </div>

      <h2>Lifecycle (derived from interactions, never typed)</h2>
      <div className="table-wrap">
        <table>
          <thead><tr><th>Stage</th><th>Rule</th></tr></thead>
          <tbody>
            {Object.keys(LIFECYCLE).map((k) => (
              <tr key={k}><td><b>{LIFECYCLE[k].label}</b> <code className="small">{k}</code></td><td>{LIFECYCLE[k].help}</td></tr>
            ))}
          </tbody>
        </table>
      </div>

      <h2>Consent and reachability</h2>
      <div className="card">
        <ul style={{ margin: 0 }}>
          <li>Consent is stored as a history of statements per channel; the <b>latest statement wins</b> (a later “no” beats an older “yes”).</li>
          <li>Email consent comes from the yes/no on every membership form and from the newsletter box at checkout. An unticked box is <b>not</b> read as a withdrawal, because nobody asked.</li>
          <li>WhatsApp consent comes from the yes/no on the sign-up sheets.</li>
          <li>Reachable on a channel = a usable address <b>and</b> consent on that channel.</li>
          <li>Every audience is filtered for consent <b>inside the database</b> (<code>segment_members</code>). The website has no way to ask for non-consented people.</li>
        </ul>
      </div>
    </>
  );
}
