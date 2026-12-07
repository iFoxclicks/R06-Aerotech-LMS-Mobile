import mongoose from "mongoose";
import College from "../models/collegeModel.js";
import Teacher from "../models/teacherModel.js";
import Student from "../models/studentModel.js";
import Director from "../models/directorModel.js";
import TeacherAttendance from "../models/teacherAttendanceModel.js";
import StudentAttendance from "../models/studentAttendanceModel.js";

/* ------------------------------------------------------------------ */
/*  Master attendance reports                                          */
/*                                                                     */
/*  GET /api/master-dashboard/attendance-report                        */
/*      ?kind=teacher|student|director                                 */
/*      &window=hourly|today|weekly|monthly|quarterly|annual|custom    */
/*      &date=YYYY-MM-DD   (anchor day; defaults to today)             */
/*      &from=&to=         (custom only)                               */
/*      &period=<label>    (hourly only; empty = every period)         */
/*      &collegeId=&branchId=&departmentId=&q=                         */
/*      &ids=a,b,c         (selection export; ignores the filters)     */
/*      &page=&limit=      or  &all=1  (exports)                       */
/*      &sort=name|pct_asc|pct_desc|absent                             */
/*                                                                     */
/*  GET /api/master-dashboard/attendance-report/person/:kind/:id?year= */
/*                                                                     */
/*  Everything is computed here, so the screen, the Excel file and the */
/*  PDF are always built from the same filtered set of records.        */
/* ------------------------------------------------------------------ */

const DAY_MS = 86400000;
const MAX_EXPORT_ROWS = 20000;
const MONTH_NAMES = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
const SHORT_MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

const idStr = (v) => (v ? String(v) : "");
const isYmd = (s) => typeof s === "string" && /^\d{4}-\d{2}-\d{2}$/.test(s) && !Number.isNaN(Date.parse(`${s}T00:00:00.000Z`));
const toUtc = (s) => new Date(`${s}T00:00:00.000Z`);
const ymd = (d) => d.toISOString().slice(0, 10);
const addDays = (s, n) => ymd(new Date(toUtc(s).getTime() + n * DAY_MS));
const lastOfMonth = (y, m) => ymd(new Date(Date.UTC(y, m, 0))); // m is 1-12
const fmtShort = (s) => { const d = toUtc(s); return `${d.getUTCDate()} ${SHORT_MONTHS[d.getUTCMonth()]}`; };
const fmtLong = (s) => { const d = toUtc(s); return `${d.getUTCDate()} ${SHORT_MONTHS[d.getUTCMonth()]} ${d.getUTCFullYear()}`; };

// The business runs on IST, so "today" is the IST calendar day.
const nowIst = () => new Date(Date.now() + 19800000);
const istToday = () => ymd(nowIst());
const istMinutes = () => nowIst().getUTCHours() * 60 + nowIst().getUTCMinutes();

const SKIP_DAYS = ["Week Off", "Holiday"];
const ATTENDED = ["Present", "Punched In", "Late", "Half Day"];
const ABSENT_P = ["Absent", "Missed Punch"];
const NOT_YET = ["Upcoming", "Not Marked"];

function dayCredit(s) {
  if (s === "Present" || s === "Paid Leave") return 1;
  if (s === "Half Day" || s === "Paid Half Day Leave") return 0.5;
  return 0;
}

/* ---------------- date windows ---------------- */

