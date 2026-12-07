import College from "../models/collegeModel.js";
import Student from "../models/studentModel.js";
import Teacher from "../models/teacherModel.js";
import Director from "../models/directorModel.js";
import User from "../models/userModel.js";
import StudentAttendance from "../models/studentAttendanceModel.js";
import TeacherAttendance from "../models/teacherAttendanceModel.js";
import StudentLeave from "../models/studentLeaveModel.js";
import TeacherLeaveAndBalance from "../models/teacherLeaveAndBalanceModel.js";
import StudentAssignment from "../models/studentAssignmentModel.js";
import Assessment from "../models/assessmentModel.js";
import Course from "../models/courseModel.js";
import Manual from "../models/manualModel.js";
import StudentSubjectProgress from "../models/studentProgressModel.js";
import { TeacherPayrollResult } from "../models/teacherPayrollResultModel.js";
import { CrmLead } from "../models/crmModels.js";

/* ------------------------------------------------------------------ */
/*  Helpers                                                            */
/* ------------------------------------------------------------------ */

const TZ = "Asia/Kolkata";
const IST_MS = 5.5 * 60 * 60 * 1000;
const DAY_MS = 24 * 60 * 60 * 1000;
const MONTH_NAMES = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

const istNow = () => new Date(Date.now() + IST_MS);

// Real instant for 00:00 IST on the 1st of (year, month).
const monthStart = (year, month) => new Date(Date.UTC(year, month - 1, 1) - IST_MS);

// Oldest -> newest list of the last n calendar months (IST), current month last.
function lastMonths(n) {
  const d = istNow();
  const y = d.getUTCFullYear();
  const m = d.getUTCMonth() + 1;
  const out = [];
  for (let i = n - 1; i >= 0; i--) {
    let mm = m - i;
    let yy = y;
    while (mm <= 0) {
      mm += 12;
      yy -= 1;
    }
    out.push({ year: yy, month: mm, key: `${yy}-${mm}`, label: MONTH_NAMES[mm - 1] });
  }
  return out;
}

const idStr = (v) => (v ? String(v) : "");
const round1 = (n) => Math.round(n * 10) / 10;
const pct = (num, den) => (den > 0 ? round1((num / den) * 100) : 0);

// One failing section must never blank the whole dashboard.
async function safe(label, fn, fallback) {
  try {
    return await fn();
  } catch (err) {
    console.error(`MASTER DASHBOARD [${label}] ERROR:`, err.message);
    return fallback;
  }
}

/* ------------------------------------------------------------------ */
/*  Sections                                                           */
/* ------------------------------------------------------------------ */

// Colleges -> branches -> departments -> batches, plus per-college rows.
async function loadStructure() {
  const colleges = await College.find()
    .select("name type status createdAt branches.status branches.teacherIds branches.departments._id branches.departments.name branches.departments.status branches.departments.batches._id")
    .lean();

  let branches = 0;
  let departments = 0;
  let batches = 0;
  const deptNameById = new Map();
  const staffByCollege = new Map();

  for (const c of colleges) {
    let staff = 0;
    for (const b of c.branches || []) {
      branches += 1;
      staff += (b.teacherIds || []).length;
      for (const d of b.departments || []) {
        departments += 1;
        batches += (d.batches || []).length;
        deptNameById.set(idStr(d._id), d.name);
      }
    }
    staffByCollege.set(idStr(c._id), staff);
  }

  return {
    colleges,
    deptNameById,
    staffByCollege,
    summary: {
      colleges: {
        total: colleges.length,
        active: colleges.filter((c) => c.status === "Active").length,
        inactive: colleges.filter((c) => c.status === "Inactive").length,
      },
      branches,
      departments,
      batches,
    },
  };
}

