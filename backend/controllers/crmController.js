import bcrypt from "bcryptjs";
import QRCode from "qrcode";
import mongoose from "mongoose";
import { CrmStaff, CrmLead, CrmTask, CrmRule, CrmSetting, DEFAULT_STAGES } from "../models/crmModels.js";
import { signCrmToken } from "../middleware/crmAuth.js";
import User from "../models/userModel.js";
import { getRoles, isPrivileged } from "../utils/userRoles.js";

const wrap = (fn) => async (req, res) => {
  try { await fn(req, res); }
  catch (e) { console.error("CRM error:", e); res.status(500).json({ message: e.message || "CRM error" }); }
};

const isExec = (req) => req.crm.role === "executive";
const scope = (req) => (isExec(req) ? { assignedTo: req.crm.id } : {});
const log = (type, text, by = "System") => ({ type, text, by });

async function getStages() {
  const s = await CrmSetting.findOne({ key: "pipeline" });
  return s?.value?.length ? s.value : DEFAULT_STAGES;
}

// ---- Automation: assignment (round-robin / least-loaded) + auto follow-up ----
async function applyAutomation(lead) {
  const rules = await CrmRule.find({ enabled: true });
  const assign = rules.find((r) => r.kind === "assignment");
  if (assign && !lead.assignedTo) {
    const execs = await CrmStaff.find({ role: "executive", active: true });
    if (execs.length) {
      const counts = await CrmLead.aggregate([
        { $match: { assignedTo: { $in: execs.map((e) => e._id) }, status: { $nin: ["Admitted", "Lost"] } } },
        { $group: { _id: "$assignedTo", n: { $sum: 1 } } },
      ]);
      const load = Object.fromEntries(counts.map((c) => [String(c._id), c.n]));
      execs.sort((a, b) => (load[String(a._id)] || 0) - (load[String(b._id)] || 0));
      lead.assignedTo = execs[0]._id;
      lead.history.push(log("assigned", `Auto-assigned to ${execs[0].name} (${assign.name})`));
      assign.runs += 1; await assign.save();
    }
  }
  const fu = rules.find((r) => r.kind === "followup");
  if (fu) {
    const hrs = Number(fu.config?.afterHours ?? 24);
    lead.followUps.push({ dueAt: new Date(Date.now() + hrs * 3600 * 1000), type: "Call", note: "Auto follow-up: first contact", createdBy: "Automation" });
    lead.history.push(log("followup", `Follow-up auto-scheduled in ${hrs}h (${fu.name})`));
    fu.runs += 1; await fu.save();
  }
}

// =========================== PUBLIC ===========================
export const publicInfo = wrap(async (_req, res) => {
  res.json({ org: "R06 Aerotech", colleges: (await getColleges()), courses: ["B.E / B.Tech", "Diploma", "M.E / M.Tech", "MBA", "Certification Program", "Other"] });
});
async function getColleges() {
  try {
    const col = mongoose.connection.collection("colleges");
    const rows = await col.find({}, { projection: { name: 1 } }).limit(50).toArray();
    const names = rows.map((r) => r.name).filter(Boolean);
    if (names.length) return names;
  } catch { /* ignore */ }
  return ["R06 Aerotech Main Campus"];
}

export const publicEnquiry = wrap(async (req, res) => {
  const { name, mobile, email, course, college, city, enquiry, src, ref } = req.body || {};
  if (!name?.trim()) return res.status(400).json({ message: "Name is required" });
  const digits = String(mobile || "").replace(/\D/g, "");
  if (digits.length < 10) return res.status(400).json({ message: "Enter a valid mobile number" });
  const mobile10 = digits.slice(-10);

  const dup = await CrmLead.findOne({ mobile: mobile10, createdAt: { $gt: new Date(Date.now() - 24 * 3600 * 1000) } });
  if (dup) {
    dup.history.push(log("note", "Re-submitted the enquiry form", "Enquiry Form"));
    await dup.save();
    return res.status(200).json({ ok: true, duplicate: true });
  }
  const source = src === "qr" ? "QR Code" : src === "social" ? "Social Media" : src === "referral" ? "Referral" : "Enquiry Link";
  const lead = new CrmLead({
    name: name.trim(), mobile: mobile10, email, course, college, city, enquiry, source,
    branch: ref || "",
    status: (await getStages())[0].name,
    priority: "Warm",
    history: [log("created", `Lead captured automatically via ${source}`, "Enquiry Form")],
  });
  await applyAutomation(lead);
  await lead.save();
  res.status(201).json({ ok: true });
});

// =========================== AUTH ===========================
export const staffLogin = wrap(async (req, res) => {
  const { email, password } = req.body || {};
  const staff = await CrmStaff.findOne({ email: String(email || "").toLowerCase().trim() });
  let ok = false;
  if (staff && staff.active) {
    if (staff.userId) {
      // linked to an LMS account (e.g. a teacher): same password as their normal login
      const u = await User.findById(staff.userId).select("password status role roles");
      // master / director accounts need 2FA, so they open the CRM from "Switch role" instead of a password-only login
      if (u && getRoles(u).some(isPrivileged)) {
        return res.status(403).json({ message: "Open the CRM from Switch role inside your portal (this account uses two-factor sign-in)." });
      }
      ok = !!(u && u.password && u.status === "Active" && (await u.comparePassword(password || "")));
    } else {
      ok = await bcrypt.compare(password || "", staff.password);
    }
  }
  if (!ok) return res.status(401).json({ message: "Invalid email or password" });
  staff.lastLogin = new Date(); await staff.save();
  res.json({
    token: signCrmToken(staff),
    user: { _id: staff._id, name: staff.name, email: staff.email, role: staff.role, branch: staff.branch },
  });
});