function resolveRange(win, anchor, from, to, today) {
  const a = isYmd(anchor) ? anchor : today;
  const d = toUtc(a);
  const y = d.getUTCFullYear();
  const m = d.getUTCMonth() + 1;
  if (win === "hourly" || win === "today") return { from: a, to: a, anchor: a, label: fmtLong(a) };
  if (win === "weekly") {
    const dow = (d.getUTCDay() + 6) % 7; // Monday first
    const s = addDays(a, -dow);
    const e = addDays(s, 6);
    return { from: s, to: e, anchor: a, label: `${fmtShort(s)} - ${fmtLong(e)}` };
  }
  if (win === "monthly") return { from: `${y}-${String(m).padStart(2, "0")}-01`, to: lastOfMonth(y, m), anchor: a, label: `${MONTH_NAMES[m - 1]} ${y}` };
  if (win === "quarterly") {
    const q = Math.floor((m - 1) / 3);
    const sm = q * 3 + 1;
    return { from: `${y}-${String(sm).padStart(2, "0")}-01`, to: lastOfMonth(y, sm + 2), anchor: a, label: `Q${q + 1} ${y} (${SHORT_MONTHS[sm - 1]} - ${SHORT_MONTHS[sm + 1]})` };
  }
  if (win === "annual") return { from: `${y}-01-01`, to: `${y}-12-31`, anchor: a, label: String(y) };
  // custom
  let f = isYmd(from) ? from : addDays(today, -6);
  let t = isYmd(to) ? to : today;
  if (f > t) [f, t] = [t, f];
  if ((toUtc(t) - toUtc(f)) / DAY_MS > 400) f = addDays(t, -400);
  return { from: f, to: t, anchor: a, label: `${fmtShort(f)} - ${fmtLong(t)}` };
}

/* ---------------- org names ---------------- */

async function loadTree() {
  const colleges = await College.find()
    .select("name branches._id branches.label branches.departments._id branches.departments.name branches.departments.batches._id branches.departments.batches.label branches.departments.batches.sections._id branches.departments.batches.sections.label")
    .lean();
  const college = new Map(), branch = new Map(), dept = new Map(), batch = new Map(), section = new Map();
  for (const c of colleges) {
    college.set(idStr(c._id), c.name);
    for (const b of c.branches || []) {
      branch.set(idStr(b._id), b.label);
      for (const d of b.departments || []) {
        dept.set(idStr(d._id), d.name);
        for (const bt of d.batches || []) {
          batch.set(idStr(bt._id), bt.label);
          for (const s of bt.sections || []) section.set(idStr(s._id), s.label);
        }
      }
    }
  }
  return { college, branch, dept, batch, section };
}

/* ---------------- people ---------------- */

const objIds = (list) => list.filter((x) => mongoose.isValidObjectId(x)).map((x) => new mongoose.Types.ObjectId(x));

async function loadPeople(kind, query, tree) {
  const ids = (query.ids || "").split(",").map((s) => s.trim()).filter(Boolean);
  const byIds = ids.length > 0;
  const f = {};
  if (byIds) f._id = { $in: objIds(ids) };
  else {
    if (query.collegeId && mongoose.isValidObjectId(query.collegeId)) f.collegeId = query.collegeId;
    if (query.branchId && mongoose.isValidObjectId(query.branchId)) f.branchId = query.branchId;
  }

  let people = [];
  if (kind === "teacher") {
    if (!byIds && query.departmentId && mongoose.isValidObjectId(query.departmentId)) f.departmentIds = query.departmentId;
    const rows = await Teacher.find(f).select("userId collegeId branchId departmentIds employeeId designation qualification status personal.staffProfile").populate("userId", "name").lean();
    people = rows.map((t) => ({
      id: idStr(t._id), name: t.userId?.name || "Teacher", code: t.employeeId || "",
      college: tree.college.get(idStr(t.collegeId)) || "", branch: tree.branch.get(idStr(t.branchId)) || "",
      department: (t.departmentIds || []).map((d) => tree.dept.get(idStr(d))).filter(Boolean).join(" / "),
      extra: t.designation || "", status: t.status || "Active", photo: t.personal?.staffProfile || null,
      c: idStr(t.collegeId), br: idStr(t.branchId),
    }));
  } else if (kind === "student") {
    if (!byIds && query.departmentId && mongoose.isValidObjectId(query.departmentId)) f.departmentId = query.departmentId;
    const rows = await Student.find(f).select("userId collegeId branchId departmentId batchId sectionId roll currentYearNumber status").populate("userId", "name").lean();
    people = rows.map((s) => ({
      id: idStr(s._id), name: s.userId?.name || "Student", code: s.roll || "",
      college: tree.college.get(idStr(s.collegeId)) || "", branch: tree.branch.get(idStr(s.branchId)) || "",
      department: tree.dept.get(idStr(s.departmentId)) || "",
      extra: [tree.batch.get(idStr(s.batchId)), tree.section.get(idStr(s.sectionId)), s.currentYearNumber ? `Year ${s.currentYearNumber}` : null].filter(Boolean).join(" · "),
      status: s.status || "Active", photo: null, c: idStr(s.collegeId), br: idStr(s.branchId),
      d: idStr(s.departmentId), b: idStr(s.batchId),
    }));
  } else {
    const df = byIds ? f : {};
    if (!byIds && query.collegeId && mongoose.isValidObjectId(query.collegeId)) df.collegeIds = query.collegeId;
    const rows = await Director.find(df).select("userId collegeIds").populate("userId", "name").lean();
    people = rows.map((d) => ({
      id: idStr(d._id), name: d.userId?.name || "Director", code: "",
      college: (d.collegeIds || []).map((c) => tree.college.get(idStr(c))).filter(Boolean).join(", "), branch: "", department: "",
      extra: "Director", status: "Active", photo: null, c: idStr((d.collegeIds || [])[0]), br: "",
    }));
  }

  if (!byIds && query.q && String(query.q).trim()) {
    const q = String(query.q).trim().toLowerCase();
    people = people.filter((p) => p.name.toLowerCase().includes(q) || p.code.toLowerCase().includes(q));
  }
  return people;
}

