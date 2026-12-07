import College from "../models/collegeModel.js";
import Course from "../models/courseModel.js";
import Teacher from "../models/teacherModel.js";
import Student from "../models/studentModel.js";
import Director from "../models/directorModel.js";
import LeaveType from "../models/leaveTypeModel.js";
import TeacherAttendance from "../models/teacherAttendanceModel.js";
import TeacherLeaveAndBalance from "../models/teacherLeaveAndBalanceModel.js";
import { TeacherPayrollResult } from "../models/teacherPayrollResultModel.js";
import TeacherEthicsAcceptance from "../models/teacherEthicsAcceptanceModel.js";
import MaterialSubmission from "../models/materialSubmissionModel.js";
import QuestionBankSubmission from "../models/questionBankSubmissionModel.js";
import StudentSubjectProgress from "../models/studentProgressModel.js";

/* ------------------------------------------------------------------ */
/*  GET /api/master-dashboard/staff-stats   (master only)              */
/*                                                                     */
/*  One compact payload: a lean row per staff placement (a teacher in  */
/*  one college) plus pre-rolled facts keyed by college - leaves,      */
/*  payroll, contributions, weekly load. The page does every filter    */
/*  and chart roll-up in the browser, so changing a filter is instant. */
/*  Every section is wrapped in safe(), so one failing source never    */
/*  blanks the whole page.                                             */
/* ------------------------------------------------------------------ */

const MONTHS = 6;
const ROW_CAP = 5000;
const DAY = 86400000;
const MONTH_NAMES = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
const WEEK_DAYS = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"];

const idStr = (v) => (v ? String(v) : "");
const mk = (y, m) => `${y}-${String(m).padStart(2, "0")}`;
const norm = (s) => (s || "").toString().trim().toLowerCase().replace(/\s+/g, " ");
const utcDay = (d = new Date()) => new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
const istMonth = (d) => new Date(new Date(d).getTime() + 19800000).toISOString().slice(0, 7);

function lastMonths(n) {
  const now = new Date();
  const out = [];
  for (let i = n - 1; i >= 0; i--) {
    const d = new Date(now.getFullYear(), now.getMonth() - i, 1);
    out.push({ key: mk(d.getFullYear(), d.getMonth() + 1), label: MONTH_NAMES[d.getMonth()] });
  }
  return out;
}

async function safe(label, fn, fallback) {
  try {
    return await fn();
  } catch (err) {
    console.error(`MASTER STAFF STATS [${label}] ERROR:`, err.message);
    return fallback;
  }
}

// Mirrors REQUIRED_TEACHER_KYC in teacherController.js.
const REQUIRED_KYC = [
  { category: "Identity Proof", name: "Aadhar Card", dual: true },
  { category: "Identity Proof", name: "PAN Card", dual: true },
  { category: "Bank Proof", name: "Bank Document (Passbook/Cheque Leaf)" },
  { category: "Photo", name: "Passport Size Photograph" },
];
function missingKyc(docs = []) {
  const has = (cat, name, side) => docs.some((d) => d.category === cat && d.name?.toLowerCase() === name.toLowerCase() && (side ? d.side === side : true));
  let missing = 0;
  for (const r of REQUIRED_KYC) {
    if (r.dual) {
      const f = has(r.category, r.name, "front");
      const b = has(r.category, r.name, "back");
      if (!f) missing += 1;
      if (!b) missing += 1;
    } else if (!has(r.category, r.name)) missing += 1;
  }
  return missing;
}

/* ---------------- structure ---------------- */

async function loadStructure() {
  const colleges = await College.find()
    .select("name branches._id branches.label branches.departments._id branches.departments.name branches.departments.courseId branches.departments.batches._id branches.departments.batches.sections._id branches.departments.batches.sections.classes._id branches.departments.batches.sections.classes.yearNumber branches.departments.batches.sections.classes.semesterNumber")
    .lean();
  const out = [];
  const classIndex = new Map(); // classId -> { courseId, y, s }
  const deptName = new Map();
  for (const c of colleges) {
    const branches = [];
    const depts = [];
    for (const b of c.branches || []) {
      branches.push({ id: idStr(b._id), label: b.label || "Branch" });
      for (const d of b.departments || []) {
        deptName.set(idStr(d._id), d.name);
        depts.push({ id: idStr(d._id), name: d.name, branchId: idStr(b._id) });
        for (const bt of d.batches || []) {
          for (const sec of bt.sections || []) {
            for (const cl of sec.classes || []) {
              classIndex.set(idStr(cl._id), { courseId: idStr(d.courseId), y: cl.yearNumber, s: cl.semesterNumber });
            }
          }
        }
      }
    }
    out.push({ id: idStr(c._id), name: c.name, branches, depts });
  }
  return { colleges: out, classIndex, deptName };
}