export const me = wrap(async (req, res) => {
  res.json({ role: req.crm.role, name: req.crm.name, id: req.crm.id });
});

// =========================== LEADS ===========================
export const listLeads = wrap(async (req, res) => {
  const { status, source, assignedTo, priority, q, college, from, to } = req.query;
  const filter = { ...scope(req) };
  if (status === "open") filter.status = { $nin: ["Admitted", "Lost"] };
  else if (status) filter.status = status;
  if (source) filter.source = source;
  if (priority) filter.priority = priority;
  if (college) filter.college = college;
  if (assignedTo && !isExec(req)) filter.assignedTo = assignedTo === "none" ? null : assignedTo;
  if (from || to) filter.createdAt = { ...(from && { $gte: new Date(from) }), ...(to && { $lte: new Date(to + "T23:59:59") }) };
  if (q) {
    const rx = new RegExp(String(q).replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "i");
    filter.$or = [{ name: rx }, { mobile: rx }, { mobile2: rx }, { mobile3: rx }, { mobile4: rx }, { email: rx }, { college: rx }, { course: rx }, { consultantName: rx }];
  }
  const cap = isExec(req) ? 300 : 1000; // staff can never pull the whole database to a phone
  const skip = Math.max(0, Number(req.query.skip) || 0);
  const leads = await CrmLead.find(filter).sort({ createdAt: -1 }).skip(skip).limit(cap).populate("assignedTo", "name email");
  res.json(leads);
});

export const getLead = wrap(async (req, res) => {
  const lead = await CrmLead.findOne({ _id: req.params.id, ...scope(req) }).populate("assignedTo", "name email");
  if (!lead) return res.status(404).json({ message: "Lead not found" });
  res.json(lead);
});

const ph10 = (v) => String(v || "").replace(/\D/g, "").slice(-10);
const okPh = (v) => (ph10(v).length === 10 ? ph10(v) : "");

export const createLead = wrap(async (req, res) => {
  const b = req.body || {};
  if (!b.name?.trim() || !String(b.mobile || "").replace(/\D/g, "").length) return res.status(400).json({ message: "Name and mobile are required" });
  const lead = new CrmLead({
    name: b.name.trim(), mobile: String(b.mobile).replace(/\D/g, "").slice(-10), email: b.email, course: b.course, college: b.college,
    branch: b.branch, city: b.city, enquiry: b.enquiry, source: b.source || "Manual", priority: b.priority || "Warm",
    mobile2: okPh(b.mobile2), mobile3: okPh(b.mobile3), mobile4: okPh(b.mobile4), consultantName: b.consultantName,
    status: b.status || (await getStages())[0].name,
    assignedTo: isExec(req) ? req.crm.id : b.assignedTo || null,
    history: [log("created", `Lead created manually by ${req.crm.name}`, req.crm.name)],
  });
  if (b.autoAutomate !== false) await applyAutomation(lead);
  await lead.save();
  res.status(201).json(lead);
});

export const bulkCreateLeads = wrap(async (req, res) => {
  const rows = Array.isArray(req.body?.rows) ? req.body.rows : [];
  if (!rows.length) return res.status(400).json({ message: "No rows supplied" });
  const first = (await getStages())[0].name;
  const SRC = ["QR Code", "Website", "Social Media", "Walk-in", "Referral", "Enquiry Link", "Excel Import", "Manual", "Other"];

  // 1. validate + drop duplicates inside the file itself
  let skipped = 0;
  const seen = new Set();
  const prepared = [];
  for (const r of rows) {
    const mobile = ph10(r.mobile);
    if (!r.name || mobile.length < 10 || seen.has(mobile)) { skipped++; continue; }
    seen.add(mobile);
    prepared.push({ r, mobile });
  }

  // 2. ONE query to find numbers that already exist in the database
  const nums = prepared.map((p) => p.mobile);
  const existing = await CrmLead.find({ $or: [{ mobile: { $in: nums } }, { mobile2: { $in: nums } }, { mobile3: { $in: nums } }, { mobile4: { $in: nums } }] })
    .select("mobile mobile2 mobile3 mobile4").lean();
  const taken = new Set(existing.flatMap((l) => [l.mobile, l.mobile2, l.mobile3, l.mobile4]).filter(Boolean));

  // 3. load automation rules + executive workload ONCE (same logic as applyAutomation, in memory)
  const rules = await CrmRule.find({ enabled: true });
  const assignRule = rules.find((r) => r.kind === "assignment");
  const fuRule = rules.find((r) => r.kind === "followup");
  let execs = [];
  const load = {};
  if (assignRule && !isExec(req)) {
    execs = await CrmStaff.find({ role: "executive", active: true });
    if (execs.length) {
      const counts = await CrmLead.aggregate([
        { $match: { assignedTo: { $in: execs.map((e) => e._id) }, status: { $nin: ["Admitted", "Lost"] } } },
        { $group: { _id: "$assignedTo", n: { $sum: 1 } } },
      ]);
      counts.forEach((c) => { load[String(c._id)] = c.n; });
    }
  }
  const fuHrs = Number(fuRule?.config?.afterHours ?? 24);

  // 4. build all leads in memory
  const docs = [];
  let autoAssigned = 0;
  for (const { r, mobile } of prepared) {
    if (taken.has(mobile)) { skipped++; continue; }
    const history = [log("created", "Imported from Excel", req.crm.name)];
    const followUps = [];
    let assignedTo = isExec(req) ? req.crm.id : null;
    if (!assignedTo && execs.length) {
      execs.sort((x, y) => (load[String(x._id)] || 0) - (load[String(y._id)] || 0));
      const e = execs[0];
      assignedTo = e._id;
      load[String(e._id)] = (load[String(e._id)] || 0) + 1;
      history.push(log("assigned", `Auto-assigned to ${e.name} (${assignRule.name})`));
      autoAssigned++;
    }
    if (fuRule) {
      followUps.push({ dueAt: new Date(Date.now() + fuHrs * 3600 * 1000), type: "Call", note: "Auto follow-up: first contact", createdBy: "Automation" });
      history.push(log("followup", `Follow-up auto-scheduled in ${fuHrs}h (${fuRule.name})`));
    }
    docs.push({
      name: String(r.name).trim(), mobile, mobile2: okPh(r.mobile2), mobile3: okPh(r.mobile3), mobile4: okPh(r.mobile4),
      consultantName: r.consultantName, email: r.email, course: r.course, college: r.college, city: r.city,
      source: SRC.find((x) => x.toLowerCase() === String(r.source || "").trim().toLowerCase()) || "Excel Import",
      status: first, assignedTo, history, followUps,
    });
  }

  // 5. ONE bulk insert + rule counters
  let created = 0;
  if (docs.length) {
    const inserted = await CrmLead.insertMany(docs, { ordered: false });
    created = inserted.length;
    skipped += docs.length - created;
    if (assignRule && autoAssigned) await CrmRule.updateOne({ _id: assignRule._id }, { $inc: { runs: autoAssigned } });
    if (fuRule && created) await CrmRule.updateOne({ _id: fuRule._id }, { $inc: { runs: created } });
  }
  res.status(201).json({ created, skipped });
});