async function loadPeople(structure) {
  const now = istNow();
  const thisMonthStart = monthStart(now.getUTCFullYear(), now.getUTCMonth() + 1);
  const months = lastMonths(6);
  const sixAgo = monthStart(months[0].year, months[0].month);
  const prevMonth = months[months.length - 2];
  const lastMonthStart = prevMonth ? monthStart(prevMonth.year, prevMonth.month) : thisMonthStart;

  const [studentFacet, teacherFacet, directors] = await Promise.all([
    Student.aggregate([
      {
        $facet: {
          status: [{ $group: { _id: "$status", n: { $sum: 1 } } }],
          gender: [{ $group: { _id: "$gender", n: { $sum: 1 } } }],
          thisMonth: [{ $match: { createdAt: { $gte: thisMonthStart } } }, { $count: "n" }],
          lastMonth: [{ $match: { createdAt: { $gte: lastMonthStart, $lt: thisMonthStart } } }, { $count: "n" }],
          byCollege: [{ $group: { _id: "$collegeId", n: { $sum: 1 } } }],
          byDept: [{ $group: { _id: "$departmentId", n: { $sum: 1 } } }],
          monthly: [
            { $match: { createdAt: { $gte: sixAgo } } },
            {
              $group: {
                _id: {
                  y: { $year: { date: "$createdAt", timezone: TZ } },
                  m: { $month: { date: "$createdAt", timezone: TZ } },
                },
                n: { $sum: 1 },
              },
            },
          ],
        },
      },
    ]),
    Teacher.aggregate([
      {
        $facet: {
          status: [{ $group: { _id: "$status", n: { $sum: 1 } } }],
          designation: [{ $group: { _id: "$designation", n: { $sum: 1 } } }],
          thisMonth: [{ $match: { createdAt: { $gte: thisMonthStart } } }, { $count: "n" }],
          monthly: [
            { $match: { createdAt: { $gte: sixAgo } } },
            {
              $group: {
                _id: {
                  y: { $year: { date: "$createdAt", timezone: TZ } },
                  m: { $month: { date: "$createdAt", timezone: TZ } },
                },
                n: { $sum: 1 },
              },
            },
          ],
        },
      },
    ]),
    Director.countDocuments(),
  ]);

  const sf = studentFacet[0] || {};
  const tf = teacherFacet[0] || {};
  const countOf = (arr, key) => (arr || []).find((x) => x._id === key)?.n || 0;
  const sum = (arr) => (arr || []).reduce((s, x) => s + x.n, 0);

  const monthlyMap = (arr) => new Map((arr || []).map((x) => [`${x._id.y}-${x._id.m}`, x.n]));
  const sMonthly = monthlyMap(sf.monthly);
  const tMonthly = monthlyMap(tf.monthly);

  // Programme distribution — merge departments that share a name across colleges.
  const programmeMap = new Map();
  for (const row of sf.byDept || []) {
    const name = structure.deptNameById.get(idStr(row._id)) || "Unassigned";
    programmeMap.set(name, (programmeMap.get(name) || 0) + row.n);
  }
  const programmes = [...programmeMap.entries()]
    .map(([name, students]) => ({ name, students }))
    .sort((a, b) => b.students - a.students)
    .slice(0, 6);

  return {
    people: {
      students: {
        total: sum(sf.status),
        active: countOf(sf.status, "Active"),
        inactive: countOf(sf.status, "Inactive"),
        male: countOf(sf.gender, "Male"),
        female: countOf(sf.gender, "Female"),
        other: countOf(sf.gender, "Other"),
        newThisMonth: sf.thisMonth?.[0]?.n || 0,
        newLastMonth: sf.lastMonth?.[0]?.n || 0,
      },
      staff: {
        total: sum(tf.status),
        active: countOf(tf.status, "Active"),
        inactive: countOf(tf.status, "Inactive"),
        newThisMonth: tf.thisMonth?.[0]?.n || 0,
        byDesignation: (tf.designation || [])
          .filter((d) => d._id)
          .map((d) => ({ name: d._id, count: d.n }))
          .sort((a, b) => b.count - a.count),
      },
      directors,
      enrollmentTrend: months.map((m) => ({
        key: m.key,
        label: m.label,
        students: sMonthly.get(m.key) || 0,
        staff: tMonthly.get(m.key) || 0,
      })),
    },
    programmes,
    studentsByCollege: new Map((sf.byCollege || []).map((x) => [idStr(x._id), x.n])),
  };
}

