import Teacher from "../models/teacherModel.js";
import College from "../models/collegeModel.js";
import User from "../models/userModel.js";
import { TeacherPayrollResult } from "../models/teacherPayrollResultModel.js";
import { TeacherSalaryDetails } from "../models/teacherSalaryDetailsModel.js";

/* ------------------------------------------------------------------ */
/*  Master Console -> Payroll Overview                                 */
/*  GET /api/master-dashboard/payroll-overview?month=YYYY-MM           */
/*                                                                     */
/*  Read-only. One payload for the selected month: every processed     */
/*  payroll row, staff not yet processed, a 6-month trend, and the     */
/*  previous month's totals (for the up/down chips). The page does all */
/*  filtering and roll-ups in the browser, so filters feel instant.    */
/* ------------------------------------------------------------------ */

const ROW_CAP = 3000;
const idStr = (v) => (v ? String(v) : "");
const n = (v) => Number(v) || 0;
const mk = (y, m) => `${y}-${String(m).padStart(2, "0")}`;
const MONTH_NAMES = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

async function safe(label, fn, fallback) {
  try {
    return await fn();
  } catch (err) {
    console.error(`MASTER PAYROLL OVERVIEW [${label}] ERROR:`, err.message);
    return fallback;
  }
}

function parseMonth(q) {
  const m = /^(\d{4})-(\d{1,2})$/.exec(String(q || ""));
  if (!m) return null;
  const year = Number(m[1]);
  const month = Number(m[2]);
  return month >= 1 && month <= 12 ? { year, month } : null;
}

const prevOf = ({ year, month }) => (month === 1 ? { year: year - 1, month: 12 } : { year, month: month - 1 });

// Shape one payroll document into a lean row.
function toRow(p, teacher, userName, collegeName) {
  const e = p.earnings || {};
  const d = p.deductions || {};
  const a = p.attendance || {};
  const variable =
    n(e.incentiveTotal) + n(e.bonusTotal) + n(e.overtimeTotal) + n(e.workBasisTotal) + n(e.reimbursementTotal) + n(e.otherEarningsTotal);
  const fines = n(d.lateFine) + n(d.earlyFine);
  const loans = n(d.loanDeductionTotal) + n(d.loanRepaymentTotal);
  const statutory = n(d.pf) + n(d.esi) + n(d.professionalTax) + n(d.tds);
  const net = n(p.netPay);
  const paid = n(p.paidAmount);
  return {
    id: idStr(p._id),
    teacherId: idStr(p.teacherId),
    collegeId: idStr(p.collegeId),
    college: collegeName || "-",
    name: userName || "Unknown staff",
    employeeId: teacher?.employeeId || "",
    designation: teacher?.designation || "",
    isHOD: Boolean(teacher?.isHOD),
    photo: teacher?.personal?.staffProfile || null,
    base: n(e.baseSalary),
    allowances: n(e.hra) + n(e.otherAllowance),
    variable,
    incentive: n(e.incentiveTotal) + n(e.bonusTotal),
    overtime: n(e.overtimeTotal),
    gross: n(e.totalEarnings),
    statutory,
    fines,
    loans,
    otherDed: n(d.otherDeductions),
    deductions: n(d.totalDeductions),
    net,
    paid,
    pending: Math.max(0, n(p.pendingAmount) || net - paid),
    paymentStatus: p.paymentStatus || "Pending",
    finalized: Boolean(p.payrollFinalized),
    slipShared: Boolean(p.slipShared),
    employerCost: n(p.employer?.pf) + n(p.employer?.esi),
    payableDays: n(a.payableDays),
    daysInMonth: n(a.daysInMonth),
    unpaidLeaves: n(a.unpaidLeaves),
    processedAt: p.updatedAt || p.payrollDate || null,
  };
}

const totalsOf = (rows) =>
  rows.reduce(
    (t, r) => {
      t.gross += r.gross;
      t.deductions += r.deductions;
      t.net += r.net;
      t.paid += r.paid;
      t.pending += r.pending;
      t.count += 1;
      return t;
    },
    { gross: 0, deductions: 0, net: 0, paid: 0, pending: 0, count: 0 }
  );

