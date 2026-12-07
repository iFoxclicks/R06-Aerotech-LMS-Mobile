// Data protection for the CRM mobile API.
//
// CRM *executives* never receive raw lead phone numbers or e-mails from this API:
//   - every response is walked and numbers / e-mails are masked before it leaves the server
//   - bulk import, delete and any "export style" call is refused
//   - numeric search is refused (it would let someone guess a number digit by digit)
//   - masked values sent back by the app can never overwrite real data
// The only way to get a number is POST /leads/:id/reveal (see crmController.revealNumber): one number,
// at the moment of the call, rate limited and written to the lead's history.
//
// CRM admins / master keep full data (they own it) but the mobile API has no export endpoint at all.

const PHONE_KEYS = new Set(["mobile", "mobile2", "mobile3", "mobile4", "phone"]);
const MASK_CHAR = "\u2022"; // •

export const maskPhone = (v) => {
  const d = String(v || "").replace(/\D/g, "");
  if (!d) return "";
  return MASK_CHAR.repeat(Math.max(6, d.length - 2)) + d.slice(-2);
};

export const maskEmail = (v) => {
  const s = String(v || "");
  const at = s.indexOf("@");
  if (at < 1) return s ? MASK_CHAR.repeat(5) : "";
  return s[0] + MASK_CHAR.repeat(4) + s.slice(at);
};

// any 10+ digit run inside FREE TEXT fields (notes, enquiry text, history) is masked too.
// Only these keys are scanned, so ids / dates are never touched.
const TEXT_KEYS = new Set(["text", "note", "enquiry", "description", "message", "title"]);
const maskText = (t) =>
  t.replace(/(\+?\d[\d\s-]{8,}\d)/g, (m) => (m.replace(/\D/g, "").length >= 10 ? maskPhone(m) : m));

export function maskDeep(node, key = "") {
  if (Array.isArray(node)) return node.map((n) => maskDeep(n, key));
  if (node && typeof node === "object") {
    const out = {};
    for (const [k, v] of Object.entries(node)) out[k] = maskDeep(v, k);
    return out;
  }
  if (typeof node === "string") {
    if (PHONE_KEYS.has(key)) return maskPhone(node);
    if (key === "email" || key === "emailAddress") return maskEmail(node);
    return TEXT_KEYS.has(key) ? maskText(node) : node;
  }
  return node;
}

const looksMasked = (v) => typeof v === "string" && (v.includes(MASK_CHAR) || /^x+/i.test(v));

export function crmGuard(req, res, next) {
  if (req.crm?.role !== "executive") return next(); // admins / master: unrestricted data, still no export route

  const path = req.path;
  const method = req.method;

  // the one controlled place a number is handed out: leave its response untouched
  if (method === "POST" && /^\/leads\/[^/]+\/reveal$/.test(path)) return next();

  // 1. no bulk import, no deleting leads, no deleting data from the phone
  if (method === "DELETE" && path.startsWith("/leads")) return res.status(403).json({ message: "Executives cannot delete leads" });
  if (path === "/leads/bulk") return res.status(403).json({ message: "Bulk import is available to CRM admins only" });

  // 2. numeric search is an oracle for guessing numbers
  const q = String(req.query.q || "");
  if (q && q.replace(/\D/g, "").length >= 3) return res.status(400).json({ message: "Search by name, college or course (number search is disabled)" });

  // 3. executives cannot change phone / e-mail; masked values from the app are dropped
  if (req.body && typeof req.body === "object") {
    for (const k of ["mobile2", "mobile3", "mobile4", "consultantName"]) {
      if (method === "PATCH" && path.startsWith("/leads/")) delete req.body[k];
    }
    if (method === "PATCH" && path.startsWith("/leads/")) { delete req.body.mobile; delete req.body.email; }
    for (const k of Object.keys(req.body)) if (looksMasked(req.body[k])) delete req.body[k];
  }

  // 4. mask whatever the controller sends back
  const json = res.json.bind(res);
  res.json = (body) => {
    let safe = body;
    try { safe = maskDeep(JSON.parse(JSON.stringify(body))); } catch { /* non-serialisable: send as is */ }
    res.set("Cache-Control", "no-store");
    return json(safe);
  };
  next();
}