export const updateLead = wrap(async (req, res) => {
  const lead = await CrmLead.findOne({ _id: req.params.id, ...scope(req) });
  if (!lead) return res.status(404).json({ message: "Lead not found" });
  const b = req.body || {};
  const stages = await getStages();

  if (b.status && b.status !== lead.status) {
    lead.history.push(log("status", `Status changed: ${lead.status} to ${b.status}`, req.crm.name));
    const st = stages.find((s) => s.name === b.status);
    lead.status = b.status;
    if (st?.won) lead.convertedAt = new Date(); else lead.convertedAt = null;
    // status automation: moving to Interested schedules a follow-up
    const rule = await CrmRule.findOne({ kind: "status", enabled: true });
    if (rule && b.status === (rule.config?.whenStatus || "Interested")) {
      lead.followUps.push({ dueAt: new Date(Date.now() + 48 * 3600 * 1000), type: "Call", note: "Auto: close the deal", createdBy: "Automation" });
      lead.history.push(log("followup", `Follow-up auto-created (${rule.name})`));
      rule.runs += 1; await rule.save();
    }
  }
  if (b.assignedTo !== undefined && !isExec(req) && String(b.assignedTo || "") !== String(lead.assignedTo || "")) {
    const s = b.assignedTo ? await CrmStaff.findById(b.assignedTo) : null;
    lead.assignedTo = b.assignedTo || null;
    lead.history.push(log("assigned", s ? `Assigned to ${s.name}` : "Unassigned", req.crm.name));
  }
  for (const k of ["name", "mobile", "mobile2", "mobile3", "mobile4", "consultantName", "email", "course", "college", "branch", "city", "enquiry", "priority", "source"]) {
    if (b[k] !== undefined) lead[k] = b[k];
  }
  await lead.save();
  res.json(await lead.populate("assignedTo", "name email"));
});

export const deleteLead = wrap(async (req, res) => {
  const lead = await CrmLead.findOneAndDelete({ _id: req.params.id, ...scope(req) });
  if (!lead) return res.status(404).json({ message: "Lead not found" });
  await CrmTask.deleteMany({ lead: lead._id });
  res.json({ ok: true });
});

export const addNote = wrap(async (req, res) => {
  const lead = await CrmLead.findOne({ _id: req.params.id, ...scope(req) });
  if (!lead) return res.status(404).json({ message: "Lead not found" });
  const { type = "note", text } = req.body || {};
  if (!text?.trim()) return res.status(400).json({ message: "Text is required" });
  lead.history.push(log(type, text.trim(), req.crm.name));
  if (["call", "whatsapp", "email", "visit"].includes(type)) lead.lastContactedAt = new Date();
  await lead.save();
  res.status(201).json(lead);
});

export const addFollowUp = wrap(async (req, res) => {
  const lead = await CrmLead.findOne({ _id: req.params.id, ...scope(req) });
  if (!lead) return res.status(404).json({ message: "Lead not found" });
  const { dueAt, type, note } = req.body || {};
  if (!dueAt) return res.status(400).json({ message: "Date & time required" });
  lead.followUps.push({ dueAt: new Date(dueAt), type: type || "Call", note: note || "", createdBy: req.crm.name });
  lead.history.push(log("followup", `Follow-up scheduled (${type || "Call"}) for ${new Date(dueAt).toLocaleString("en-IN")}`, req.crm.name));
  await lead.save();
  res.status(201).json(lead);
});

