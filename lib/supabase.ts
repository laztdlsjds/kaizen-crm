import { createClient } from "@supabase/supabase-js";

// One client for server and browser. It only ever uses the public anon key:
// what the anon key may read or write is decided by RLS in supabase/05_security.sql.
export function db() {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key) {
    throw new Error(
      "Missing NEXT_PUBLIC_SUPABASE_URL or NEXT_PUBLIC_SUPABASE_ANON_KEY. Add them in .env.local (local) or Vercel → Settings → Environment Variables, then redeploy."
    );
  }
  return createClient(url, key, { auth: { persistSession: false } });
}