// Fee billing + receipts -> real revenue.
async function loadRevenue(structure) {
  const months = lastMonths(12);
  const since12 = monthStart(months[0].year, months[0].month);
  const since30 = new Date(Date.now() - 30 * DAY_MS);

  const receiptStages = [
    { $unwind: "$fees" },
    { $unwind: "$fees.items" },
    { $unwind: "$fees.items.receipts" },
    {
      $project: {
        collegeId: 1,
        userId: 1,
        feeType: "$fees.items.feeType",
        amount: "$fees.items.receipts.amount",
        date: "$fees.items.receipts.date",
        status: "$fees.items.receipts.status",
        mode: "$fees.items.receipts.mode",
      },
    },
  ];

  const confirmedMatch = { $match: { status: { $nin: ["Pending Review", "Rejected"] } } };

  const [confirmed, billed, pendingReview, recent] = await Promise.all([
    Student.aggregate([
      ...receiptStages,
      confirmedMatch,
      {
        $facet: {
          monthly: [
            { $match: { date: { $gte: since12 } } },
            {
              $group: {
                _id: {
                  y: { $year: { date: "$date", timezone: TZ } },
                  m: { $month: { date: "$date", timezone: TZ } },
                },
                total: { $sum: "$amount" },
                count: { $sum: 1 },
              },
            },
          ],
          daily: [
            { $match: { date: { $gte: since30 } } },
            { $group: { _id: { $dateToString: { format: "%Y-%m-%d", date: "$date", timezone: TZ } }, total: { $sum: "$amount" } } },
          ],
          byType: [{ $group: { _id: "$feeType", total: { $sum: "$amount" } } }],
          byCollege: [{ $group: { _id: "$collegeId", total: { $sum: "$amount" } } }],
          byMode: [{ $group: { _id: "$mode", total: { $sum: "$amount" }, count: { $sum: 1 } } }],
          overall: [{ $group: { _id: null, total: { $sum: "$amount" }, count: { $sum: 1 } } }],
        },
      },
    ]),
    Student.aggregate([
      { $unwind: "$fees" },
      { $unwind: "$fees.items" },
      {
        $facet: {
          overall: [{ $group: { _id: null, total: { $sum: "$fees.items.amount" } } }],
          byCollege: [{ $group: { _id: "$collegeId", total: { $sum: "$fees.items.amount" } } }],
        },
      },
    ]),
    Student.aggregate([
      ...receiptStages,
      { $match: { status: "Pending Review" } },
      { $group: { _id: null, count: { $sum: 1 }, amount: { $sum: "$amount" } } },
    ]),
    Student.aggregate([
      ...receiptStages,
      { $match: { status: { $ne: "Rejected" } } },
      { $sort: { date: -1 } },
      { $limit: 6 },
      { $lookup: { from: User.collection.name, localField: "userId", foreignField: "_id", as: "u" } },
      { $project: { amount: 1, date: 1, mode: 1, feeType: 1, status: 1, collegeId: 1, name: { $arrayElemAt: ["$u.name", 0] } } },
    ]),
  ]);

  const cf = confirmed[0] || {};
  const bf = billed[0] || {};
  const monthlyMap = new Map((cf.monthly || []).map((x) => [`${x._id.y}-${x._id.m}`, x]));

  const monthly = months.map((m) => ({
    key: m.key,
    label: m.label,
    year: m.year,
    month: m.month,
    collected: monthlyMap.get(m.key)?.total || 0,
    receipts: monthlyMap.get(m.key)?.count || 0,
  }));

  const mtd = monthly[monthly.length - 1]?.collected || 0;
  const lastMonth = monthly[monthly.length - 2]?.collected || 0;
  const deltaPct = lastMonth > 0 ? round1(((mtd - lastMonth) / lastMonth) * 100) : null;

  // Last 30 days, zero-filled.
  const dailyMap = new Map((cf.daily || []).map((x) => [x._id, x.total]));
  const daily = [];
  for (let i = 29; i >= 0; i--) {
    const key = new Date(Date.now() + IST_MS - i * DAY_MS).toISOString().slice(0, 10);
    daily.push({ date: key, total: dailyMap.get(key) || 0 });
  }

  const totalCollected = cf.overall?.[0]?.total || 0;
  const totalBilled = bf.overall?.[0]?.total || 0;

  const collectedByCollege = new Map((cf.byCollege || []).map((x) => [idStr(x._id), x.total]));
  const billedByCollege = new Map((bf.byCollege || []).map((x) => [idStr(x._id), x.total]));

  return {
    revenue: {
      monthly,
      daily,
      mtd,
      lastMonth,
      deltaPct,
      totalCollected,
      totalBilled,
      outstanding: Math.max(totalBilled - totalCollected, 0),
      collectionRate: pct(totalCollected, totalBilled),
      receiptCount: cf.overall?.[0]?.count || 0,
      pendingReview: { count: pendingReview[0]?.count || 0, amount: pendingReview[0]?.amount || 0 },
      byType: (cf.byType || []).map((x) => ({ name: x._id || "Other", total: x.total })).sort((a, b) => b.total - a.total),
      byMode: (cf.byMode || []).map((x) => ({ name: x._id || "Other", total: x.total, count: x.count })).sort((a, b) => b.total - a.total),
      recent: recent.map((r) => ({
        id: `rcpt-${idStr(r._id)}-${r.date?.getTime?.() || 0}`,
        name: r.name || "Student",
        amount: r.amount,
        date: r.date,
        mode: r.mode,
        feeType: r.feeType,
        status: r.status || "Confirmed",
      })),
    },
    collectedByCollege,
    billedByCollege,
  };
}