export const completeFollowUp = wrap(async (req, res) => {
  const lead = await CrmLead.findOne({ _id: req.params.id, ...scope(req) });
  if (!lead) return res.status(404).json({ message: "Lead not found" });
  const f = lead.followUps.id(req.params.fid);
  if (!f) return res.status(404).json({ message: "Follow-up not found" });
  f.done = req.body?.done !== false; f.doneAt = f.done ? new Date() : null;
  if (f.done) { lead.lastContactedAt = new Date(); lead.history.push(log("followup", `Follow-up completed (${f.type})${req.body?.note ? ": " + req.body.note : ""}`, req.crm.name)); }
  await lead.save();
  res.json(lead);
});

// All follow-ups across leads (flat) — for the Follow-ups page
export const listFollowUps = wrap(async (req, res) => {
  const leads = await CrmLead.find({ ...scope(req), "followUps.0": { $exists: true } }).populate("assignedTo", "name");
  const out = [];
  for (const l of leads) for (const f of l.followUps) {
    out.push({ _id: f._id, leadId: l._id, leadName: l.name, mobile: l.mobile, status: l.status, owner: l.assignedTo?.name || "Unassigned",
      dueAt: f.dueAt, type: f.type, note: f.note, done: f.done, doneAt: f.doneAt, createdBy: f.createdBy });
  }
  out.sort((a, b) => new Date(a.dueAt) - new Date(b.dueAt));
  res.json(out);
});

// =========================== STAFF ===========================
export const listStaff = wrap(async (req, res) => {
  const staff = await CrmStaff.find().select("-password").sort({ createdAt: 1 });
  const stats = await CrmLead.aggregate([
    { $match: { assignedTo: { $ne: null } } },
    { $group: { _id: "$assignedTo", total: { $sum: 1 }, won: { $sum: { $cond: [{ $ne: ["$convertedAt", null] }, 1, 0] } },
      open: { $sum: { $cond: [{ $in: ["$status", ["Admitted", "Lost"]] }, 0, 1] } }, lastTouch: { $max: "$lastContactedAt" } } },
  ]);
  const m = Object.fromEntries(stats.map((s) => [String(s._id), s]));
  res.json(staff.map((s) => ({ ...s.toObject(), stats: m[String(s._id)] || { total: 0, won: 0, open: 0 } })));
});

export const createStaff = wrap(async (req, res) => {
  const { name, email, password, phone, branch, role } = req.body || {};
  if (!name || !email || !password) return res.status(400).json({ message: "Name, email & password required" });
  if (await CrmStaff.exists({ email: email.toLowerCase() })) return res.status(409).json({ message: "Email already exists" });
  const s = await CrmStaff.create({ name, email, phone, branch, role: role || "executive", password: await bcrypt.hash(password, 10) });
  res.status(201).json({ ...s.toObject(), password: undefined });
});

export const updateStaff = wrap(async (req, res) => {
  const b = req.body || {};
  const s = await CrmStaff.findById(req.params.id);
  if (!s) return res.status(404).json({ message: "Not found" });
  for (const k of ["name", "phone", "branch", "role", "active", "dailyCallTarget", "monthlyAdmissionTarget"]) if (b[k] !== undefined) s[k] = b[k];
  if (b.password) s.password = await bcrypt.hash(b.password, 10);
  await s.save();
  res.json({ ...s.toObject(), password: undefined });
});

// Activity log across all leads (staff monitoring) — filterable
export const activityFeed = wrap(async (req, res) => {
  const { by, type, q, limit } = req.query;
  const leads = await CrmLead.find(scope(req)).select("name history").sort({ updatedAt: -1 }).limit(400);
  let items = [];
  for (const l of leads) for (const h of l.history) items.push({ leadId: l._id, leadName: l.name, type: h.type, text: h.text, by: h.by, at: h.at });
  if (by) items = items.filter((i) => i.by === by);
  if (type) items = items.filter((i) => i.type === type);
  if (q) { const t = String(q).toLowerCase(); items = items.filter((i) => `${i.leadName} ${i.text} ${i.by}`.toLowerCase().includes(t)); }
  items.sort((a, b) => new Date(b.at) - new Date(a.at));
  res.json(items.slice(0, Math.min(Number(limit) || 80, 300)));
});

// =========================== TASKS ===========================
export const listTasks = wrap(async (req, res) => {
  const f = isExec(req) ? { assignedTo: req.crm.id } : {};
  res.json(await CrmTask.find(f).sort({ dueAt: 1 }).populate("assignedTo", "name").populate("lead", "name"));
});
export const createTask = wrap(async (req, res) => {
  const b = req.body || {};
  if (!b.title?.trim()) return res.status(400).json({ message: "Title required" });
  const t = await CrmTask.create({ ...b, assignedTo: isExec(req) ? req.crm.id : b.assignedTo || null });
  res.status(201).json(t);
});
export const updateTask = wrap(async (req, res) => {
  const f = { _id: req.params.id, ...(isExec(req) ? { assignedTo: req.crm.id } : {}) };
  const t = await CrmTask.findOneAndUpdate(f, req.body, { new: true });
  if (!t) return res.status(404).json({ message: "Not found" });
  res.json(t);
});
export const deleteTask = wrap(async (req, res) => {
  const f = { _id: req.params.id, ...(isExec(req) ? { assignedTo: req.crm.id } : {}) };
  await CrmTask.findOneAndDelete(f);
  res.json({ ok: true });
});

