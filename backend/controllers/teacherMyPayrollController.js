import { TeacherPayrollResult } from "../models/teacherPayrollResultModel.js";
import { TeacherSalaryDetails } from "../models/teacherSalaryDetailsModel.js";
import TeacherAttendance from "../models/teacherAttendanceModel.js";
import TeacherLeaveAndBalance from "../models/teacherLeaveAndBalanceModel.js";
import LeaveType from "../models/leaveTypeModel.js";
import College from "../models/collegeModel.js";
import User from "../models/userModel.js";
import { resolveTeacher } from "../utils/teacherPlacements.js";

/* ------------------------------------------------------------------ */
/*  Teacher self-service payroll                                       */
/*                                                                     */
/*  Everything here is scoped to the LOGGED-IN teacher (taken from the */
/*  JWT, never from the URL) and only ever exposes payrolls the        */
/*  master/director has CONFIRMED (payrollFinalized === true).         */
/*  Drafts / "month in progress" are never returned.                   */
/* ------------------------------------------------------------------ */

const sum = (arr, fn = (x) => x) => (arr || []).reduce((s, x) => s + (Number(fn(x)) || 0), 0);

// Full monthly salary of a salary row = sum of its earning heads (same as the master payroll screen).
function monthlyGrossOf(row) {
  const fromHeads = sum(row.earnings, (e) => e.amount);
  if (fromHeads > 0) return fromHeads;
  if (row.salaryType === "Per Month") return Number(row.CTCAmount) || 0;
  return 0;
}

async function loadMyTeacher(req, res) {
  const userId = req.authUser?.userId;
  if (!userId) {
    res.status(401).json({ message: "Not authenticated" });
    return null;
  }
  const teacher = await resolveTeacher(userId, req, ["userId", "name email phone"]);
  if (!teacher) {
    res.status(404).json({ message: "Teacher record not found" });
    return null;
  }
  return teacher;
}

async function teacherHeader(teacher) {
  const college = await College.findById(teacher.collegeId).select("name");
  return {
    _id: teacher._id,
    name: teacher.userId?.name || "",
    email: teacher.userId?.email || "",
    employeeId: teacher.employeeId || "",
    designation: teacher.designation || "",
    dateOfJoining: teacher.dateOfJoining || teacher.createdAt || null,
    collegeName: college?.name || "",
  };
}

// Light row for the month list.
function monthRow(p) {
  const e = p.earnings || {};
  const d = p.deductions || {};
  return {
    _id: p._id,
    month: p.month,
    year: p.year,
    grossEarned: e.grossEarned || 0,
    totalEarnings: e.totalEarnings || 0,
    totalDeductions: d.totalDeductions || 0,
    netPay: p.netPay || 0,
    paidAmount: p.paidAmount || 0,
    pendingAmount: p.pendingAmount || 0,
    paymentStatus: p.paymentStatus || "Pending",
    presentDays: p.attendance?.presentDays || 0,
    payableDays: p.attendance?.payableDays || 0,
    daysInMonth: p.attendance?.daysInMonth || 0,
    extras: (e.incentiveTotal || 0) + (e.bonusTotal || 0) + (e.reimbursementTotal || 0) + (e.workBasisTotal || 0) + (e.otherEarningsTotal || 0),
    overtime: e.overtimeTotal || 0,
    fines: (d.lateFine || 0) + (d.earlyFine || 0),
  };
}