/* ---------------- attendance ---------------- */

async function loadAttendance(keys) {
  const now = new Date();
  const today = utcDay();
  const tomorrow = new Date(today.getTime() + DAY);
  const years = [now.getFullYear(), now.getFullYear() - 1];
  const since = new Date(Date.UTC(now.getFullYear(), now.getMonth() - 11, 1));
  const since90 = new Date(Date.now() - 90 * DAY);

  const unwindDays = [
    { $match: { "years.year": { $in: years } } },
    { $unwind: "$years" },
    { $match: { "years.year": { $in: years } } },
    { $unwind: "$years.months" },
    { $unwind: "$years.months.days" },
  ];

  // Finished working days only: skip week-offs, holidays, today onwards, and
  // scheduled-nothing days (Absent with no periods = day was never set up).
  const worked = [
    ...unwindDays,
    {
      $match: {
        "years.months.days.date": { $gte: since, $lt: today },
        "years.months.days.dayStatus": { $nin: ["Holiday", "Week Off"] },
        $nor: [{ "years.months.days.dayStatus": "Absent", "years.months.days.periods": { $size: 0 } }],
      },
    },
    {
      $addFields: {
        pts: {
          $switch: {
            branches: [
              { case: { $in: ["$years.months.days.dayStatus", ["Present", "Paid Leave"]] }, then: 1 },
              { case: { $in: ["$years.months.days.dayStatus", ["Half Day", "Paid Half Day Leave"]] }, then: 0.5 },
            ],
            default: 0,
          },
        },
      },
    },
  ];

  const [monthly, weekday, periods, todayRows] = await Promise.all([
    TeacherAttendance.aggregate([
      ...worked,
      { $group: { _id: { t: "$teacherId", y: "$years.year", m: "$years.months.month" }, sc: { $sum: "$pts" }, n: { $sum: 1 } } },
    ]).allowDiskUse(true),
    TeacherAttendance.aggregate([
      ...worked,
      { $match: { "years.months.days.date": { $gte: since90 } } },
      { $group: { _id: { t: "$teacherId", w: { $dayOfWeek: { date: "$years.months.days.date", timezone: "UTC" } } }, sc: { $sum: "$pts" }, n: { $sum: 1 } } },
    ]).allowDiskUse(true),
    // period level: punctuality and cover duty, last 90 days
    TeacherAttendance.aggregate([
      ...unwindDays,
      { $match: { "years.months.days.date": { $gte: since90, $lt: today }, "years.months.days.dayStatus": { $nin: ["Holiday", "Week Off"] } } },
      { $unwind: "$years.months.days.periods" },
      {
        $group: {
          _id: "$teacherId",
          n: { $sum: 1 },
          late: { $sum: { $cond: [{ $or: [{ $eq: ["$years.months.days.periods.status", "Late"] }, { $gt: ["$years.months.days.periods.minutesLate", 0] }] }, 1, 0] } },
          missed: { $sum: { $cond: [{ $eq: ["$years.months.days.periods.status", "Missed Punch"] }, 1, 0] } },
          mins: { $sum: { $ifNull: ["$years.months.days.periods.minutesLate", 0] } },
          subs: { $sum: { $cond: ["$years.months.days.periods.isSubstitute", 1, 0] } },
          special: { $sum: { $cond: ["$years.months.days.periods.isSpecialClass", 1, 0] } },
        },
      },
    ]).allowDiskUse(true),
    TeacherAttendance.aggregate([
      { $match: { "years.year": now.getFullYear() } },
      { $unwind: "$years" },
      { $match: { "years.year": now.getFullYear() } },
      { $unwind: "$years.months" },
      { $match: { "years.months.month": now.getMonth() + 1 } },
      { $unwind: "$years.months.days" },
      { $match: { "years.months.days.date": { $gte: today, $lt: tomorrow } } },
      { $project: { _id: 0, t: "$teacherId", st: "$years.months.days.dayStatus", np: { $size: "$years.months.days.periods" } } },
    ]),
  ]);

  const per = new Map();
  for (const r of monthly) {
    const tid = idStr(r._id.t);
    const cur = per.get(tid) || { sc: 0, n: 0, byMonth: new Map() };
    cur.sc += r.sc;
    cur.n += r.n;
    cur.byMonth.set(mk(r._id.y, r._id.m), { sc: r.sc, n: r.n });
    per.set(tid, cur);
  }
  const att = new Map();
  for (const [tid, v] of per) {
    att.set(tid, {
      pct: v.n ? Math.round((v.sc / v.n) * 100) : null,
      days: v.n,
      trend: keys.map((k) => {
        const t = v.byMonth.get(k);
        return t && t.n ? Math.round((t.sc / t.n) * 100) : null;
      }),
    });
  }
  const punct = new Map(periods.map((r) => [idStr(r._id), r]));

  const todayMap = new Map();
  for (const r of todayRows) {
    const st = r.st;
    let label = null;
    if (st === "Present") label = "In";
    else if (st === "Half Day") label = "Half Day";
    else if (["Paid Leave", "Paid Half Day Leave", "Unpaid Leave"].includes(st)) label = "On Leave";
    else if (st === "Week Off" || st === "Holiday") label = "Off";
    else if (st === "Absent" && r.np > 0) label = "Not in";
    todayMap.set(idStr(r.t), label);
  }
  return { att, punct, weekday, todayMap };
}

