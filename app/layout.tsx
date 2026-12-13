import type { Metadata } from "next";
import Link from "next/link";
import "./globals.css";

export const metadata: Metadata = {
  title: "Dojo Kaizen · CRM",
  description: "Single source of truth for a judo club: one person, one id, every source.",
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en">
      <body>
        <header className="topbar">
          <Link href="/" className="brand">
            <span className="brand-mark">改</span> Dojo Kaizen <span className="muted">CRM</span>
          </Link>
          <nav>
            <Link href="/contacts">Contacts</Link>
            <Link href="/segments">Segments</Link>
            <Link href="/quality">Data quality</Link>
            <Link href="/model">Model &amp; identity rule</Link>
          </nav>
        </header>
        <main>{children}</main>
        <footer className="footer">
          Synthetic data only — every name, email and phone is invented. Numbers are computed live from the
          database against a fixed cut-off date (14/12/2026) so they are reproducible.
        </footer>
      </body>
    </html>
  );
}