// Day-status roll-up for the last `days` days from a per-person attendance doc.
async function loadAttendanceTrend(Model, days = 14) {
  const year = istNow().getUTCFullYear();
  const years = [year, year - 1];
  const since = new Date(Date.now() - (days + 1) * DAY_MS);

  const rows = await Model.aggregate([
    { $match: { "years.year": { $in: years } } },
    { $unwind: "$years" },
    { $match: { "years.year": { $in: years } } },
    { $unwind: "$years.months" },
    { $unwind: "$years.months.days" },
    { $match: { "years.months.days.date": { $gte: since } } },
    {
      $group: {
        _id: {
          d: { $dateToString: { format: "%Y-%m-%d", date: "$years.months.days.date", timezone: TZ } },
          s: "$years.months.days.dayStatus",
        },
        n: { $sum: 1 },
      },
    },
  ]);

  const byDay = new Map();
  for (const r of rows) {
    const cur = byDay.get(r._id.d) || {};
    cur[r._id.s] = (cur[r._id.s] || 0) + r.n;
    byDay.set(r._id.d, cur);
  }

  const out = [];
  for (let i = days - 1; i >= 0; i--) {
    const key = new Date(Date.now() + IST_MS - i * DAY_MS).toISOString().slice(0, 10);
    const s = byDay.get(key) || {};
    const present = (s["Present"] || 0) + 0.5 * (s["Half Day"] || 0);
    const absent = (s["Absent"] || 0) + (s["Unpaid Leave"] || 0) + 0.5 * (s["Half Day"] || 0);
    const leave = (s["Paid Leave"] || 0) + (s["Paid Half Day Leave"] || 0);
    const counted = present + absent;
    out.push({
      date: key,
      present: Math.round(present),
      absent: Math.round(absent),
      leave,
      rate: counted > 0 ? round1((present / counted) * 100) : null,
    });
  }

  const withData = out.filter((d) => d.rate !== null);
  const latest = withData[withData.length - 1] || null;
  const last7 = withData.slice(-7);
  const avg7 = last7.length ? round1(last7.reduce((s, d) => s + d.rate, 0) / last7.length) : null;

  return { days: out, latest, avg7 };
}