/* ---------------- leaves ---------------- */

async function loadLeaves(teacherMeta) {
  const [docs, types] = await Promise.all([
    TeacherLeaveAndBalance.find()
      .select("teacherId collegeId balances.current policies.allowedLeaves leaveRequests.leaveTypeId leaveRequests.fromDate leaveRequests.toDate leaveRequests.isHalfDay leaveRequests.status permissionRequests.status")
      .lean(),
    LeaveType.find().select("code name").lean(),
  ]);
  const typeCode = new Map(types.map((t) => [idStr(t._id), t.code === "CASUAL" ? "Casual" : t.code === "SICK" ? "Sick" : "Other"]));
  const since = Date.now() - 365 * DAY;
  const perTeacher = new Map();
  const roll = new Map();

  for (const d of docs) {
    const tid = idStr(d.teacherId);
    const meta = teacherMeta.get(tid);
    if (!meta) continue;
    const cur = { lp: 0, pp: 0, ld: 0, lb: null, la: null };
    cur.lb = (d.balances || []).length ? Math.round((d.balances || []).reduce((a, b) => a + (b.current || 0), 0) * 10) / 10 : null;
    cur.la = (d.policies || []).length ? (d.policies || []).reduce((a, b) => a + (b.allowedLeaves || 0), 0) : null;
    cur.pp = (d.permissionRequests || []).filter((p) => p.status === "pending").length;
    for (const r of d.leaveRequests || []) {
      if (r.status === "pending") cur.lp += 1;
      const from = r.fromDate ? new Date(r.fromDate) : null;
      const to = r.toDate ? new Date(r.toDate) : from;
      if (!from) continue;
      const days = r.isHalfDay ? 0.5 : Math.max(1, Math.round((to - from) / DAY) + 1);
      if (r.status === "approved" && from.getTime() >= since) cur.ld += days;
      const status = r.status === "pending" ? "Pending" : r.status === "approved" ? "Approved" : "Rejected";
      const k = `${meta.c}|${status}|${typeCode.get(idStr(r.leaveTypeId)) || "Other"}|${istMonth(from)}`;
      const row = roll.get(k) || { c: meta.c, s: status, t: typeCode.get(idStr(r.leaveTypeId)) || "Other", m: istMonth(from), n: 0, d: 0 };
      row.n += 1;
      row.d += days;
      roll.set(k, row);
    }
    perTeacher.set(tid, cur);
  }
  return { perTeacher, rows: [...roll.values()] };
}

/* ---------------- payroll ---------------- */

