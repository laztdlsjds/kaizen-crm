"use client";

import { useEffect, useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import { db } from "@/lib/supabase";
import { LIFECYCLE, TYPE, int } from "@/lib/format";

const CATEGORIES = ["judogi", "cinturon", "protecciones", "bolsa", "textil"];
const NUMBER_FIELDS: { key: string; label: string; hint: string }[] = [
  { key: "min_days_since_last", label: "Inactive for at least (days)", hint: "recency" },
  { key: "max_days_since_last", label: "Active in the last (days)", hint: "recency" },
  { key: "min_total_spend", label: "Total spend at least (€)", hint: "value" },
  { key: "max_days_since_trial", label: "Trial class in the last (days)", hint: "journey trigger" },
  { key: "min_months_since_judogi", label: "Last judogi bought ≥ (months) ago", hint: "replenishment" },
  { key: "min_months_since_consent", label: "Consent older than (months)", hint: "re-permission" },
];

type Funnel = { matching_rule: number; reachable: number; held_out: number; audience: number };

// Keep only the keys that carry a value: the stored rule stays readable.
function clean(c: any) {
  const out: any = {};
  for (const [k, v] of Object.entries(c || {})) {
    if (v === "" || v === null || v === undefined || v === false) continue;
    if (Array.isArray(v) && v.length === 0) continue;
    out[k] = NUMBER_FIELDS.some((f) => f.key === k) ? Number(v) : v;
  }
  if (out.channel !== "whatsapp") out.channel = "email";
  return out;
}

export default function SegmentBuilder({ initial, openedName }: { initial: any; openedName: string }) {
  const router = useRouter();
  const [c, setC] = useState<any>({ channel: "email", ...(initial || {}) });
  const [funnel, setFunnel] = useState<Funnel | null>(null);
  const [error, setError] = useState("");
  const [name, setName] = useState("");
  const [description, setDescription] = useState("");
  const [saving, setSaving] = useState(false);
  const [saved, setSaved] = useState("");

  const criteria = useMemo(() => clean(c), [c]);
  const key = JSON.stringify(criteria);

  // Live count: re-run the rule in the database every time a criterion changes.
  useEffect(() => {
    let cancelled = false;
    const t = setTimeout(async () => {
      const { data, error } = await db().rpc("segment_funnel", { criteria });
      if (cancelled) return;
      if (error) { setError(error.message); setFunnel(null); return; }
      setError("");
      setFunnel(Array.isArray(data) ? data[0] : data);
    }, 250);
    return () => { cancelled = true; clearTimeout(t); };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key]);

  const set = (k: string, v: any) => { setSaved(""); setC((prev: any) => ({ ...prev, [k]: v })); };
  const toggleStage = (s: string) => {
    const cur: string[] = Array.isArray(c.lifecycle) ? c.lifecycle : [];
    set("lifecycle", cur.includes(s) ? cur.filter((x) => x !== s) : [...cur, s]);
  };

  async function save() {
    if (!name.trim()) { setError("Give the segment a name."); return; }
    setSaving(true);
    const { error } = await db().from("segment").insert({ name: name.trim().slice(0, 80), description: description.trim().slice(0, 500) || null, criteria });
    setSaving(false);
    if (error) { setError(error.message); return; }
    setSaved(`Saved “${name.trim()}”. The definition is stored, not the ${funnel ? funnel.audience : ""} rows.`);
    setName(""); setDescription("");
    router.refresh();
  }

  const channelLabel = criteria.channel === "whatsapp" ? "WhatsApp" : "email";

  return (
    <div className="card">
      {openedName && <p className="small muted" style={{ marginTop: 0 }}>Opened: <b>{openedName}</b> — re-run just now.</p>}
      <div className="builder">
        <label>
          Channel (consent is checked for this channel)
          <select value={criteria.channel} onChange={(e) => set("channel", e.target.value)}>
            <option value="email">Email</option>
            <option value="whatsapp">WhatsApp</option>
          </select>
        </label>
        <label>
          Has done
          <select value={c.has_type || ""} onChange={(e) => set("has_type", e.target.value)}>
            <option value="">—</option>
            {Object.keys(TYPE).map((t) => <option key={t} value={t}>{TYPE[t]}</option>)}
          </select>
        </label>
        <label>
          Has never done
          <select value={c.lacks_type || ""} onChange={(e) => set("lacks_type", e.target.value)}>
            <option value="">—</option>
            {Object.keys(TYPE).map((t) => <option key={t} value={t}>{TYPE[t]}</option>)}
          </select>
        </label>
        <label>
          Bought category
          <select value={c.bought_category || ""} onChange={(e) => set("bought_category", e.target.value)}>
            <option value="">—</option>
            {CATEGORIES.map((t) => <option key={t} value={t}>{t}</option>)}
          </select>
        </label>
        <label>
          Never bought category
          <select value={c.not_bought_category || ""} onChange={(e) => set("not_bought_category", e.target.value)}>
            <option value="">—</option>
            {CATEGORIES.map((t) => <option key={t} value={t}>{t}</option>)}
          </select>
        </label>
        <label>
          Came in through
          <select value={c.first_source || ""} onChange={(e) => set("first_source", e.target.value)}>
            <option value="">—</option>
            <option value="cuotas">Membership fees</option>
            <option value="tienda">Online shop</option>
            <option value="eventos">Sign-up sheets</option>
          </select>
        </label>
        {NUMBER_FIELDS.map((f) => (
          <label key={f.key}>
            {f.label} <span className="muted" style={{ fontWeight: 400 }}>· {f.hint}</span>
            <input type="number" min={0} value={c[f.key] ?? ""} onChange={(e) => set(f.key, e.target.value)} />
          </label>
        ))}
        <div className="field" style={{ gridColumn: "1 / -1" }}>
          Lifecycle stage (none ticked = any)
          <span className="checks">
            {Object.keys(LIFECYCLE).map((s) => (
              <label key={s}>
                <input type="checkbox" checked={Array.isArray(c.lifecycle) && c.lifecycle.includes(s)} onChange={() => toggleStage(s)} />
                {LIFECYCLE[s].label}
              </label>
            ))}
          </span>
        </div>
        <label style={{ gridColumn: "1 / -1", flexDirection: "row", alignItems: "center", gap: 8, fontWeight: 400 }}>
          <input type="checkbox" checked={!!c.exclude_control} onChange={(e) => set("exclude_control", e.target.checked)} />
          Hold out the 20 % control group (for journeys: they get nothing, so we can measure the lift)
        </label>
      </div>

      <h3>Live count</h3>
      {funnel ? (
        <div className="funnel">
          <div className="step"><b>{int(funnel.matching_rule)}</b>match the rule</div>
          <div className="step"><b>{int(funnel.reachable)}</b>of them reachable by {channelLabel}</div>
          {criteria.exclude_control && <div className="step"><b>−{int(funnel.held_out)}</b>held out (control)</div>}
          <div className="step final"><b>{int(funnel.audience)}</b>audience</div>
        </div>
      ) : (
        <p className="muted">{error ? "" : "Counting…"}</p>
      )}
      <p className="small muted">
        Rule sent to the database: <code>{key}</code>
      </p>
      {error && <p className="badge no">{error}</p>}

      <div className="form inline" style={{ display: "flex", gap: 8, flexWrap: "wrap", alignItems: "center", marginTop: 10 }}>
        <input placeholder="Segment name" value={name} onChange={(e) => setName(e.target.value)} style={{ minWidth: 240 }} />
        <input placeholder="What it is for (optional)" value={description} onChange={(e) => setDescription(e.target.value)} style={{ minWidth: 300 }} />
        <button onClick={save} disabled={saving}>{saving ? "Saving…" : "Save definition"}</button>
        <a className="button secondary" href={`/api/export?criteria=${encodeURIComponent(key)}`}>Export CSV ({funnel ? int(funnel.audience) : "…"} rows)</a>
      </div>
      {saved && <p className="badge ok">{saved}</p>}
    </div>
  );
}