/* ---------------- attendance days ---------------- */

const CFG = {
  teacher: { Model: TeacherAttendance, idField: "teacherId", subjectField: "subject" },
  student: { Model: StudentAttendance, idField: "studentId", subjectField: "subjectName" },
};

async function fetchDays(kind, ids, from, to, mode) {
  const cfg = CFG[kind];
  if (!cfg || !ids.length) return [];
  const gte = toUtc(from);
  const lte = toUtc(to);
  const d = "$years.months.days";
  const periods = { $ifNull: [`${d}.periods`, []] };
  const stages = [
    { $match: { [cfg.idField]: { $in: objIds(ids) } } },
    { $unwind: "$years" },
    { $match: { "years.year": { $gte: gte.getUTCFullYear(), $lte: lte.getUTCFullYear() } } },
    { $unwind: "$years.months" },
    { $unwind: "$years.months.days" },
    { $match: { "years.months.days.date": { $gte: gte, $lte: lte } } },
  ];
  if (mode === "summary") {
    stages.push({
      $project: {
        _id: 0, id: `$${cfg.idField}`, date: `${d}.date`, s: `${d}.dayStatus`,
        np: { $size: periods },
        na: { $size: { $filter: { input: periods, as: "p", cond: { $in: [{ $ifNull: ["$$p.override.status", "$$p.status"] }, ATTENDED] } } } },
        late: { $size: { $filter: { input: periods, as: "p", cond: { $or: [{ $eq: [{ $ifNull: ["$$p.override.status", "$$p.status"] }, "Late"] }, { $gt: [{ $ifNull: ["$$p.minutesLate", 0] }, 0] }] } } } },
      },
    });
  } else if (mode === "status") {
    stages.push({ $project: { _id: 0, id: `$${cfg.idField}`, date: `${d}.date`, s: `${d}.dayStatus` } });
  } else {
    stages.push({
      $project: {
        _id: 0, id: `$${cfg.idField}`, date: `${d}.date`, s: `${d}.dayStatus`, rm: `${d}.remarks`, dpi: `${d}.dayPunchIn.time`,
        periods: {
          $map: {
            input: periods, as: "p",
            in: {
              p: "$$p.period", sub: `$$p.${cfg.subjectField}`, st: { $ifNull: ["$$p.override.status", "$$p.status"] },
              late: "$$p.minutesLate", room: "$$p.room", by: "$$p.markedByName",
              t: { $ifNull: ["$$p.punchIn.time", "$$p.markedAt"] }, sp: "$$p.isSpecialClass", sb: "$$p.isSubstitute", rm: "$$p.remarks",
            },
          },
        },
      },
    });
  }
  return cfg.Model.aggregate(stages).allowDiskUse(true);
}