async function loadPayroll(keys, teacherMeta) {
  const first = keys[0];
  const [fy, fm] = first.split("-").map(Number);
  const docs = await TeacherPayrollResult.find({ $or: [{ year: { $gt: fy } }, { year: fy, month: { $gte: fm } }] })
    .select("teacherId collegeId month year earnings.grossEarned earnings.overtimeTotal deductions.totalDeductions deductions.lateFine deductions.earlyFine netPay paymentStatus paidAmount pendingAmount payrollFinalized")
    .lean();
  const roll = new Map();
  const perTeacher = new Map();
  for (const p of docs) {
    const tid = idStr(p.teacherId);
    const meta = teacherMeta.get(tid);
    const c = meta?.c || idStr(p.collegeId);
    const key = mk(p.year, p.month);
    const k = `${c}|${key}`;
    const row = roll.get(k) || { c, m: key, n: 0, gross: 0, net: 0, ded: 0, fine: 0, ot: 0, paid: 0, pend: 0, fin: 0 };
    row.n += 1;
    row.gross += p.earnings?.grossEarned || 0;
    row.net += p.netPay || 0;
    row.ded += p.deductions?.totalDeductions || 0;
    row.fine += (p.deductions?.lateFine || 0) + (p.deductions?.earlyFine || 0);
    row.ot += p.earnings?.overtimeTotal || 0;
    row.paid += p.paidAmount || 0;
    row.pend += p.pendingAmount || 0;
    row.fin += p.payrollFinalized ? 1 : 0;
    roll.set(k, row);

    const cur = perTeacher.get(tid) || { fine: 0, ps: null, psKey: "" };
    cur.fine += (p.deductions?.lateFine || 0) + (p.deductions?.earlyFine || 0);
    if (key >= cur.psKey) {
      cur.psKey = key;
      cur.ps = p.paymentStatus;
    }
    perTeacher.set(tid, cur);
  }
  const rows = [...roll.values()].map((r) => ({ ...r, gross: Math.round(r.gross), net: Math.round(r.net), ded: Math.round(r.ded), fine: Math.round(r.fine), ot: Math.round(r.ot), paid: Math.round(r.paid), pend: Math.round(r.pend) }));
  return { rows, perTeacher };
}

/* ---------------- contributions (materials + question banks) ---------------- */

async function loadContrib() {
  const since = new Date(Date.now() - 200 * DAY);
  const group = (Model) =>
    Model.aggregate([
      { $match: { createdAt: { $gte: since } } },
      { $group: { _id: { t: "$teacherId", st: "$status", m: { $dateToString: { format: "%Y-%m", date: "$createdAt", timezone: "Asia/Kolkata" } } }, n: { $sum: 1 } } },
    ]);
  const allTime = (Model) =>
    Model.aggregate([
      { $group: { _id: { t: "$teacherId", st: "$status" }, n: { $sum: 1 }, oldest: { $min: "$createdAt" } } },
    ]);
  const [mMonthly, qMonthly, mAll, qAll] = await Promise.all([group(MaterialSubmission), group(QuestionBankSubmission), allTime(MaterialSubmission), allTime(QuestionBankSubmission)]);

  const perTeacher = new Map();
  let oldestPending = null;
  const add = (rows, kind) => {
    for (const r of rows) {
      const tid = idStr(r._id.t);
      const cur = perTeacher.get(tid) || { ma: 0, mp: 0, mr: 0, qa: 0, qp: 0, qr: 0 };
      const approved = r._id.st === "Approved";
      const pending = r._id.st === "Pending" || r._id.st === "Correction Requested";
      if (kind === "m") {
        if (approved) cur.ma += r.n; else if (pending) cur.mp += r.n; else cur.mr += r.n;
      } else if (approved) cur.qa += r.n; else if (pending) cur.qp += r.n; else cur.qr += r.n;
      if (r._id.st === "Pending" && r.oldest && (!oldestPending || r.oldest < oldestPending)) oldestPending = r.oldest;
      perTeacher.set(tid, cur);
    }
  };
  add(mAll, "m");
  add(qAll, "q");
  return { perTeacher, monthly: { m: mMonthly, q: qMonthly }, oldestPendingDays: oldestPending ? Math.floor((Date.now() - new Date(oldestPending).getTime()) / DAY) : null };
}

/* ---------------- ethics ---------------- */

