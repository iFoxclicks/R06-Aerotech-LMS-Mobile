import College from "../models/collegeModel.js";
import Course from "../models/courseModel.js";
import Student from "../models/studentModel.js";
import StudentAttendance from "../models/studentAttendanceModel.js";
import StudentLeave from "../models/studentLeaveModel.js";
import StudentAssignment from "../models/studentAssignmentModel.js";
import StudentSubjectProgress from "../models/studentProgressModel.js";

/* ------------------------------------------------------------------ */
/*  GET /api/master-dashboard/student-stats   (master only)            */
/*                                                                     */
/*  One compact payload: a lean row per student plus a few pre-rolled  */
/*  facts (subjects, weak topics, weekday pattern, leaves, assignments)*/
/*  keyed by college/department. The page does every filter and chart  */
/*  roll-up in the browser, so changing a filter is instant.           */
/* ------------------------------------------------------------------ */

const MONTHS = 6;
const ROW_CAP = 8000;
const MONTH_NAMES = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

const idStr = (v) => (v ? String(v) : "");
const mk = (y, m) => `${y}-${String(m).padStart(2, "0")}`;
const num = (v) => {
  const n = parseFloat(String(v ?? "").replace(/[^0-9.]/g, ""));
  return Number.isFinite(n) ? n : null;
};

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
    console.error(`MASTER STUDENT STATS [${label}] ERROR:`, err.message);
    return fallback;
  }
}

// An attempt passes if the teacher said so, else by the computed flag. Attempts
// still awaiting teacher approval count as neither pass nor fail.
const attemptPassed = (at) => {
  if (at.status === "PendingApproval") return false;
  if (at.passOverride !== null && at.passOverride !== undefined) return at.passOverride;
  return at.passed === true;
};
const attemptPct = (at) => {
  if (at.scorePercentage != null) return at.scorePercentage;
  const total = at.totalMarks ?? 0;
  return total ? Math.round(((at.earnedMarks ?? 0) / total) * 100) : 0;
};

/* ---------------- sections ---------------- */

async function loadStructure() {
  const colleges = await College.find()
    .select("name branches.departments._id branches.departments.name branches.departments.batches._id branches.departments.batches.label")
    .lean();
  const out = [];
  const batchLabel = new Map();
  for (const c of colleges) {
    const depts = [];
    for (const b of c.branches || []) {
      for (const d of b.departments || []) {
        const batches = (d.batches || []).map((x) => {
          batchLabel.set(idStr(x._id), x.label);
          return { id: idStr(x._id), label: x.label };
        });
        depts.push({ id: idStr(d._id), name: d.name, batches });
      }
    }
    out.push({ id: idStr(c._id), name: c.name, depts });
  }
  return { colleges: out, batchLabel };
}

async function loadAttendance(keys) {
  const now = new Date();
  const years = [now.getFullYear(), now.getFullYear() - 1];
  const since = new Date(Date.UTC(now.getFullYear(), now.getMonth() - 11, 1));
  const since90 = new Date(Date.now() - 90 * 86400000);

  const base = [
    { $match: { "years.year": { $in: years } } },
    { $unwind: "$years" },
    { $match: { "years.year": { $in: years } } },
    { $unwind: "$years.months" },
    { $unwind: "$years.months.days" },
    {
      $match: {
        "years.months.days.date": { $gte: since },
        "years.months.days.dayStatus": { $nin: ["Holiday", "Week Off"] },
        $nor: [{ "years.months.days.dayStatus": "Absent", "years.months.days.totalPeriods": 0 }],
      },
    },
    {
      $addFields: {
        pts: {
          $switch: {
            branches: [
              { case: { $in: ["$years.months.days.dayStatus", ["Present", "Paid Leave"]] }, then: 1 },
              { case: { $eq: ["$years.months.days.dayStatus", "Half Day"] }, then: 0.5 },
            ],
            default: 0,
          },
        },
      },
    },
  ];

  const [monthly, weekday] = await Promise.all([
    StudentAttendance.aggregate([
      ...base,
      { $group: { _id: { s: "$studentId", y: "$years.year", m: "$years.months.month" }, sc: { $sum: "$pts" }, n: { $sum: 1 } } },
    ]).allowDiskUse(true),
    StudentAttendance.aggregate([
      ...base,
      { $match: { "years.months.days.date": { $gte: since90 } } },
      {
        $group: {
          _id: { s: "$studentId", w: { $dayOfWeek: { date: "$years.months.days.date", timezone: "UTC" } } },
          sc: { $sum: "$pts" },
          n: { $sum: 1 },
        },
      },
    ]).allowDiskUse(true),
  ]);

  const per = new Map(); // sid -> { sc, n, byMonth: Map }
  for (const r of monthly) {
    const sid = idStr(r._id.s);
    const cur = per.get(sid) || { sc: 0, n: 0, byMonth: new Map() };
    cur.sc += r.sc;
    cur.n += r.n;
    cur.byMonth.set(mk(r._id.y, r._id.m), { sc: r.sc, n: r.n });
    per.set(sid, cur);
  }
  const att = new Map();
  for (const [sid, v] of per) {
    att.set(sid, {
      pct: v.n ? Math.round((v.sc / v.n) * 100) : null,
      trend: keys.map((k) => {
        const t = v.byMonth.get(k);
        return t && t.n ? Math.round((t.sc / t.n) * 100) : null;
      }),
    });
  }
  return { att, weekday };
}