/* ---------------- range summary per person ---------------- */

function summarise(days, today) {
  const out = { workingDays: 0, present: 0, half: 0, leave: 0, absent: 0, late: 0, periodsTotal: 0, periodsAttended: 0 };
  let credit = 0;
  for (const dd of days) {
    const date = ymd(new Date(dd.date));
    if (date > today) continue;
    out.periodsTotal += dd.np || 0;
    out.periodsAttended += dd.na || 0;
    out.late += dd.late || 0;
    if (SKIP_DAYS.includes(dd.s)) continue;
    out.workingDays += 1;
    credit += dayCredit(dd.s);
    if (dd.s === "Present") out.present += 1;
    else if (dd.s === "Half Day" || dd.s === "Paid Half Day Leave") out.half += 1;
    else if (dd.s === "Paid Leave" || dd.s === "Unpaid Leave") out.leave += 1;
    else out.absent += 1;
  }
  out.pct = out.workingDays ? Math.round((credit / out.workingDays) * 1000) / 10 : null;
  return out;
}

const parseStartMin = (label) => {
  const m = String(label || "").match(/(\d{1,2})[:.](\d{2})\s*(am|pm)?/i);
  if (!m) return null;
  let h = parseInt(m[1], 10) % 12;
  const ap = (m[3] || "").toLowerCase();
  if (ap === "pm") h += 12;
  else if (!ap && parseInt(m[1], 10) >= 12) h = parseInt(m[1], 10);
  return h * 60 + parseInt(m[2], 10);
};

const sorter = (sort) => ({
  name: (a, b) => a.name.localeCompare(b.name),
  pct_asc: (a, b) => (a.pct ?? 101) - (b.pct ?? 101) || a.name.localeCompare(b.name),
  pct_desc: (a, b) => (b.pct ?? -1) - (a.pct ?? -1) || a.name.localeCompare(b.name),
  absent: (a, b) => (b.absent ?? -1) - (a.absent ?? -1) || a.name.localeCompare(b.name),
}[sort] || ((a, b) => a.name.localeCompare(b.name)));

const publicPerson = (p) => ({ id: p.id, name: p.name, code: p.code, college: p.college, branch: p.branch, department: p.department, extra: p.extra, status: p.status, photo: p.photo });

/* ---------------- handler: list ---------------- */

