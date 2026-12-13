import Link from "next/link";

export default function NotFound() {
  return (
    <>
      <h1>Not found</h1>
      <p>There is no contact with that id. <Link href="/contacts">Back to contacts</Link></p>
    </>
  );
}