async function loadProgress(keys, studentMeta) {
  const attFields = ["attemptNumber", "status", "scorePercentage", "passed", "passOverride", "totalMarks", "earnedMarks", "submittedAt", "assessmentId"];
  const select = [
    "studentId", "subjectId", "courseId", "completionPercentage",
    "units.unitOrder", "units.completed", "units.bestScorePercentage",
    ...attFields.map((f) => `units.attempts.${f}`),
    "finalAssessment.completed",
    ...attFields.map((f) => `finalAssessment.attempts.${f}`),
  ].join(" ");

  const docs = await StudentSubjectProgress.find().select(select).lean();
  const keyIdx = new Map(keys.map((k, i) => [k, i]));
  const perStudent = new Map();
  const subjectAgg = new Map();

  for (const p of docs) {
    const sid = idStr(p.studentId);
    const meta = studentMeta.get(sid);
    if (!meta) continue;
    let rec = perStudent.get(sid);
    if (!rec) {
      rec = {
        bests: [], passed: 0, failed: 0, inReview: 0, firstTry: 0, resolved: 0, attempts: 0,
        lastActive: null, trend: keys.map(() => ({ sum: 0, n: 0 })), comp: [],
      };
      perStudent.set(sid, rec);
    }
    rec.comp.push(p.completionPercentage || 0);

    const subjectBests = [];
    let subjPassed = 0;
    let subjResolved = 0;
    let subjAttempts = 0;

    const handle = (list) => {
      const attempts = (list || []).filter((a) => a.status !== "InProgress");
      if (!attempts.length) return;
      attempts.sort((a, b) => (a.attemptNumber || 0) - (b.attemptNumber || 0));
      rec.attempts += attempts.length;
      subjAttempts += attempts.length;
      for (const at of attempts) {
        const when = at.submittedAt ? new Date(at.submittedAt) : null;
        if (when) {
          if (!rec.lastActive || when > rec.lastActive) rec.lastActive = when;
          if (at.status !== "PendingApproval") {
            const i = keyIdx.get(mk(when.getFullYear(), when.getMonth() + 1));
            if (i != null) {
              rec.trend[i].sum += attemptPct(at);
              rec.trend[i].n += 1;
            }
          }
        }
      }
      const graded = attempts.filter((a) => a.status !== "PendingApproval");
      if (attempts.some((a) => a.status === "PendingApproval")) rec.inReview += 1;
      if (!graded.length) return;
      const best = Math.max(...graded.map(attemptPct));
      const idx = graded.findIndex(attemptPassed);
      rec.resolved += 1;
      subjResolved += 1;
      if (idx >= 0) {
        rec.passed += 1;
        subjPassed += 1;
        if ((graded[idx].attemptNumber || idx + 1) === 1) rec.firstTry += 1;
      } else rec.failed += 1;
      rec.bests.push(best);
      subjectBests.push(best);
    };

    for (const u of p.units || []) handle(u.attempts);
    handle(p.finalAssessment?.attempts);

    if (subjectBests.length) {
      const k = `${meta.c}|${meta.d}|${meta.y}|${idStr(p.subjectId)}`;
      const s = subjectAgg.get(k) || { c: meta.c, d: meta.d, y: meta.y, id: idStr(p.subjectId), courseId: idStr(p.courseId), sum: 0, n: 0, pass: 0, res: 0, att: 0 };
      s.sum += subjectBests.reduce((a, b) => a + b, 0) / subjectBests.length;
      s.n += 1;
      s.pass += subjPassed;
      s.res += subjResolved;
      s.att += subjAttempts;
      subjectAgg.set(k, s);
    }
  }
  return { perStudent, subjectAgg };
}