async function loadEthics() {
  const rows = await TeacherEthicsAcceptance.find().select("teacherId accepted acceptedVersion requiredVersion").lean();
  return new Map(rows.map((r) => [idStr(r.teacherId), r.accepted === true && (r.acceptedVersion ?? 0) >= (r.requiredVersion ?? 0)]));
}

/* ---------------- student outcomes under each teacher ---------------- */

async function loadOutcomes(teachers, classIndex) {
  // 1. unique (subject, class) combos per teacher from the active timetable
  const combos = new Map(); // teacherId -> Map(key -> { subject, classId, dept, batch, section })
  for (const t of teachers) {
    const entry = (t.timetableHistory || []).find((h) => h.isActive);
    const m = new Map();
    for (const s of entry?.slots || []) {
      if (!s.subject || !s.classId) continue;
      const k = `${norm(s.subject)}|${idStr(s.classId)}`;
      if (!m.has(k)) m.set(k, { subject: s.subject, classId: idStr(s.classId), d: idStr(s.departmentId), b: idStr(s.batchId), s: idStr(s.sectionId) });
    }
    if (m.size) combos.set(idStr(t._id), m);
  }
  if (!combos.size) return new Map();

  // 2. students bucketed by class
  const students = await Student.find().select("batchId sectionId departmentId currentYearNumber currentSemesterNumber").lean();
  const byClass = new Map();
  for (const s of students) {
    const k = `${idStr(s.departmentId)}|${idStr(s.batchId)}|${idStr(s.sectionId)}|${s.currentYearNumber || 1}|${s.currentSemesterNumber || 1}`;
    const arr = byClass.get(k) || [];
    arr.push(idStr(s._id));
    byClass.set(k, arr);
  }

  // 3. subject ids from the course trees
  const courseIds = [...new Set([...combos.values()].flatMap((m) => [...m.values()].map((c) => classIndex.get(c.classId)?.courseId)).filter(Boolean))];
  const courses = courseIds.length ? await Course.find({ _id: { $in: courseIds } }).select("years.semesters.subjects._id years.semesters.subjects.name").lean() : [];
  const subjectIdOf = new Map(); // courseId|y|s|normName -> subjectId
  for (const c of courses) {
    (c.years || []).forEach((y, yi) => (y.semesters || []).forEach((sem, si) => (sem.subjects || []).forEach((sub) => subjectIdOf.set(`${idStr(c._id)}|${yi + 1}|${si + 1}|${norm(sub.name)}`, idStr(sub._id)))));
  }

  const wanted = [];
  const resolved = new Map(); // teacherId -> [{ subjectId, studentIds }]
  for (const [tid, m] of combos) {
    const list = [];
    for (const c of m.values()) {
      const info = classIndex.get(c.classId);
      if (!info) continue;
      const subjectId = subjectIdOf.get(`${info.courseId}|${info.y}|${info.s}|${norm(c.subject)}`);
      const ids = byClass.get(`${c.d}|${c.b}|${c.s}|${info.y}|${info.s}`) || [];
      if (!subjectId || !ids.length) continue;
      list.push({ subjectId, ids });
      wanted.push(subjectId);
    }
    if (list.length) resolved.set(tid, list);
  }
  if (!wanted.length) return new Map();

  // 4. one lean read of progress for those subjects
  const prog = await StudentSubjectProgress.find({ subjectId: { $in: [...new Set(wanted)] } })
    .select("studentId subjectId completionPercentage units.bestScorePercentage finalAssessment.bestScorePercentage")
    .lean();
  const score = new Map(); // studentId|subjectId -> { sc, cp }
  for (const p of prog) {
    const bests = (p.units || []).map((u) => u.bestScorePercentage || 0).filter((v) => v > 0);
    if ((p.finalAssessment?.bestScorePercentage || 0) > 0) bests.push(p.finalAssessment.bestScorePercentage);
    score.set(`${idStr(p.studentId)}|${idStr(p.subjectId)}`, { sc: bests.length ? bests.reduce((a, b) => a + b, 0) / bests.length : null, cp: p.completionPercentage || 0 });
  }

  // 5. roll up per teacher
  const out = new Map();
  for (const [tid, list] of resolved) {
    const seen = new Set();
    let sSum = 0, sN = 0, cSum = 0, cN = 0;
    for (const { subjectId, ids } of list) {
      for (const sid of ids) {
        seen.add(sid);
        const r = score.get(`${sid}|${subjectId}`);
        if (!r) continue;
        if (r.sc != null) { sSum += r.sc; sN += 1; }
        cSum += r.cp; cN += 1;
      }
    }
    out.set(tid, { so: sN ? Math.round(sSum / sN) : null, sn: seen.size, sp: cN ? Math.round(cSum / cN) : null });
  }
  return out;
}

