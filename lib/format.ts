export const LIFECYCLE: Record<string, { label: string; help: string }> = {
  lead: { label: "Lead", help: "Known to us (free trial class, sign-up), never paid anything" },
  customer: { label: "Customer", help: "Paid for gear or an event, never a membership fee" },
  member: { label: "Member", help: "Paying fees: last quarterly fee started in the last 92 days" },
  veteran: { label: "Veteran member", help: "Member with 4+ quarterly fees on record (a year or more)" },
  former_member: { label: "Former member", help: "Paid fees in the past, last fee ended" },
};

export const METHOD: Record<string, string> = {
  p1_email: "Pass 1 · same email",
  p1_email_name_veto: "Pass 1 · email matched, name vetoed → review",
  p2_phone: "Pass 2 · same phone (no email)",
  p2_phone_name_veto: "Pass 2 · phone matched, name vetoed → review",
  p3_phone_merge: "Pass 3 · same phone, different email (merged, flagged)",
  p5_no_identifier: "Pass 5 · no usable email or phone",
  exact_duplicate: "Exact duplicate of another row",
};

export const SOURCE: Record<string, string> = {
  cuotas: "Membership fees",
  tienda: "Online shop",
  eventos: "Sign-up sheets",
};

export const TYPE: Record<string, string> = {
  fee: "Quarterly fee",
  shop_order: "Shop order",
  trial_class: "Trial class",
  seminar: "Seminar",
  championship: "Championship",
};

export function fmtDate(v: any): string {
  if (!v) return "—";
  const s = String(v).slice(0, 10);
  const [y, m, d] = s.split("-");
  return d && m && y ? `${d}/${m}/${y}` : s;
}

export function eur(v: any): string {
  if (v === null || v === undefined || v === "") return "—";
  const n = Number(v);
  return n.toLocaleString("es-ES", { minimumFractionDigits: 2, maximumFractionDigits: 2 }) + " €";
}

export function int(v: any): string {
  if (v === null || v === undefined) return "—";
  return Number(v).toLocaleString("es-ES");
}

export function pct(value: any, denominator: any): string {
  const v = Number(value);
  const d = Number(denominator);
  if (!d) return "—";
  return ((v / d) * 100).toLocaleString("es-ES", { maximumFractionDigits: 1 }) + " %";
}

// "María López" → "maria lopez", same rule as norm_name() in the database
export function normText(s: string): string {
  return s.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().replace(/\s+/g, " ").trim();
}
