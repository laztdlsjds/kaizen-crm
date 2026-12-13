import Link from "next/link";
import { db } from "@/lib/supabase";
import { LIFECYCLE, int } from "@/lib/format";

export const dynamic = "force-dynamic";

export default async function Home() {
  const sb = db();
  const [summary, stages] = await Promise.all([
    sb.from("resolution_summary").select("*").order("ord"),
    sb.from("contact_profile").select("lifecycle_stage"),
  ]);
  if (summary.error) throw new Error(summary.error.message);
  const rows: any[] = summary.data || [];
  const byOrd = (n: number) => rows.find((r) => r.ord === n)?.value;

  const counts: Record<string, number> = {};
  for (const r of (stages.data || []) as any[]) counts[r.lifecycle_stage] = (counts[r.lifecycle_stage] || 0) + 1;

  return (
    <>
      <h1>Dojo Kaizen — one person, one id</h1>
      <p className="lead">
        Dojo Kaizen is a small judo and self-defence club in Madrid. The same people keep coming back — they take a
        free trial class, join, pay a fee every quarter, buy a judogi online, sign up for a seminar — but each of those
        lands in a different place: the membership software, the online shop and the paper/WhatsApp sign-up sheets.
        None of them shares an id, the sign-up sheets carry no email and the shop carries no phone. Today the club cannot
        answer the questions it lives on: <b>who took a trial class and never joined</b>, <b>who stopped coming</b>, and
        <b> who it is actually allowed to message</b>. This CRM gives every person one id of its own, joins all three
        sources to it with a rule anyone can read, and turns that into audiences that respect consent.
      </p>

      <div className="grid grid-4" style={{ marginTop: 18 }}>
        <div className="card stat">
          <div className="value">{int(byOrd(1))}</div>
          <div className="label">source records</div>
          <div className="why">as they arrived from 3 systems</div>
        </div>
        <div className="card stat">
          <div className="value">{int(byOrd(9))}</div>
          <div className="label">people</div>
          <div className="why">one contact_id each, minted by the CRM</div>
        </div>
        <div className="card stat">
          <div className="value">{int(byOrd(4))}</div>
          <div className="label">automatic merges, flagged</div>
          <div className="why">same phone, different email</div>
        </div>
        <div className="card stat">
          <div className="value">{int(byOrd(6))}</div>
          <div className="label">pairs waiting for a human</div>
          <div className="why">same name + town: never merged automatically</div>
        </div>
      </div>

      <h2>Where everybody is in the relationship</h2>
      <div className="grid grid-4">
        {Object.keys(LIFECYCLE).map((k) => (
          <Link key={k} href={`/contacts?stage=${k}`} className="card stat" style={{ color: "inherit" }}>
            <div className="value">{int(counts[k] || 0)}</div>
            <div className="label">{LIFECYCLE[k].label}</div>
            <div className="why">{LIFECYCLE[k].help}</div>
          </Link>
        ))}
      </div>

      <h2>How {int(byOrd(1))} records became {int(byOrd(9))} people</h2>
      <div className="table-wrap">
        <table>
          <thead>
            <tr><th>Step</th><th className="num">Count</th><th>What it means</th></tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.ord}>
                <td>{r.label}</td>
                <td className="num">{int(r.value)}</td>
                <td className="muted">{r.note}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <p className="small muted">
        The rule behind these numbers is on <Link href="/model">Model &amp; identity rule</Link>. The six health numbers
        are on <Link href="/quality">Data quality</Link>.
      </p>
    </>
  );
}