// =========================== RULES / SETTINGS ===========================
export const listRules = wrap(async (_req, res) => res.json(await CrmRule.find().sort({ createdAt: 1 })));
export const createRule = wrap(async (req, res) => res.status(201).json(await CrmRule.create(req.body)));
export const updateRule = wrap(async (req, res) => {
  const r = await CrmRule.findByIdAndUpdate(req.params.id, req.body, { new: true });
  if (!r) return res.status(404).json({ message: "Not found" });
  res.json(r);
});
export const deleteRule = wrap(async (req, res) => { await CrmRule.findByIdAndDelete(req.params.id); res.json({ ok: true }); });

export const getPipeline = wrap(async (_req, res) => res.json(await getStages()));
export const savePipeline = wrap(async (req, res) => {
  const stages = Array.isArray(req.body?.stages) ? req.body.stages.filter((s) => s?.name?.trim()) : [];
  if (stages.length < 2) return res.status(400).json({ message: "Keep at least 2 stages" });
  await CrmSetting.findOneAndUpdate({ key: "pipeline" }, { value: stages }, { upsert: true });
  res.json(stages);
});

// =========================== DASHBOARD & REPORTS ===========================
export const dashboard = wrap(async (req, res) => {
  const base = scope(req);
  const stages = await getStages();
  const now = new Date();
  const startToday = new Date(now); startToday.setHours(0, 0, 0, 0);
  const endToday = new Date(startToday.getTime() + 86400000);
  const since = new Date(startToday.getTime() - 13 * 86400000);

  const [total, byStatus, bySource, daily, leadsWithFu, newToday, won] = await Promise.all([
    CrmLead.countDocuments(base),
    CrmLead.aggregate([{ $match: base }, { $group: { _id: "$status", n: { $sum: 1 } } }]),
    CrmLead.aggregate([{ $match: base }, { $group: { _id: "$source", n: { $sum: 1 } } }, { $sort: { n: -1 } }]),
    CrmLead.aggregate([{ $match: { ...base, createdAt: { $gte: since } } },
      { $group: { _id: { $dateToString: { format: "%Y-%m-%d", date: "$createdAt", timezone: "Asia/Kolkata" } }, n: { $sum: 1 } } }]),
    CrmLead.find({ ...base, "followUps.done": false }).select("name followUps assignedTo status mobile").populate("assignedTo", "name"),
    CrmLead.countDocuments({ ...base, createdAt: { $gte: startToday } }),
    CrmLead.countDocuments({ ...base, convertedAt: { $ne: null } }),
  ]);

  let dueToday = 0, overdue = 0; const upcoming = [];
  for (const l of leadsWithFu) for (const f of l.followUps) {
    if (f.done) continue;
    const d = new Date(f.dueAt);
    if (d < startToday) overdue++; else if (d < endToday) dueToday++;
    upcoming.push({ _id: f._id, leadId: l._id, leadName: l.name, mobile: l.mobile, type: f.type, note: f.note, dueAt: f.dueAt, owner: l.assignedTo?.name || "Unassigned" });
  }
  upcoming.sort((a, b) => new Date(a.dueAt) - new Date(b.dueAt));

  const dmap = Object.fromEntries(daily.map((d) => [d._id, d.n]));
  const trend = [];
  for (let i = 13; i >= 0; i--) {
    const d = new Date(startToday.getTime() - i * 86400000);
    const key = new Date(d.getTime() + 5.5 * 3600000).toISOString().slice(0, 10);
    trend.push({ date: key, leads: dmap[key] || 0 });
  }
  const sm = Object.fromEntries(byStatus.map((s) => [s._id, s.n]));
  res.json({
    totals: { total, newToday, won, dueToday, overdue, conversion: total ? +((won / total) * 100).toFixed(1) : 0,
      open: stages.filter((s) => !s.won && !s.lost).reduce((a, s) => a + (sm[s.name] || 0), 0) },
    funnel: stages.map((s) => ({ name: s.name, color: s.color, count: sm[s.name] || 0 })),
    sources: bySource.map((s) => ({ name: s._id, value: s.n })),
    trend,
    upcoming: upcoming.slice(0, 8),
  });
});

export const reports = wrap(async (req, res) => {
  const base = scope(req);
  const [byStaff, byCollege, byBranch, bySource, byMonth] = await Promise.all([
    CrmLead.aggregate([{ $match: base }, { $group: { _id: "$assignedTo", total: { $sum: 1 }, won: { $sum: { $cond: [{ $ne: ["$convertedAt", null] }, 1, 0] } }, lost: { $sum: { $cond: [{ $eq: ["$status", "Lost"] }, 1, 0] } } } },
      { $lookup: { from: "crmstaffs", localField: "_id", foreignField: "_id", as: "s" } }, { $project: { name: { $ifNull: [{ $arrayElemAt: ["$s.name", 0] }, "Unassigned"] }, total: 1, won: 1, lost: 1 } }, { $sort: { total: -1 } }]),
    CrmLead.aggregate([{ $match: base }, { $group: { _id: { $ifNull: ["$college", ""] }, total: { $sum: 1 }, won: { $sum: { $cond: [{ $ne: ["$convertedAt", null] }, 1, 0] } } } }, { $sort: { total: -1 } }]),
    CrmLead.aggregate([{ $match: base }, { $group: { _id: { $ifNull: ["$branch", ""] }, total: { $sum: 1 }, won: { $sum: { $cond: [{ $ne: ["$convertedAt", null] }, 1, 0] } } } }, { $sort: { total: -1 } }]),
    CrmLead.aggregate([{ $match: base }, { $group: { _id: "$source", total: { $sum: 1 }, won: { $sum: { $cond: [{ $ne: ["$convertedAt", null] }, 1, 0] } } } }, { $sort: { total: -1 } }]),
    CrmLead.aggregate([{ $match: base }, { $group: { _id: { $dateToString: { format: "%Y-%m", date: "$createdAt" } }, total: { $sum: 1 }, won: { $sum: { $cond: [{ $ne: ["$convertedAt", null] }, 1, 0] } } } }, { $sort: { _id: 1 } }]),
  ]);
  const fix = (a) => a.map((r) => ({ name: r.name || r._id || "—", total: r.total, won: r.won || 0, lost: r.lost, rate: r.total ? +(((r.won || 0) / r.total) * 100).toFixed(1) : 0 }));
  res.json({ byStaff: fix(byStaff), byCollege: fix(byCollege), byBranch: fix(byBranch), bySource: fix(bySource), byMonth: fix(byMonth) });
});

