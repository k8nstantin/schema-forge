// The app's addresses (task SF-88, step 6): #/ is Home, #/connections, #/new (#/new/<design> to read again into a design
// that holds nothing; ?connection=<id> to start from a connection) and #/read/<read> are pages, and a design's address is
// as before (#/<design id>/<perspective>/...), told from a page by its UUID's form.

/** A UUID's form, as the server writes one. */
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export type Page =
  | { page: "home" }
  | { page: "connections" }
  | { page: "new"; design?: string; connection?: string }
  | { page: "read"; read: string }
  | { page: "design"; design: string };

/** The page the address names. */
export function pageOf(hash: string): Page {
  const [path = "", query = ""] = hash.replace(/^#\/?/, "").split("?");
  const [first = "", second = ""] = path.split("/");
  const connection = new URLSearchParams(query).get("connection");
  if (first === "connections") return { page: "connections" };
  if (first === "new") {
    return {
      page: "new",
      ...(second ? { design: decodeURIComponent(second) } : {}),
      ...(connection ? { connection } : {}),
    };
  }
  if (first === "read" && second) return { page: "read", read: decodeURIComponent(second) };
  if (UUID.test(decodeURIComponent(first))) return { page: "design", design: decodeURIComponent(first) };
  return { page: "home" };
}

/** Goes to an address of the app. */
export function goTo(address: string) {
  window.location.hash = address;
}