async function loadPayroll() {
  const months = lastMonths(6);
  const rows = await TeacherPayrollResult.aggregate([
    {
      $group: {
        _id: { y: "$year", m: "$month" },
        net: { $sum: "$netPay" },
        paid: { $sum: "$paidAmount" },
        count: { $sum: 1 },
        paidCount: { $sum: { $cond: [{ $eq: ["$paymentStatus", "Paid"] }, 1, 0] } },
      },
    },
  ]);
  const map = new Map(rows.map((r) => [`${r._id.y}-${r._id.m}`, r]));
  const series = months.map((m) => {
    const r = map.get(m.key);
    return { key: m.key, label: m.label, net: r?.net || 0, paid: r?.paid || 0, count: r?.count || 0, paidCount: r?.paidCount || 0 };
  });
  const current = [...series].reverse().find((s) => s.count > 0) || null;
  return {
    months: series,
    current: current
      ? { ...current, pending: Math.max(current.net - current.paid, 0), paidRate: pct(current.paid, current.net) }
      : null,
  };
}

async function loadApprovals(pendingReceipts) {
  const [studentLeaves, teacherLeave, assignments] = await Promise.all([
    StudentLeave.countDocuments({ status: "Pending" }),
    TeacherLeaveAndBalance.aggregate([
      {
        $project: {
          l: { $size: { $filter: { input: { $ifNull: ["$leaveRequests", []] }, as: "r", cond: { $eq: ["$$r.status", "pending"] } } } },
          p: { $size: { $filter: { input: { $ifNull: ["$permissionRequests", []] }, as: "r", cond: { $eq: ["$$r.status", "pending"] } } } },
        },
      },
      { $group: { _id: null, leaves: { $sum: "$l" }, permissions: { $sum: "$p" } } },
    ]),
    StudentAssignment.aggregate([{ $group: { _id: "$status", n: { $sum: 1 } } }]),
  ]);

  const assignMap = new Map(assignments.map((a) => [a._id, a.n]));
  const staffLeaves = teacherLeave[0]?.leaves || 0;
  const staffPermissions = teacherLeave[0]?.permissions || 0;
  const assignmentsToReview = (assignMap.get("Submitted") || 0) + (assignMap.get("Correction Requested") || 0);

  return {
    approvals: {
      studentLeaves,
      staffLeaves,
      staffPermissions,
      feeReceipts: pendingReceipts,
      assignments: assignmentsToReview,
      total: studentLeaves + staffLeaves + staffPermissions + pendingReceipts + assignmentsToReview,
    },
    assignmentStatus: {
      submitted: assignMap.get("Submitted") || 0,
      approved: assignMap.get("Approved") || 0,
      rejected: assignMap.get("Rejected") || 0,
      correction: assignMap.get("Correction Requested") || 0,
      notSubmitted: assignMap.get("Not Submitted") || 0,
    },
  };
}

async function loadAcademics(assignmentStatus) {
  const [courses, manuals, assessments, progress] = await Promise.all([
    Course.countDocuments(),
    Manual.countDocuments(),
    Assessment.aggregate([{ $group: { _id: "$status", n: { $sum: 1 } } }]),
    StudentSubjectProgress.aggregate([
      {
        $group: {
          _id: null,
          avg: { $avg: "$completionPercentage" },
          tracked: { $sum: 1 },
          completed: { $sum: { $cond: [{ $gte: ["$completionPercentage", 100] }, 1, 0] } },
        },
      },
    ]),
  ]);
  const aMap = new Map(assessments.map((a) => [a._id, a.n]));
  return {
    courses,
    manuals,
    assessments: { published: aMap.get("Published") || 0, draft: aMap.get("Draft") || 0 },
    assignments: assignmentStatus,
    progress: {
      avg: round1(progress[0]?.avg || 0),
      tracked: progress[0]?.tracked || 0,
      completed: progress[0]?.completed || 0,
    },
  };
}