export const getMasterAttendanceReport = async (req, res) => {
  try {
    const kind = ["teacher", "student", "director"].includes(req.query.kind) ? req.query.kind : "teacher";
    const win = ["hourly", "today", "weekly", "monthly", "quarterly", "annual", "custom"].includes(req.query.window) ? req.query.window : "today";
    const today = istToday();
    const range = resolveRange(win, req.query.date, req.query.from, req.query.to, today);
    const exportAll = req.query.all === "1";
    const limit = exportAll ? MAX_EXPORT_ROWS : Math.min(100, Math.max(1, parseInt(req.query.limit, 10) || 10));
    const page = Math.max(1, parseInt(req.query.page, 10) || 1);

    const tree = await loadTree();
    const people = await loadPeople(kind, req.query, tree);
    const base = { kind, window: win, range, today, tracked: kind !== "director" };

    /* directors: no attendance is stored for them yet, so return the roster */
    if (kind === "director") {
      const rows = people.sort(sorter("name")).map((p) => ({ ...publicPerson(p), pct: null, workingDays: null, present: null, half: null, leave: null, absent: null, late: null, todayStatus: null }));
      return res.status(200).json({ ...base, total: rows.length, page, limit, summary: { people: rows.length, avgPct: null }, rows: exportAll ? rows : rows.slice((page - 1) * limit, page * limit), periods: [], suggestedPeriod: "" });
    }

    const ids = people.map((p) => p.id);

    /* ---------- hourly: one date, one period (or all periods) ---------- */
    if (win === "hourly") {
      const days = await fetchDays(kind, ids, range.from, range.to, "periods");
      const pmap = new Map(people.map((p) => [p.id, p]));
      const all = [];
      const opts = new Map();
      for (const dd of days) {
        const p = pmap.get(idStr(dd.id));
        if (!p) continue;
        for (const per of dd.periods || []) {
          const label = per.p || "Period";
          const o = opts.get(label) || { label, count: 0, startMin: parseStartMin(label) };
          o.count += 1;
          opts.set(label, o);
          all.push({ p, per, label });
        }
      }
      const options = [...opts.values()].sort((a, b) => (a.startMin ?? 9999) - (b.startMin ?? 9999) || a.label.localeCompare(b.label, undefined, { numeric: true }));
      let suggested = options[0]?.label || "";
      if (range.from === today) {
        const now = istMinutes();
        const started = options.filter((o) => o.startMin != null && o.startMin <= now);
        if (started.length) suggested = started[started.length - 1].label;
      }
      const rawPeriod = req.query.period;
      const wanted = rawPeriod === undefined ? suggested : rawPeriod === "__all__" ? "" : String(rawPeriod);
      const picked = wanted ? all.filter((r) => r.label === wanted) : all;
      let rows = picked.map(({ p, per, label }) => ({
        ...publicPerson(p), period: label, subject: per.sub || "", status: per.st || "Upcoming", room: per.room || "",
        markedBy: per.by || "", time: per.t || null, late: per.late || 0, special: !!per.sp, substitute: !!per.sb,
      }));
      const count = (fn) => rows.filter(fn).length;
      const marked = rows.filter((r) => !NOT_YET.includes(r.status));
      const attended = count((r) => ATTENDED.includes(r.status));
      const summary = {
        people: new Set(rows.map((r) => r.id)).size, rows: rows.length, attended, late: count((r) => r.status === "Late" || r.late > 0),
        absent: count((r) => ABSENT_P.includes(r.status)), notMarked: count((r) => NOT_YET.includes(r.status)),
        other: rows.length - attended - count((r) => ABSENT_P.includes(r.status)) - count((r) => NOT_YET.includes(r.status)),
        avgPct: marked.length ? Math.round((attended / marked.length) * 1000) / 10 : null,
      };
      const order = req.query.sort === "pct_asc" ? (a, b) => ABSENT_P.includes(b.status) - ABSENT_P.includes(a.status) : (a, b) => a.name.localeCompare(b.name) || a.period.localeCompare(b.period, undefined, { numeric: true });
      rows = rows.sort(order);
      const total = rows.length;
      return res.status(200).json({ ...base, period: wanted, periods: options.map(({ label, count: c }) => ({ label, count: c })), suggestedPeriod: suggested, unscheduled: Math.max(0, people.length - summary.people), total, page, limit, summary, rows: exportAll ? rows : rows.slice((page - 1) * limit, page * limit) });
    }

    /* ---------- every other window: per-person roll-up ---------- */
    const [days, todayDays] = await Promise.all([
      fetchDays(kind, ids, range.from, range.to, "summary"),
      fetchDays(kind, ids, today, today, "status"),
    ]);
    const byPerson = new Map();
    for (const dd of days) { const k = idStr(dd.id); (byPerson.get(k) || byPerson.set(k, []).get(k)).push(dd); }
    const todayMap = new Map(todayDays.map((d) => [idStr(d.id), d.s]));

    let rows = people.map((p) => ({ ...publicPerson(p), ...summarise(byPerson.get(p.id) || [], today), todayStatus: todayMap.get(p.id) || null }));
    rows = rows.sort(sorter(req.query.sort));

    const scored = rows.filter((r) => r.pct != null);
    const summary = {
      people: rows.length,
      avgPct: scored.length ? Math.round((scored.reduce((a, r) => a + r.pct, 0) / scored.length) * 10) / 10 : null,
      excellent: scored.filter((r) => r.pct >= 95).length,
      good: scored.filter((r) => r.pct >= 85 && r.pct < 95).length,
      fair: scored.filter((r) => r.pct >= 75 && r.pct < 85).length,
      low: scored.filter((r) => r.pct < 75).length,
      noData: rows.length - scored.length,
      absentToday: rows.filter((r) => r.todayStatus === "Absent").length,
      presentToday: rows.filter((r) => r.todayStatus === "Present" || r.todayStatus === "Half Day").length,
      lateTotal: rows.reduce((a, r) => a + (r.late || 0), 0),
    };
    return res.status(200).json({ ...base, total: rows.length, page, limit, summary, periods: [], suggestedPeriod: "", rows: exportAll ? rows : rows.slice((page - 1) * limit, page * limit) });
  } catch (err) {
    console.error("MASTER ATTENDANCE REPORT ERROR:", err);
    return res.status(500).json({ message: "Could not load the attendance report" });
  }
};