export const getMasterPayrollOverview = async (req, res) => {
  try {
    const now = new Date();

    // Which months have any payroll at all (for the month picker).
    const monthDocs = await safe(
      "months",
      () => TeacherPayrollResult.aggregate([{ $group: { _id: { y: "$year", m: "$month" } } }, { $sort: { "_id.y": -1, "_id.m": -1 } }, { $limit: 36 }]),
      []
    );
    const months = monthDocs.map((d) => mk(d._id.y, d._id.m));

    // Selected month: ?month=YYYY-MM, else latest month with data, else this month.
    const picked = parseMonth(req.query.month) || parseMonth(months[0]) || { year: now.getFullYear(), month: now.getMonth() + 1 };
    const key = mk(picked.year, picked.month);
    if (!months.includes(key)) months.unshift(key);
    months.sort().reverse();

    const payrolls = await TeacherPayrollResult.find({ year: picked.year, month: picked.month }).limit(ROW_CAP).lean();

    const teacherIds = payrolls.map((p) => p.teacherId);
    const [teachers, colleges] = await Promise.all([
      Teacher.find({ _id: { $in: teacherIds } }).select("userId employeeId designation isHOD personal.staffProfile").lean(),
      College.find().select("name").lean(),
    ]);
    const users = await User.find({ _id: { $in: teachers.map((t) => t.userId) } }).select("name").lean();

    const teacherMap = new Map(teachers.map((t) => [idStr(t._id), t]));
    const userMap = new Map(users.map((u) => [idStr(u._id), u.name]));
    const collegeMap = new Map(colleges.map((c) => [idStr(c._id), c.name]));

    const rows = payrolls
      .map((p) => {
        const t = teacherMap.get(idStr(p.teacherId));
        return toRow(p, t, userMap.get(idStr(t?.userId)), collegeMap.get(idStr(p.collegeId)));
      })
      .sort((a, b) => b.net - a.net);

    // Active staff with no payroll row for this month yet.
    const unprocessed = await safe(
      "unprocessed",
      async () => {
        const done = new Set(rows.map((r) => r.teacherId));
        const active = await Teacher.find({ status: "Active" }).select("userId collegeId employeeId designation isHOD personal.staffProfile").limit(ROW_CAP).lean();
        const missing = active.filter((t) => !done.has(idStr(t._id)));
        const us = await User.find({ _id: { $in: missing.map((t) => t.userId) } }).select("name").lean();
        const um = new Map(us.map((u) => [idStr(u._id), u.name]));
        const withSalary = new Set(
          (await TeacherSalaryDetails.find({ teacherId: { $in: missing.map((t) => t._id) } }).select("teacherId").lean()).map((s) => idStr(s.teacherId))
        );
        return missing.map((t) => ({
          teacherId: idStr(t._id),
          collegeId: idStr(t.collegeId),
          college: collegeMap.get(idStr(t.collegeId)) || "-",
          name: um.get(idStr(t.userId)) || "Unknown staff",
          employeeId: t.employeeId || "",
          designation: t.designation || "",
          isHOD: Boolean(t.isHOD),
          photo: t.personal?.staffProfile || null,
          hasSalary: withSalary.has(idStr(t._id)),
        }));
      },
      []
    );

    // 6-month trend ending at the selected month (plus prev-month totals for deltas).
    const trendKeys = [];
    let cursor = picked;
    for (let i = 0; i < 6; i++) {
      trendKeys.unshift(cursor);
      cursor = prevOf(cursor);
    }
    const trendAgg = await safe(
      "trend",
      () =>
        TeacherPayrollResult.aggregate([
          { $match: { $or: trendKeys.map((k) => ({ year: k.year, month: k.month })) } },
          {
            $group: {
              _id: { y: "$year", m: "$month" },
              gross: { $sum: "$earnings.totalEarnings" },
              deductions: { $sum: "$deductions.totalDeductions" },
              net: { $sum: "$netPay" },
              paid: { $sum: "$paidAmount" },
              staff: { $sum: 1 },
            },
          },
        ]),
      []
    );
    const aggMap = new Map(trendAgg.map((t) => [mk(t._id.y, t._id.m), t]));
    const trend = trendKeys.map((k) => {
      const t = aggMap.get(mk(k.year, k.month));
      return {
        key: mk(k.year, k.month),
        label: MONTH_NAMES[k.month - 1],
        gross: n(t?.gross),
        deductions: n(t?.deductions),
        net: n(t?.net),
        paid: n(t?.paid),
        staff: n(t?.staff),
      };
    });
    const prev = trend.length > 1 ? trend[trend.length - 2] : null;

    return res.status(200).json({
      month: key,
      months,
      generatedAt: new Date().toISOString(),
      totals: totalsOf(rows),
      prev: prev ? { net: prev.net, gross: prev.gross, deductions: prev.deductions, staff: prev.staff } : null,
      colleges: colleges.map((c) => ({ id: idStr(c._id), name: c.name })),
      rows,
      unprocessed,
      trend,
    });
  } catch (error) {
    console.error("MASTER PAYROLL OVERVIEW ERROR:", error);
    return res.status(500).json({ message: "Could not load payroll overview", error: error.message });
  }
};