/* ---------------- handler ---------------- */

export const getMasterStaffStats = async (req, res) => {
  try {
    const months = lastMonths(MONTHS);
    const keys = months.map((m) => m.key);

    const { colleges, classIndex } = await safe("structure", loadStructure, { colleges: [], classIndex: new Map(), deptName: new Map() });

    const teachers = await Teacher.find()
      .select("userId collegeId branchId departmentIds employeeId designation qualification subjectsTaught isHOD status dateOfJoining createdAt personal.gender personal.dob personal.staffProfile employment.employeeType employment.probationStatus employment.probationEndDate employment.dateOfJoining documents.category documents.name documents.side documents.verified documents.reuploadRequested timetableHistory.isActive timetableHistory.slots.day timetableHistory.slots.startTime timetableHistory.slots.subject timetableHistory.slots.classId timetableHistory.slots.departmentId timetableHistory.slots.batchId timetableHistory.slots.sectionId")
      .populate("userId", "name password")
      .lean();

    if (!teachers.length) {
      return res.status(200).json({ generatedAt: new Date().toISOString(), hasData: false, months, structure: colleges });
    }

    const meta = new Map();
    for (const t of teachers) meta.set(idStr(t._id), { c: idStr(t.collegeId) });

    const [attendance, leaves, payroll, contrib, ethics, outcomes, directors] = await Promise.all([
      safe("attendance", () => loadAttendance(keys), { att: new Map(), punct: new Map(), weekday: [], todayMap: new Map() }),
      safe("leaves", () => loadLeaves(meta), { perTeacher: new Map(), rows: [] }),
      safe("payroll", () => loadPayroll(keys, meta), { perTeacher: new Map(), rows: [] }),
      safe("contrib", () => loadContrib(), { perTeacher: new Map(), monthly: { m: [], q: [] }, oldestPendingDays: null }),
      safe("ethics", loadEthics, new Map()),
      safe("outcomes", () => loadOutcomes(teachers, classIndex), new Map()),
      safe("directors", () => Director.find().select("collegeIds status").lean(), []),
    ]);

    // people who hold a Teacher document in more than one college
    const placements = new Map();
    for (const t of teachers) placements.set(idStr(t.userId?._id), (placements.get(idStr(t.userId?._id)) || 0) + 1);

    // weekday attendance per college (1 = Sunday ... 7 = Saturday)
    const dowMap = new Map();
    for (const r of attendance.weekday) {
      const m = meta.get(idStr(r._id.t));
      if (!m) continue;
      const k = `${m.c}|${r._id.w}`;
      const cur = dowMap.get(k) || { c: m.c, w: r._id.w, s: 0, n: 0 };
      cur.s += r.sc;
      cur.n += r.n;
      dowMap.set(k, cur);
    }

    // weekly teaching load heat-map: college x weekday x start hour
    const loadMap = new Map();
    const rows = teachers.map((t) => {
      const tid = idStr(t._id);
      const a = attendance.att.get(tid);
      const pu = attendance.punct.get(tid);
      const lv = leaves.perTeacher.get(tid);
      const pr = payroll.perTeacher.get(tid);
      const cb = contrib.perTeacher.get(tid);
      const oc = outcomes.get(tid);
      const entry = (t.timetableHistory || []).find((h) => h.isActive);
      const slots = (entry?.slots || []).filter((s) => s.subject && s.classId);
      const subjects = new Set(slots.map((s) => norm(s.subject)));
      const classes = new Set(slots.map((s) => idStr(s.classId)));
      const c = idStr(t.collegeId);
      for (const s of slots) {
        const di = WEEK_DAYS.indexOf(s.day);
        const hr = parseInt(String(s.startTime || "").slice(0, 2), 10);
        if (di < 0 || Number.isNaN(hr)) continue;
        const k = `${c}|${di}|${hr}`;
        const cur = loadMap.get(k) || { c, d: di, h: hr, n: 0 };
        cur.n += 1;
        loadMap.set(k, cur);
      }

      const joined = t.dateOfJoining || t.employment?.dateOfJoining || t.createdAt;
      const dobYear = t.personal?.dob ? new Date(t.personal.dob).getFullYear() : null;
      const docs = t.documents || [];

      return {
        i: tid,
        u: idStr(t.userId?._id),
        n: t.userId?.name || "Staff",
        e: t.employeeId,
        c,
        br: idStr(t.branchId),
        dp: (t.departmentIds || []).map(idStr),
        de: t.designation,
        q: t.qualification,
        hod: !!t.isHOD,
        st: t.status === "Inactive" ? "Inactive" : "Active",
        g: t.personal?.gender === "Male" ? "M" : t.personal?.gender === "Female" ? "F" : "O",
        ty: t.employment?.employeeType || null,
        pb: t.employment?.probationStatus === "Ongoing" ? (t.employment?.probationEndDate ? new Date(t.employment.probationEndDate).toISOString().slice(0, 10) : "ongoing") : null,
        jn: joined ? new Date(joined).toISOString().slice(0, 10) : null,
        ag: dobYear ? new Date().getFullYear() - dobYear : null,
        mc: (placements.get(idStr(t.userId?._id)) || 1) > 1,
        td: attendance.todayMap.get(tid) ?? null,
        at: a?.pct ?? null,
        ad: a?.days || 0,
        ta: a?.trend || keys.map(() => null),
        pp: pu?.n || 0,
        lt: pu?.late || 0,
        ms: pu?.missed || 0,
        lm: pu?.mins || 0,
        sb: pu?.subs || 0,
        sx: pu?.special || 0,
        pw: slots.length,
        ns: subjects.size,
        nc: classes.size,
        lp: lv?.lp || 0,
        pq: lv?.pp || 0,
        ld: lv?.ld || 0,
        lb: lv?.lb ?? null,
        la: lv?.la ?? null,
        ps: pr?.ps || null,
        fn: Math.round(pr?.fine || 0),
        ma: cb?.ma || 0,
        mp: cb?.mp || 0,
        mr: cb?.mr || 0,
        qa: cb?.qa || 0,
        qp: cb?.qp || 0,
        qr: cb?.qr || 0,
        so: oc?.so ?? null,
        sn: oc?.sn || 0,
        sp: oc?.sp ?? null,
        rg: !!t.userId?.password,
        et: ethics.get(tid) === true,
        km: missingKyc(docs),
        dv: docs.filter((d) => !d.verified || d.reuploadRequested).length,
        ph: t.personal?.staffProfile || null,
      };
    });

    // contribution trend by month (approved only), rolled to college
    const contribMonthly = [];
    const cm = new Map();
    for (const [kind, list] of [["m", contrib.monthly.m], ["q", contrib.monthly.q]]) {
      for (const r of list) {
        const mt = meta.get(idStr(r._id.t));
        if (!mt) continue;
        const k = `${mt.c}|${kind}|${r._id.st}|${r._id.m}`;
        const cur = cm.get(k) || { c: mt.c, k: kind, s: r._id.st, m: r._id.m, n: 0 };
        cur.n += r.n;
        cm.set(k, cur);
      }
    }
    contribMonthly.push(...cm.values());

    const dirRows = [];
    const dm = new Map();
    for (const d of directors) {
      if (d.status === "Inactive") continue;
      for (const cid of d.collegeIds || []) dm.set(idStr(cid), (dm.get(idStr(cid)) || 0) + 1);
    }
    for (const [c, n] of dm) dirRows.push({ c, n });

    const truncated = rows.length > ROW_CAP;
    return res.status(200).json({
      generatedAt: new Date().toISOString(),
      hasData: true,
      truncated,
      total: rows.length,
      months,
      structure: colleges,
      staff: truncated ? rows.slice(0, ROW_CAP) : rows,
      weekday: [...dowMap.values()],
      load: [...loadMap.values()],
      leaves: leaves.rows,
      payroll: payroll.rows,
      contrib: contribMonthly,
      oldestPendingDays: contrib.oldestPendingDays,
      directors: dirRows,
    });
  } catch (err) {
    console.error("MASTER STAFF STATS ERROR:", err);
    return res.status(500).json({ message: "Could not load staff statistics" });
  }
};
