import Link from "next/link";
import { db } from "@/lib/supabase";
import { int, fmtDate } from "@/lib/format";
import SegmentBuilder from "./SegmentBuilder";

export const dynamic = "force-dynamic";

export default async function SegmentsPage({
  searchParams,
}: {
  searchParams: Promise<{ [key: string]: string | undefined }>;
}) {
  const sp = await searchParams;
  const { data, error } = await db().from("segment_live").select("*").order("segment_id");
  if (error) throw new Error(error.message);
  const segments: any[] = data || [];
  const opened = sp.id ? segments.find((s) => String(s.segment_id) === sp.id) : null;

  return (
    <>
      <h1>Segments</h1>
      <p className="muted">
        A segment is a <b>rule</b>, not a list. Saving stores the definition (JSON); every time it is opened the database
        runs it again, so the count changes as the data changes. Consent is not a box you can untick: it is applied
        inside the database, at the bottom of every audience query, for the channel you choose.
      </p>

      <SegmentBuilder
        key={opened ? opened.segment_id : "new"}
        initial={opened ? opened.criteria : { channel: "email" }}
        openedName={opened ? opened.name : ""}
      />

      <h2>Saved segments · live counts</h2>
      <div className="table-wrap">
        <table>
          <thead>
            <tr><th>Segment</th><th>Rule (as stored)</th><th className="num">Audience now</th><th></th></tr>
          </thead>
          <tbody>
            {segments.map((s) => (
              <tr key={s.segment_id}>
                <td style={{ maxWidth: 380 }}>
                  <b>{s.name}</b> {s.is_journey && <span className="badge warn">journey trigger</span>}
                  <div className="small muted">{s.description}</div>
                  <div className="small muted">saved {fmtDate(s.created_at)}</div>
                </td>
                <td><code className="small">{JSON.stringify(s.criteria)}</code></td>
                <td className="num"><b>{int(s.live_count)}</b></td>
                <td style={{ whiteSpace: "nowrap" }}>
                  <Link href={`/segments?id=${s.segment_id}`}>Open</Link>{" · "}
                  <a href={`/api/export?id=${s.segment_id}`}>CSV</a>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <p className="small muted">
        The CSV holds only what a campaign needs: <code>contact_id</code> (to read results back), first name (to
        personalise) and the one address for the chosen channel. Surname, town, spend, belt and history stay in the CRM.
      </p>
    </>
  );
}