// Wrong-answer rate per topic, rolled up to (college, department).
async function loadTopics(studentMeta) {
  const unitPipeline = [
    { $unwind: "$units" },
    { $unwind: "$units.attempts" },
    { $match: { "units.attempts.status": { $ne: "InProgress" } } },
    { $unwind: "$units.attempts.answers" },
    { $match: { "units.attempts.answers.topic": { $nin: [null, ""] }, "units.attempts.answers.isCorrect": { $ne: null } } },
    { $group: { _id: { s: "$studentId", t: "$units.attempts.answers.topic" }, a: { $sum: 1 }, w: { $sum: { $cond: [{ $eq: ["$units.attempts.answers.isCorrect", false] }, 1, 0] } } } },
  ];
  const finalPipeline = [
    { $unwind: "$finalAssessment.attempts" },
    { $match: { "finalAssessment.attempts.status": { $ne: "InProgress" } } },
    { $unwind: "$finalAssessment.attempts.answers" },
    { $match: { "finalAssessment.attempts.answers.topic": { $nin: [null, ""] }, "finalAssessment.attempts.answers.isCorrect": { $ne: null } } },
    { $group: { _id: { s: "$studentId", t: "$finalAssessment.attempts.answers.topic" }, a: { $sum: 1 }, w: { $sum: { $cond: [{ $eq: ["$finalAssessment.attempts.answers.isCorrect", false] }, 1, 0] } } } },
  ];
  const [u, f] = await Promise.all([
    StudentSubjectProgress.aggregate(unitPipeline).allowDiskUse(true),
    StudentSubjectProgress.aggregate(finalPipeline).allowDiskUse(true),
  ]);
  const map = new Map();
  for (const r of [...u, ...f]) {
    const meta = studentMeta.get(idStr(r._id.s));
    if (!meta) continue;
    const k = `${meta.c}|${meta.d}|${r._id.t}`;
    const cur = map.get(k) || { c: meta.c, d: meta.d, t: r._id.t, a: 0, w: 0 };
    cur.a += r.a;
    cur.w += r.w;
    map.set(k, cur);
  }
  return [...map.values()].filter((t) => t.a >= 5).sort((a, b) => b.a - a.a).slice(0, 800);
}

async function loadLeaves(studentMeta) {
  const rows = await StudentLeave.aggregate([
    {
      $group: {
        _id: { s: "$studentId", st: "$status", t: "$leaveType", m: { $dateToString: { format: "%Y-%m", date: "$fromDate", timezone: "Asia/Kolkata" } } },
        n: { $sum: 1 },
        d: { $sum: "$totalDays" },
      },
    },
  ]);
  const map = new Map();
  for (const r of rows) {
    const meta = studentMeta.get(idStr(r._id.s));
    if (!meta) continue;
    const k = `${meta.c}|${r._id.st}|${r._id.t}|${r._id.m}`;
    const cur = map.get(k) || { c: meta.c, s: r._id.st, t: r._id.t, m: r._id.m, n: 0, d: 0 };
    cur.n += r.n;
    cur.d += r.d;
    map.set(k, cur);
  }
  return [...map.values()];
}

async function loadAssignments(studentMeta) {
  const rows = await StudentAssignment.aggregate([{ $group: { _id: { s: "$studentId", st: "$status" }, n: { $sum: 1 } } }]);
  const map = new Map();
  for (const r of rows) {
    const meta = studentMeta.get(idStr(r._id.s));
    if (!meta) continue;
    const k = `${meta.c}|${meta.d}|${r._id.st}`;
    const cur = map.get(k) || { c: meta.c, d: meta.d, s: r._id.st, n: 0 };
    cur.n += r.n;
    map.set(k, cur);
  }
  return [...map.values()];
}

/* ---------------- handler ---------------- */

