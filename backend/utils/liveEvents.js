// Tiny in-memory Server-Sent-Events hub for the teacher dashboard.
//
// Flow: any successful write (POST/PUT/PATCH/DELETE) to a student-facing
// route (leave, attendance, assignments, attempts...) triggers a lightweight
// "something changed" ping to every connected dashboard. The dashboard then
// refetches its own summary (the ping carries no data, so there is nothing
// sensitive on the wire and no per-teacher routing to get wrong).
//
// Single-process only. If you ever run multiple Node instances, swap the
// `clients` set for Redis pub/sub - the rest of the code stays the same.

const clients = new Set(); // Set<{ res, userId }>

export function addLiveClient(res, userId) {
  const client = { res, userId };
  clients.add(client);
  return () => clients.delete(client);
}

export function broadcastLive(event) {
  const payload = `data: ${JSON.stringify({ ...event, at: Date.now() })}\n\n`;
  for (const c of clients) {
    try {
      c.res.write(payload);
    } catch {
      clients.delete(c);
    }
  }
}

// URL prefix -> event type the dashboard understands.
const ROUTE_TYPES = [
  ["/api/student-leaves", "leave"],
  ["/api/student-attendance", "attendance"],
  ["/api/student-assignments", "assignment"],
  ["/api/student-progress", "attempt"],
  ["/api/assessments", "attempt"],
  ["/api/unit-unlocks", "unit"],
  ["/api/class-timetables", "timetable"],
];

// Mount once, before the routers: app.use(liveBroadcastMiddleware)
export function liveBroadcastMiddleware(req, res, next) {
  if (req.method === "GET" || req.method === "HEAD" || req.method === "OPTIONS") return next();

  res.on("finish", () => {
    if (res.statusCode >= 300) return;
    const url = req.originalUrl || req.url || "";
    const hit = ROUTE_TYPES.find(([prefix]) => url.startsWith(prefix));
    if (hit) broadcastLive({ type: hit[1], method: req.method });
  });
  next();
}

// Keeps proxies (nginx, Cloudflare) from closing idle streams.
setInterval(() => {
  for (const c of clients) {
    try {
      c.res.write(": ping\n\n");
    } catch {
      clients.delete(c);
    }
  }
}, 25000).unref();