/* ---------------- handler: one person, one calendar year ---------------- */

export const getMasterPersonAttendance = async (req, res) => {
  try {
    const { kind, id } = req.params;
    if (!["teacher", "student", "director"].includes(kind) || !mongoose.isValidObjectId(id)) return res.status(400).json({ message: "Invalid request" });
    const today = istToday();
    const year = parseInt(req.query.year, 10) || parseInt(today.slice(0, 4), 10);
    const tree = await loadTree();
    const [person] = await loadPeople(kind, { ids: id }, tree);
    if (!person) return res.status(404).json({ message: "Person not found" });

    const profile = { ...publicPerson(person) };
    if (kind === "teacher") {
      const t = await Teacher.findById(id).select("designation qualification dateOfJoining employment.dateOfJoining employment.employeeType isHOD createdAt").lean();
      profile.designation = t?.designation || "";
      profile.qualification = t?.qualification || "";
      profile.employeeType = t?.employment?.employeeType || "";
      profile.hod = !!t?.isHOD;
      profile.joined = t?.dateOfJoining || t?.employment?.dateOfJoining || t?.createdAt || null;
      profile.link = `/master/teachers/${id}`;
    } else if (kind === "student") {
      profile.link = `/master/colleges/${person.c}/departments/${person.d}/batches/${person.b}/students/${id}`;
    }

    if (kind === "director") return res.status(200).json({ kind, profile, tracked: false, today, year, years: [year], days: [] });

    const cfg = CFG[kind];
    const [doc, days] = await Promise.all([
      cfg.Model.findOne({ [cfg.idField]: id }).select("years.year").lean(),
      fetchDays(kind, [id], `${year}-01-01`, `${year}-12-31`, "periods"),
    ]);
    const years = [...new Set((doc?.years || []).map((y) => y.year))].sort((a, b) => a - b);
    if (!years.includes(year)) years.push(year);
    years.sort((a, b) => a - b);

    const out = days
      .map((d) => ({
        d: ymd(new Date(d.date)), s: d.s, rm: d.rm || "", in: d.dpi || null,
        periods: (d.periods || []).map((p) => ({ p: p.p, sub: p.sub || "", st: p.st || "Upcoming", late: p.late || 0, room: p.room || "", by: p.by || "", t: p.t || null, sp: !!p.sp, sb: !!p.sb, rm: p.rm || "" })),
      }))
      .sort((a, b) => a.d.localeCompare(b.d));
    return res.status(200).json({ kind, profile, tracked: true, today, year, years, days: out });
  } catch (err) {
    console.error("MASTER PERSON ATTENDANCE ERROR:", err);
    return res.status(500).json({ message: "Could not load this attendance record" });
  }
};