export const getMasterStudentStats = async (req, res) => {
  try {
    const months = lastMonths(MONTHS);
    const keys = months.map((m) => m.key);

    const { colleges, batchLabel } = await safe("structure", loadStructure, { colleges: [], batchLabel: new Map() });

    const students = await Student.find()
      .select("userId collegeId departmentId batchId currentYearNumber currentSemesterNumber roll gender category status createdAt studentProfile twelfthPercentage fees documents.verified documents.reuploadRequested achievements.title internships.status")
      .populate("userId", "name")
      .lean();

    if (!students.length) {
      return res.status(200).json({ generatedAt: new Date().toISOString(), hasData: false, months, structure: colleges });
    }

    const meta = new Map();
    for (const s of students) meta.set(idStr(s._id), { c: idStr(s.collegeId), d: idStr(s.departmentId), y: s.currentYearNumber || 1 });

    const [attendance, progress, topics, leaves, assignments] = await Promise.all([
      safe("attendance", () => loadAttendance(keys), { att: new Map(), weekday: [] }),
      safe("progress", () => loadProgress(keys, meta), { perStudent: new Map(), subjectAgg: new Map() }),
      safe("topics", () => loadTopics(meta), []),
      safe("leaves", () => loadLeaves(meta), []),
      safe("assignments", () => loadAssignments(meta), []),
    ]);

    // Weekday pattern per college (1 = Sunday ... 7 = Saturday).
    const dowMap = new Map();
    for (const r of attendance.weekday) {
      const m = meta.get(idStr(r._id.s));
      if (!m) continue;
      const k = `${m.c}|${r._id.w}`;
      const cur = dowMap.get(k) || { c: m.c, w: r._id.w, s: 0, n: 0 };
      cur.s += r.sc;
      cur.n += r.n;
      dowMap.set(k, cur);
    }

    // Subject names from the course tree.
    const courseIds = [...new Set([...progress.subjectAgg.values()].map((s) => s.courseId).filter(Boolean))];
    const courses = courseIds.length ? await Course.find({ _id: { $in: courseIds } }).select("years.semesters.subjects.name years.semesters.subjects.code").lean() : [];
    const subjectName = new Map();
    for (const c of courses) for (const y of c.years || []) for (const sem of y.semesters || []) for (const sub of sem.subjects || []) subjectName.set(idStr(sub._id), { name: sub.name, code: sub.code || "" });
    const subjects = [...progress.subjectAgg.values()].map((s) => ({
      c: s.c, d: s.d, y: s.y, id: s.id, name: subjectName.get(s.id)?.name || "Subject", code: subjectName.get(s.id)?.code || "",
      sum: Math.round(s.sum), n: s.n, pass: s.pass, res: s.res, att: s.att,
    }));

    const rows = students.map((s) => {
      const sid = idStr(s._id);
      const p = progress.perStudent.get(sid);
      const a = attendance.att.get(sid);

      let billed = 0;
      let paid = 0;
      for (const sem of s.fees || []) {
        for (const it of sem.items || []) {
          billed += it.amount || 0;
          for (const rc of it.receipts || []) if (rc.status === "Confirmed") paid += rc.amount || 0;
        }
      }
      const docsPending = (s.documents || []).filter((d) => !d.verified || d.reuploadRequested).length;

      return {
        i: sid,
        n: s.userId?.name || "Student",
        r: s.roll,
        c: idStr(s.collegeId),
        d: idStr(s.departmentId),
        b: idStr(s.batchId),
        bl: batchLabel.get(idStr(s.batchId)) || "",
        y: s.currentYearNumber || 1,
        s: s.currentSemesterNumber || 1,
        g: s.gender === "Male" ? "M" : s.gender === "Female" ? "F" : "O",
        st: s.status === "Inactive" ? "Inactive" : "Active",
        cat: s.category || null,
        sc: p && p.bests.length ? Math.round(p.bests.reduce((x, y) => x + y, 0) / p.bests.length) : null,
        at: a?.pct ?? null,
        cp: p && p.comp.length ? Math.round(p.comp.reduce((x, y) => x + y, 0) / p.comp.length) : 0,
        p: p?.passed || 0,
        f: p?.failed || 0,
        rv: p?.inReview || 0,
        ax: p?.attempts || 0,
        ft: p && p.resolved ? Math.round((p.firstTry / p.resolved) * 100) : null,
        la: p?.lastActive ? p.lastActive.toISOString() : null,
        jn: s.createdAt ? new Date(s.createdAt).toISOString().slice(0, 10) : null,
        fb: billed,
        fp: paid,
        dp: docsPending,
        ac: (s.achievements || []).length,
        in: (s.internships || []).length,
        e12: num(s.twelfthPercentage),
        tr: p ? p.trend.map((t) => (t.n ? Math.round(t.sum / t.n) : null)) : keys.map(() => null),
        ta: a?.trend || keys.map(() => null),
        ph: s.studentProfile || null,
      };
    });

    const truncated = rows.length > ROW_CAP;
    return res.status(200).json({
      generatedAt: new Date().toISOString(),
      hasData: true,
      truncated,
      total: rows.length,
      months,
      structure: colleges,
      students: truncated ? rows.slice(0, ROW_CAP) : rows,
      subjects,
      topics,
      weekday: [...dowMap.values()],
      leaves,
      assignments,
    });
  } catch (err) {
    console.error("MASTER STUDENT STATS ERROR:", err);
    return res.status(500).json({ message: "Could not load student statistics" });
  }
};