// =========================== QR ===========================
export const qr = wrap(async (req, res) => {
  const url = String(req.query.url || "");
  if (!/^https?:\/\//i.test(url)) return res.status(400).json({ message: "Valid url required" });
  const dataUrl = await QRCode.toDataURL(url, { width: 640, margin: 2, errorCorrectionLevel: "H", color: { dark: "#1E1938", light: "#FFFFFF" } });
  res.json({ dataUrl });
});

// =========================== LIVE / PRESENCE ===========================
const TOUCH = ["call", "whatsapp", "email", "visit"];
const startOfDay = (d = new Date()) => { const x = new Date(d); x.setHours(0, 0, 0, 0); return x; };
const presenceOf = (t) => {
  if (!t) return "offline";
  const m = (Date.now() - new Date(t)) / 60000;
  return m <= 3 ? "online" : m <= 30 ? "away" : "offline";
};

export const live = wrap(async (req, res) => {
  const sod = startOfDay();
  const som = new Date(sod.getFullYear(), sod.getMonth(), 1);
  const staff = await CrmStaff.find({ role: "executive", active: true }).select("-password");
  const feedLeads = await CrmLead.find(scope(req)).select("name history assignedTo").sort({ updatedAt: -1 }).limit(120);
  const allLeads = isExec(req) ? await CrmLead.find({}).select("name history").sort({ updatedAt: -1 }).limit(250) : feedLeads;

  const feed = [];
  for (const l of feedLeads) for (const h of l.history) feed.push({ id: String(h._id), leadId: l._id, leadName: l.name, type: h.type, text: h.text, by: h.by, at: h.at });
  feed.sort((a, b) => new Date(b.at) - new Date(a.at));

  const won = await CrmLead.aggregate([{ $match: { convertedAt: { $gte: som }, assignedTo: { $ne: null } } }, { $group: { _id: "$assignedTo", n: { $sum: 1 } } }]);
  const wonMap = Object.fromEntries(won.map((w) => [String(w._id), w.n]));

  const out = staff.map((s) => {
    const today = { calls: 0, chats: 0, emails: 0, visits: 0, status: 0, notes: 0, followups: 0 };
    let last = null;
    for (const l of allLeads) for (const h of l.history) {
      if (h.by !== s.name) continue;
      if (!last || new Date(h.at) > new Date(last.at)) last = { type: h.type, text: h.text, leadName: l.name, leadId: l._id, at: h.at };
      if (new Date(h.at) < sod) continue;
      if (h.type === "call") today.calls++; else if (h.type === "whatsapp") today.chats++; else if (h.type === "email") today.emails++;
      else if (h.type === "visit") today.visits++; else if (h.type === "status") today.status++; else if (h.type === "note") today.notes++;
      else if (h.type === "followup" && /completed/i.test(h.text)) today.followups++;
    }
    today.touches = today.calls + today.chats + today.emails + today.visits;
    return {
      _id: s._id, name: s.name, branch: s.branch, presence: presenceOf(s.lastSeenAt), lastSeenAt: s.lastSeenAt,
      target: s.dailyCallTarget, monthTarget: s.monthlyAdmissionTarget, monthWon: wonMap[String(s._id)] || 0, today, last,
    };
  });
  res.json({ now: new Date(), staff: out, feed: feed.slice(0, 30) });
});

// ---- Demo simulation: creates ONE realistic staff action (admin only, opt-in from the dashboard) ----
const SIM = {
  call: ["Spoke to parent, discussed fee structure and scholarship options.", "Called back, lead asked for the hostel details.", "Intro call done — interested in the campus visit.", "No answer, will retry in the evening."],
  whatsapp: ["Shared the admission brochure on WhatsApp.", "Sent the fee structure PDF and campus location.", "Replied to a query about placement records."],
  visit: ["Lead visited the campus — met the HOD and toured labs."],
  email: ["Emailed the scholarship eligibility details."],
};
const SIM_NAMES = ["Rahul Menon", "Aishwarya R", "Kiran Babu", "Nandhini S", "Vignesh Raj", "Sathya Priya", "Arun Kumar V", "Harini K", "Pranav Shetty", "Meenakshi T"];
const pick = (a) => a[Math.floor(Math.random() * a.length)];

export const simulate = wrap(async (req, res) => {
  const execs = await CrmStaff.find({ role: "executive", active: true });
  if (!execs.length) return res.status(400).json({ message: "No active executives" });
  const s = pick(execs);
  await CrmStaff.updateOne({ _id: s._id }, { lastSeenAt: new Date() });
  const stages = await getStages();
  const roll = Math.random();

  if (roll < 0.15) {
    const lead = new CrmLead({ name: pick(SIM_NAMES), mobile: "9" + String(Math.floor(100000000 + Math.random() * 899999999)), course: pick(["B.E / B.Tech", "Diploma", "MBA"]),
      college: "R06 Aerotech Engineering College", city: pick(["Chennai", "Coimbatore", "Madurai"]), source: "QR Code", status: stages[0].name,
      history: [log("created", "Lead captured automatically via QR Code", "Enquiry Form")] });
    await applyAutomation(lead); await lead.save();
    return res.json({ ok: true, kind: "new", text: `New QR lead: ${lead.name}` });
  }
  const leads = await CrmLead.find({ assignedTo: s._id, status: { $nin: ["Admitted", "Lost"] } }).limit(40);
  if (!leads.length) return res.json({ ok: true, kind: "idle" });
  const lead = pick(leads);

  if (roll < 0.30) {
    const idx = stages.findIndex((x) => x.name === lead.status);
    const next = stages[idx + 1];
    if (next && !next.lost) {
      lead.history.push(log("status", `Status changed: ${lead.status} to ${next.name}`, s.name));
      lead.status = next.name;
      if (next.won) lead.convertedAt = new Date();
      await lead.save();
      return res.json({ ok: true, kind: "status", text: `${s.name} moved ${lead.name} to ${next.name}` });
    }
  }
  if (roll < 0.42) {
    const f = lead.followUps.find((x) => !x.done);
    if (f) {
      f.done = true; f.doneAt = new Date(); lead.lastContactedAt = new Date();
      lead.history.push(log("followup", `Follow-up completed (${f.type})`, s.name));
      await lead.save();
      return res.json({ ok: true, kind: "followup", text: `${s.name} completed a follow-up with ${lead.name}` });
    }
  }
  const type = roll < 0.72 ? "call" : roll < 0.9 ? "whatsapp" : roll < 0.96 ? "email" : "visit";
  lead.history.push(log(type, pick(SIM[type]), s.name));
  lead.lastContactedAt = new Date();
  if (lead.status === stages[0].name && type === "call") { lead.history.push(log("status", `Status changed: ${lead.status} to ${stages[1].name}`, s.name)); lead.status = stages[1].name; }
  await lead.save();
  res.json({ ok: true, kind: type, text: `${s.name} logged a ${type} with ${lead.name}` });
});

// =========================== ALERTS ===========================
export const alerts = wrap(async (req, res) => {
  const base = scope(req); const sod = startOfDay(); const out = [];
  const open = await CrmLead.find({ ...base, status: { $nin: ["Admitted", "Lost"] } }).populate("assignedTo", "name");
  for (const l of open) {
    for (const f of l.followUps) if (!f.done && new Date(f.dueAt) < sod)
      out.push({ id: `fu-${f._id}`, kind: "overdue", severity: "high", title: "Overdue follow-up", text: `${f.type} with ${l.name} was due ${new Date(f.dueAt).toLocaleDateString("en-IN", { day: "2-digit", month: "short" })}`, leadId: l._id, at: f.dueAt });
    if (l.priority === "Hot" && (!l.lastContactedAt || Date.now() - new Date(l.lastContactedAt) > 86400000))
      out.push({ id: `hot-${l._id}`, kind: "hot", severity: "high", title: "Hot lead waiting", text: `${l.name} has not been contacted in 24h+`, leadId: l._id, at: l.updatedAt });
    if (!isExec(req) && !l.assignedTo)
      out.push({ id: `un-${l._id}`, kind: "unassigned", severity: "medium", title: "Unassigned lead", text: `${l.name} (${l.source}) needs an owner`, leadId: l._id, at: l.createdAt });
  }
  const fresh = await CrmLead.find({ ...base, createdAt: { $gte: new Date(Date.now() - 86400000) } }).sort({ createdAt: -1 }).limit(6);
  for (const l of fresh) out.push({ id: `new-${l._id}`, kind: "new", severity: "info", title: "New lead captured", text: `${l.name} via ${l.source}`, leadId: l._id, at: l.createdAt });
  const tf = isExec(req) ? { assignedTo: req.crm.id } : {};
  const tasks = await CrmTask.find({ ...tf, status: { $ne: "Done" }, dueAt: { $lt: sod } }).limit(6);
  for (const t of tasks) out.push({ id: `tk-${t._id}`, kind: "task", severity: "medium", title: "Task overdue", text: t.title, leadId: null, at: t.dueAt });
  const rank = { high: 0, medium: 1, info: 2 };
  out.sort((a, b) => rank[a.severity] - rank[b.severity] || new Date(b.at) - new Date(a.at));
  res.json(out.slice(0, 40));
});

// =========================== PROFILE ===========================
export const changePassword = wrap(async (req, res) => {
  if (!req.crm.staff) return res.status(400).json({ message: "Master accounts change password in the LMS profile" });
  const { current, next } = req.body || {};
  if (!next || next.length < 6) return res.status(400).json({ message: "New password must be at least 6 characters" });
  const s = await CrmStaff.findById(req.crm.id);
  if (!(await bcrypt.compare(current || "", s.password))) return res.status(400).json({ message: "Current password is incorrect" });
  s.password = await bcrypt.hash(next, 10); await s.save();
  res.json({ ok: true });
});

// =========================== DASHBOARD EXTRAS ===========================
export const dashboardPlus = wrap(async (req, res) => {
  const base = scope(req); const sod = startOfDay(); const som = new Date(sod.getFullYear(), sod.getMonth(), 1);
  const ystart = new Date(sod.getTime() - 86400000); const since = new Date(sod.getTime() - 13 * 86400000);
  const nameMatch = isExec(req) ? { "history.by": req.crm.name } : {};
  const [yNew, tNew, hot, wonDaily, hourly, touchesToday, monthWon, execs, unassigned] = await Promise.all([
    CrmLead.countDocuments({ ...base, createdAt: { $gte: ystart, $lt: sod } }),
    CrmLead.countDocuments({ ...base, createdAt: { $gte: sod } }),
    CrmLead.find({ ...base, priority: "Hot", status: { $nin: ["Admitted", "Lost"] } }).sort({ updatedAt: -1 }).limit(5).populate("assignedTo", "name"),
    CrmLead.aggregate([{ $match: { ...base, convertedAt: { $gte: since } } }, { $group: { _id: { $dateToString: { format: "%Y-%m-%d", date: "$convertedAt", timezone: "Asia/Kolkata" } }, n: { $sum: 1 } } }]),
    CrmLead.aggregate([{ $match: base }, { $unwind: "$history" }, { $match: { "history.at": { $gte: sod }, ...(isExec(req) ? { "history.by": req.crm.name } : {}) } },
      { $group: { _id: { $hour: { date: "$history.at", timezone: "Asia/Kolkata" } }, n: { $sum: 1 } } }]),
    CrmLead.aggregate([{ $match: isExec(req) ? base : {} }, { $unwind: "$history" }, { $match: { "history.at": { $gte: sod }, "history.type": { $in: TOUCH }, ...(isExec(req) ? { "history.by": req.crm.name } : {}) } }, { $count: "n" }]),
    CrmLead.countDocuments({ ...base, convertedAt: { $gte: som } }),
    CrmStaff.find({ role: "executive", active: true }).select("dailyCallTarget monthlyAdmissionTarget"),
    isExec(req) ? 0 : CrmLead.countDocuments({ assignedTo: null, status: { $nin: ["Admitted", "Lost"] } }),
  ]);
  const dm = Object.fromEntries(wonDaily.map((d) => [d._id, d.n]));
  const wonTrend = [];
  for (let i = 13; i >= 0; i--) { const d = new Date(sod.getTime() - i * 86400000); wonTrend.push(dm[new Date(d.getTime() + 5.5 * 3600000).toISOString().slice(0, 10)] || 0); }
  const hm = Object.fromEntries(hourly.map((h) => [h._id, h.n]));
  const hours = Array.from({ length: 24 }, (_, h) => ({ hour: h, n: hm[h] || 0 }));
  const callTarget = isExec(req) ? req.crm.staff?.dailyCallTarget ?? 15 : execs.reduce((a, e) => a + (e.dailyCallTarget || 0), 0);
  const admTarget = isExec(req) ? req.crm.staff?.monthlyAdmissionTarget ?? 5 : execs.reduce((a, e) => a + (e.monthlyAdmissionTarget || 0), 0);
  res.json({
    newToday: tNew, newYesterday: yNew, wonTrend, hours, unassigned,
    hotLeads: hot.map((l) => ({ _id: l._id, name: l.name, course: l.course, status: l.status, mobile: l.mobile, owner: l.assignedTo?.name || "Unassigned", lastContactedAt: l.lastContactedAt })),
    goals: { calls: { done: touchesToday[0]?.n || 0, target: callTarget }, admissions: { done: monthWon, target: admTarget } },
  });
});

// =========================== REVEAL / DIAL (mobile) ===========================
// The ONLY place a raw lead number leaves the server for an executive. It is fetched at the moment of
// the call / WhatsApp tap, never stored by the app, rate limited and written to the lead's history.
const SLOT_FIELD = ["mobile", "mobile2", "mobile3", "mobile4"];
const hits = new Map(); // staffId -> [timestamps]  (per server instance)
const PER_HOUR = Number(process.env.CRM_REVEAL_PER_HOUR || 60);

export const revealNumber = wrap(async (req, res) => {
  const lead = await CrmLead.findOne({ _id: req.params.id, ...scope(req) });
  if (!lead) return res.status(404).json({ message: "Lead not found" });
  const slot = Math.min(4, Math.max(1, Number(req.body?.slot) || 1));
  const channel = req.body?.channel === "whatsapp" ? "whatsapp" : "call";
  const number = ph10(lead[SLOT_FIELD[slot - 1]]);
  if (number.length !== 10) return res.status(404).json({ message: "No number saved in this slot" });

  if (isExec(req)) {
    const key = String(req.crm.id), now = Date.now();
    const recent = (hits.get(key) || []).filter((t) => now - t < 3600 * 1000);
    if (recent.length >= PER_HOUR) return res.status(429).json({ message: "Dial limit reached for this hour. Try again later or ask your admin." });
    recent.push(now); hits.set(key, recent);
  }
  lead.history.push(log(channel, channel === "call" ? "Call started from the CRM app" : "WhatsApp chat opened from the CRM app", req.crm.name));
  lead.lastContactedAt = new Date();
  await lead.save();
  res.set("Cache-Control", "no-store");
  res.json({ number: `+91${number}`, leadName: lead.name, channel });
});
