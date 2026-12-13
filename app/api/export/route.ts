import { db } from "@/lib/supabase";

export const dynamic = "force-dynamic";

// CSV of the current audience. It calls segment_members(), the same function
// the live count uses, so the number of rows always equals the count on screen,
// and non-consented people cannot be in it.
export async function GET(req: Request) {
  const url = new URL(req.url);
  const sb = db();
  let criteria: any = {};
  let name = "segment";

  const id = url.searchParams.get("id");
  if (id) {
    if (!/^\d+$/.test(id)) return new Response("Bad segment id", { status: 400 });
    const { data, error } = await sb.from("segment").select("name,criteria").eq("segment_id", id).maybeSingle();
    if (error) return new Response(error.message, { status: 500 });
    if (!data) return new Response("Segment not found", { status: 404 });
    criteria = data.criteria;
    name = data.name;
  } else {
    try {
      criteria = JSON.parse(url.searchParams.get("criteria") || "{}");
    } catch {
      return new Response("Criteria must be JSON", { status: 400 });
    }
  }
  if (!criteria || typeof criteria !== "object" || Array.isArray(criteria)) criteria = {};
  const channel = criteria.channel === "whatsapp" ? "whatsapp" : "email";

  const { data, error } = await sb.rpc("segment_members", { criteria });
  if (error) return new Response(error.message, { status: 500 });
  const rows: any[] = (data as any[]) || [];

  const esc = (v: any) => {
    const s = v === null || v === undefined ? "" : String(v);
    return /[",\n;]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s;
  };
  const header = ["contact_id", "first_name", channel === "whatsapp" ? "whatsapp_phone" : "email"];
  const lines = [header.join(",")].concat(
    rows.map((r) =>
      [r.contact_id, (r.display_name || "").split(" ")[0], channel === "whatsapp" ? r.phone_norm : r.email_norm]
        .map(esc)
        .join(",")
    )
  );

  const slug =
    name.toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "").replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "") ||
    "segment";
  return new Response(lines.join("\n") + "\n", {
    headers: {
      "Content-Type": "text/csv; charset=utf-8",
      "Content-Disposition": `attachment; filename="${slug}-${channel}-${rows.length}.csv"`,
      "Cache-Control": "no-store",
    },
  });
}
