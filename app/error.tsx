"use client";

export default function Error({ error }: { error: Error & { digest?: string } }) {
  return (
    <div className="notice">
      <b>Something went wrong loading this page.</b>
      <p className="small">{error.message}</p>
      <p className="small muted">
        Most common cause on Vercel: the Supabase environment variables are missing, or were added without redeploying.
      </p>
    </div>
  );
}