// GET /api/teacher-payroll/me/overview
export const getMyPayrollOverview = async (req, res) => {
  try {
    const teacher = await loadMyTeacher(req, res);
    if (!teacher) return;

    const [header, salaryRows, payrolls] = await Promise.all([
      teacherHeader(teacher),
      TeacherSalaryDetails.find({ teacherId: teacher._id }).sort({ "effectiveMonthOfChange.year": 1, "effectiveMonthOfChange.month": 1 }),
      TeacherPayrollResult.find({ teacherId: teacher._id, payrollFinalized: true }).sort({ year: -1, month: -1 }),
    ]);

    // ---- Salary journey (joining -> every revision) ----
    let prev = null;
    const salaryJourney = salaryRows.map((row) => {
      const gross = monthlyGrossOf(row);
      const change = prev == null ? 0 : gross - prev;
      const changePct = prev ? Math.round((change / prev) * 1000) / 10 : 0;
      const item = {
        _id: row._id,
        month: row.effectiveMonthOfChange.month,
        year: row.effectiveMonthOfChange.year,
        monthlyGross: gross,
        ctc: row.CTCAmount || 0,
        salaryType: row.salaryType,
        change,
        changePct,
        isFirst: prev == null,
      };
      prev = gross;
      return item;
    });

    // ---- Standing loans / advances across all salary rows ----
    const loans = [];
    salaryRows.forEach((row) =>
      (row.loans || []).forEach((l) =>
        loans.push({
          _id: l._id,
          type: l.type,
          principalAmount: l.principalAmount,
          monthlyDeduction: l.monthlyDeduction,
          outstandingBalance: l.outstandingBalance,
          issueDate: l.issueDate,
          status: l.status,
          note: l.note || "",
        })
      )
    );
    loans.sort((a, b) => new Date(b.issueDate) - new Date(a.issueDate));

    const now = new Date();
    const thisYear = now.getFullYear();
    const ytd = payrolls.filter((p) => p.year === thisYear);

    return res.status(200).json({
      teacher: header,
      salaryJourney,
      currentMonthlySalary: salaryJourney.length ? salaryJourney[salaryJourney.length - 1].monthlyGross : 0,
      loans,
      months: payrolls.map(monthRow),
      totals: {
        monthsProcessed: payrolls.length,
        lifetimeNet: sum(payrolls, (p) => p.netPay),
        ytdYear: thisYear,
        ytdNet: sum(ytd, (p) => p.netPay),
        ytdEarnings: sum(ytd, (p) => p.earnings?.totalEarnings),
        ytdDeductions: sum(ytd, (p) => p.deductions?.totalDeductions),
        outstandingLoan: sum(loans.filter((l) => l.status !== "Closed"), (l) => l.outstandingBalance),
      },
    });
  } catch (error) {
    console.error("GET MY PAYROLL OVERVIEW ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// Day status -> the small set the UI draws.
function dayKind(d) {
  if (d.isWeekOff || d.dayStatus === "Week Off") return "weekoff";
  if (d.isHoliday || d.dayStatus === "Holiday") return "holiday";
  switch (d.dayStatus) {
    case "Present": return "present";
    case "Half Day": return "half";
    case "Paid Leave":
    case "Paid Half Day Leave": return "paidLeave";
    case "Absent":
    case "Unpaid Leave": return "absent";
    default: return "none";
  }
}

function buildCalendar({ attendanceDoc, year, month, joinDate, permissionDays }) {
  const yearNode = (attendanceDoc?.years || []).find((y) => y.year === year);
  const monthNode = yearNode?.months?.find((m) => m.month === month);
  const byDay = new Map();
  (monthNode?.days || []).forEach((d) => byDay.set(new Date(d.date).getUTCDate(), d));

  const daysInMonth = new Date(year, month, 0).getDate();
  const today = new Date();
  const todayKey = Date.UTC(today.getFullYear(), today.getMonth(), today.getDate());
  const joinKey = joinDate ? Date.UTC(new Date(joinDate).getFullYear(), new Date(joinDate).getMonth(), new Date(joinDate).getDate()) : null;

  const days = [];
  let lateDays = 0;
  let earlyDays = 0;
  for (let n = 1; n <= daysInMonth; n++) {
    const key = Date.UTC(year, month - 1, n);
    const rec = byDay.get(n);
    let kind = rec ? dayKind(rec) : "none";
    if (!rec && key > todayKey) kind = "future";
    if (!rec && joinKey && key < joinKey) kind = "beforeJoin";

    const periods = rec?.periods || [];
    const isLate = Boolean(
      rec &&
        (rec.dayPunchIn?.status === "Late" ||
          periods.some((p) => p.status === "Late" || p.punchIn?.status === "Late" || (p.minutesLate || 0) > 0))
    );
    const isEarly = Boolean(rec && periods.some((p) => p.punchOut?.status === "Early"));
    if (isLate) lateDays++;
    if (isEarly) earlyDays++;

    const firstIn = rec?.dayPunchIn?.time || periods.find((p) => p.punchIn?.time)?.punchIn?.time || null;
    const lastOut = [...periods].reverse().find((p) => p.punchOut?.time)?.punchOut?.time || null;
    const hasPermission = permissionDays.has(n) || periods.some((p) => p.status === "Permission");

    days.push({
      day: n,
      weekday: new Date(Date.UTC(year, month - 1, n)).getUTCDay(),
      kind,
      label: rec?.dayStatus || "",
      late: isLate,
      early: isEarly,
      permission: hasPermission,
      inTime: firstIn,
      outTime: lastOut,
      remarks: rec?.remarks || "",
    });
  }
  return { days, lateDays, earlyDays };
}

// GET /api/teacher-payroll/me/:year/:month
export const getMyPayslip = async (req, res) => {
  try {
    const teacher = await loadMyTeacher(req, res);
    if (!teacher) return;

    const year = Number(req.params.year);
    const month = Number(req.params.month);
    if (!year || !month || month < 1 || month > 12) {
      return res.status(400).json({ message: "Valid year and month are required" });
    }

    const payroll = await TeacherPayrollResult.findOne({ teacherId: teacher._id, year, month });
    // Same message whether it doesn't exist or isn't confirmed yet — a draft is never revealed.
    if (!payroll || !payroll.payrollFinalized) {
      return res.status(404).json({ message: "Payslip not available yet — it appears once your payroll is processed." });
    }

    const prevMonth = month === 1 ? 12 : month - 1;
    const prevYear = month === 1 ? year - 1 : year;

    const [header, attendanceDoc, leaveDoc, salaryRow, prevPayroll, processor] = await Promise.all([
      teacherHeader(teacher),
      TeacherAttendance.findOne({ teacherId: teacher._id }),
      TeacherLeaveAndBalance.findOne({ teacherId: teacher._id }),
      TeacherSalaryDetails.findById(payroll.salaryDetailsId),
      TeacherPayrollResult.findOne({ teacherId: teacher._id, year: prevYear, month: prevMonth, payrollFinalized: true }),
      payroll.processedBy ? User.findById(payroll.processedBy).select("name") : null,
    ]);

    const monthStart = new Date(Date.UTC(year, month - 1, 1));
    const monthEnd = new Date(Date.UTC(year, month, 1));
    const inMonth = (d) => d && new Date(d) >= monthStart && new Date(d) < monthEnd;

    // ---- Approved permissions this month ----
    const permissions = (leaveDoc?.permissionRequests || [])
      .filter((r) => r.status === "approved" && inMonth(r.date))
      .map((r) => ({ date: r.date, fromTime: r.fromTime, toTime: r.toTime, durationMinutes: r.durationMinutes, reason: r.reason }));
    const permissionDays = new Set(permissions.map((p) => new Date(p.date).getUTCDate()));

    // ---- Approved leaves overlapping this month (with leave-type name) ----
    const leaveTypeIds = [...new Set((leaveDoc?.leaveRequests || []).map((r) => String(r.leaveTypeId)))];
    const leaveTypes = leaveTypeIds.length ? await LeaveType.find({ _id: { $in: leaveTypeIds } }).select("name") : [];
    const ltName = new Map(leaveTypes.map((t) => [String(t._id), t.name]));
    const leaves = (leaveDoc?.leaveRequests || [])
      .filter((r) => r.status === "approved" && new Date(r.fromDate) < monthEnd && new Date(r.toDate) >= monthStart)
      .map((r) => ({
        typeName: ltName.get(String(r.leaveTypeId)) || "Leave",
        fromDate: r.fromDate,
        toDate: r.toDate,
        isHalfDay: r.isHalfDay,
        reason: r.reason,
      }));

    const { days, lateDays, earlyDays } = buildCalendar({
      attendanceDoc, year, month, joinDate: header.dateOfJoining, permissionDays,
    });

    // ---- Loans / advances ----
    const loanById = new Map((salaryRow?.loans || []).map((l) => [String(l._id), l]));
    const loanDeductions = (payroll.loanDeductions || []).map((ld) => {
      const loan = loanById.get(String(ld.loanId));
      return {
        loanId: ld.loanId,
        amountDeducted: ld.amountDeducted,
        type: loan?.type || "Loan",
        principalAmount: loan?.principalAmount || 0,
        balanceAfter: loan?.outstandingBalance ?? null,
      };
    });
    const loansIssued = (salaryRow?.loans || [])
      .filter((l) => inMonth(l.issueDate))
      .map((l) => ({ type: l.type, principalAmount: l.principalAmount, monthlyDeduction: l.monthlyDeduction, issueDate: l.issueDate, note: l.note || "" }));

    const advances = (payroll.payments || [])
      .filter((p) => p.type === "Advance")
      .map((p) => ({ amount: p.amount, mode: p.mode, note: p.note, paidOn: p.paidOn }));
    const salaryPayments = (payroll.payments || [])
      .filter((p) => p.type === "SalaryPayment")
      .map((p) => ({ amount: p.amount, mode: p.mode, note: p.note, paidOn: p.paidOn }));

    const pickItems = (types) =>
      (payroll.lineItems || [])
        .filter((l) => types.includes(l.type))
        .map((l) => ({ type: l.type, label: l.label, amount: l.amount, note: l.note || "", date: l.date, addedAt: l.addedAt }));

    const adj = (rows) =>
      (rows || []).map((r) => ({ date: r.date, inTime: r.inTime, outTime: r.outTime, status: r.status, amount: r.amount, note: r.note || "" }));

    const p = payroll.toObject();
    return res.status(200).json({
      teacher: header,
      period: { month, year },
      payroll: {
        _id: p._id,
        payrollDate: p.payrollDate,
        processedByName: processor?.name || "",
        attendance: p.attendance,
        earnings: p.earnings,
        deductions: p.deductions,
        netPay: p.netPay,
        paymentStatus: p.paymentStatus,
        paidAmount: p.paidAmount,
        pendingAmount: p.pendingAmount,
        updatedAt: p.updatedAt,
      },
      salary: {
        monthlyGross: salaryRow ? monthlyGrossOf(salaryRow) : 0,
        heads: (salaryRow?.earnings || []).map((e) => ({ head: e.head, amount: e.amount, calculation: e.calculation })),
        effectiveMonth: salaryRow?.effectiveMonthOfChange || null,
      },
      calendar: { days, lateDays, earlyDays },
      permissions,
      leaves,
      lateFines: adj(p.lateFineAdjustments),
      earlyFines: adj(p.earlyFineAdjustments),
      overtime: adj(p.overtimeAdjustments),
      earningItems: pickItems(["Incentive", "Bonus", "Reimbursement", "WorkBasisPayment", "Other", "Overtime"]),
      loanRepaymentItems: pickItems(["LoanRepayment"]),
      loanDeductions,
      loansIssued,
      advances,
      salaryPayments,
      previous: prevPayroll
        ? {
            month: prevMonth,
            year: prevYear,
            netPay: prevPayroll.netPay,
            totalEarnings: prevPayroll.earnings?.totalEarnings || 0,
            totalDeductions: prevPayroll.deductions?.totalDeductions || 0,
            incentive: prevPayroll.earnings?.incentiveTotal || 0,
            bonus: prevPayroll.earnings?.bonusTotal || 0,
            reimbursement: prevPayroll.earnings?.reimbursementTotal || 0,
            overtime: prevPayroll.earnings?.overtimeTotal || 0,
            fines: (prevPayroll.deductions?.lateFine || 0) + (prevPayroll.deductions?.earlyFine || 0),
            presentDays: prevPayroll.attendance?.presentDays || 0,
            advances: sum((prevPayroll.payments || []).filter((x) => x.type === "Advance"), (x) => x.amount),
          }
        : null,
    });
  } catch (error) {
    console.error("GET MY PAYSLIP ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};