async function loadCrm() {
  const months = lastMonths(6);
  const now = istNow();
  const thisMonthStart = monthStart(now.getUTCFullYear(), now.getUTCMonth() + 1);
  const sixAgo = monthStart(months[0].year, months[0].month);

  const rows = await CrmLead.aggregate([
    {
      $facet: {
        byStatus: [{ $group: { _id: "$status", n: { $sum: 1 } } }],
        bySource: [{ $group: { _id: "$source", n: { $sum: 1 } } }],
        thisMonth: [{ $match: { createdAt: { $gte: thisMonthStart } } }, { $count: "n" }],
        monthly: [
          { $match: { createdAt: { $gte: sixAgo } } },
          {
            $group: {
              _id: {
                y: { $year: { date: "$createdAt", timezone: TZ } },
                m: { $month: { date: "$createdAt", timezone: TZ } },
              },
              n: { $sum: 1 },
            },
          },
        ],
      },
    },
  ]);
  const f = rows[0] || {};
  const byStatus = (f.byStatus || []).map((x) => ({ name: x._id || "New", count: x.n })).sort((a, b) => b.count - a.count);
  const total = byStatus.reduce((s, x) => s + x.count, 0);
  const admitted = byStatus.find((x) => x.name === "Admitted")?.count || 0;
  const lost = byStatus.find((x) => x.name === "Lost")?.count || 0;
  const monthly = new Map((f.monthly || []).map((x) => [`${x._id.y}-${x._id.m}`, x.n]));

  return {
    total,
    thisMonth: f.thisMonth?.[0]?.n || 0,
    admitted,
    open: Math.max(total - admitted - lost, 0),
    conversion: pct(admitted, total),
    byStatus,
    bySource: (f.bySource || []).map((x) => ({ name: x._id || "Other", count: x.n })).sort((a, b) => b.count - a.count).slice(0, 5),
    monthly: months.map((m) => ({ key: m.key, label: m.label, leads: monthly.get(m.key) || 0 })),
  };
}

// Recent platform activity (admissions, new staff, leaves, colleges).
async function loadActivity(structure) {
  const [students, teachers, leaves] = await Promise.all([
    Student.find().sort({ createdAt: -1 }).limit(5).select("userId createdAt").populate("userId", "name").lean(),
    Teacher.find().sort({ createdAt: -1 }).limit(4).select("userId designation createdAt").populate("userId", "name").lean(),
    StudentLeave.find().sort({ createdAt: -1 }).limit(4).select("studentName status createdAt fromDate").lean(),
  ]);

  const items = [];
  for (const s of students) {
    items.push({ id: `stu-${idStr(s._id)}`, type: "admission", title: `${s.userId?.name || "A student"} was enrolled`, time: s.createdAt });
  }
  for (const t of teachers) {
    items.push({ id: `tch-${idStr(t._id)}`, type: "staff", title: `${t.userId?.name || "A staff member"} joined as ${t.designation || "faculty"}`, time: t.createdAt });
  }
  for (const l of leaves) {
    items.push({ id: `lv-${idStr(l._id)}`, type: "leave", title: `Student leave request ${String(l.status || "pending").toLowerCase()}`, time: l.createdAt });
  }
  for (const c of structure.colleges.slice().sort((a, b) => new Date(b.createdAt) - new Date(a.createdAt)).slice(0, 3)) {
    items.push({ id: `col-${idStr(c._id)}`, type: "college", title: `${c.name} onboarded to the platform`, time: c.createdAt });
  }

  return items
    .filter((i) => i.time)
    .sort((a, b) => new Date(b.time) - new Date(a.time))
    .slice(0, 12);
}

/* ------------------------------------------------------------------ */
/*  Sample data — modules that don't exist on the backend yet.         */
/*  Everything under `placements` is clearly flagged `sample: true`    */
/*  so the UI can badge it. Replace once a placement model exists.     */
/* ------------------------------------------------------------------ */

function samplePlacements() {
  return {
    sample: true,
    placed: 184,
    eligible: 246,
    offers: 231,
    companies: 42,
    avgPackageLpa: 4.8,
    highestPackageLpa: 12.5,
    monthly: [
      { label: "May", offers: 18 },
      { label: "Jun", offers: 26 },
      { label: "Jul", offers: 34 },
      { label: "Aug", offers: 52 },
      { label: "Sep", offers: 61 },
      { label: "Oct", offers: 40 },
    ],
    recruiters: [
      { name: "Air India Engineering", offers: 38 },
      { name: "IndiGo", offers: 31 },
      { name: "Taj SATS", offers: 24 },
      { name: "GMR Aero", offers: 19 },
    ],
  };
}

/* ------------------------------------------------------------------ */
/*  GET /api/master-dashboard                                          */
/* ------------------------------------------------------------------ */

export const getMasterDashboard = async (req, res) => {
  try {
    const structure = await loadStructure();

    const [peopleBlock, revenueBlock, studentAtt, staffAtt, payroll, crm, activity] = await Promise.all([
      safe("people", () => loadPeople(structure), null),
      safe("revenue", () => loadRevenue(structure), null),
      safe("studentAttendance", () => loadAttendanceTrend(StudentAttendance, 14), { days: [], latest: null, avg7: null }),
      safe("staffAttendance", () => loadAttendanceTrend(TeacherAttendance, 14), { days: [], latest: null, avg7: null }),
      safe("payroll", () => loadPayroll(), { months: [], current: null }),
      safe("crm", () => loadCrm(), null),
      safe("activity", () => loadActivity(structure), []),
    ]);

    const pendingReceipts = revenueBlock?.revenue?.pendingReview?.count || 0;
    const approvalsBlock = await safe(
      "approvals",
      () => loadApprovals(pendingReceipts),
      { approvals: { studentLeaves: 0, staffLeaves: 0, staffPermissions: 0, feeReceipts: pendingReceipts, assignments: 0, total: pendingReceipts }, assignmentStatus: {} }
    );
    const academics = await safe("academics", () => loadAcademics(approvalsBlock.assignmentStatus), null);

    // Per-college leaderboard rows.
    const studentsByCollege = peopleBlock?.studentsByCollege || new Map();
    const collected = revenueBlock?.collectedByCollege || new Map();
    const billed = revenueBlock?.billedByCollege || new Map();
    const collegeRows = structure.colleges.map((c) => {
      const id = idStr(c._id);
      const col = collected.get(id) || 0;
      const bil = billed.get(id) || 0;
      return {
        id,
        name: c.name,
        type: c.type,
        status: c.status,
        branches: (c.branches || []).length,
        students: studentsByCollege.get(id) || 0,
        staff: structure.staffByCollege.get(id) || 0,
        collected: col,
        billed: bil,
        collectionRate: pct(col, bil),
      };
    });

    return res.status(200).json({
      generatedAt: new Date().toISOString(),
      structure: { ...structure.summary, directors: peopleBlock?.people?.directors || 0 },
      people: peopleBlock?.people || null,
      programmes: peopleBlock?.programmes || [],
      revenue: revenueBlock?.revenue || null,
      colleges: collegeRows,
      attendance: { students: studentAtt, staff: staffAtt },
      payroll,
      approvals: approvalsBlock.approvals,
      academics,
      crm,
      placements: samplePlacements(),
      activity,
    });
  } catch (error) {
    console.error("MASTER DASHBOARD ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};
