import { TeacherPayrollResult } from "../models/teacherPayrollResultModel.js";
import { TeacherSalaryDetails } from "../models/teacherSalaryDetailsModel.js";
import Teacher from "../models/teacherModel.js";
import TeacherAttendance from "../models/teacherAttendanceModel.js";
import User from "../models/userModel.js";
import SecurityAlert from "../models/securityAlertModel.js";

function requireUser(req, res) {
  const userId = req.authUser?.userId || req.body.userId || req.query.userId;
  if (!userId) {
    res.status(400).json({ message: "userId is required" });
    return null;
  }
  return userId;
}

async function loadActingUser(userId, res) {
  const user = await User.findById(userId);
  if (!user) {
    res.status(404).json({ message: "Acting user not found" });
    return null;
  }
  return user;
}

async function notifyMasters({ actingUser, message }) {
  const masters = await User.find({ $or: [{ role: "master" }, { roles: "master" }] }).select("_id");
  const notifiedRoles = masters.map((m) => m._id.toString());
  await SecurityAlert.create({
    role: actingUser.role,
    userId: actingUser._id,
    name: actingUser.name,
    message,
    notifiedRoles,
  });
}

// Pulls this teacher's attendance summary for one month from TeacherAttendance.
function getMonthAttendanceSummary(attendanceDoc, year, month) {
  const yearNode = (attendanceDoc?.years || []).find((y) => y.year === year);
  const monthNode = yearNode?.months?.find((m) => m.month === month);
  const days = monthNode?.days || [];

  const daysInMonth = new Date(year, month, 0).getDate();
  const summary = { daysInMonth, payableDays: 0, presentDays: 0, weekOffs: 0, holidays: 0, paidLeaves: 0, unpaidLeaves: 0, halfDays: 0 };

  days.forEach((d) => {
    if (d.isWeekOff || d.dayStatus === "Week Off") { 
      summary.weekOffs++; 
      return; 
    }
    if (d.isHoliday || d.dayStatus === "Holiday") { 
      summary.holidays++; 
      return; 
    }
    switch (d.dayStatus) {
      case "Present": summary.presentDays++; break;
      case "Half Day": summary.halfDays++; summary.presentDays += 0.5; break;
      case "Paid Leave": summary.paidLeaves++; break;
      case "Paid Half Day Leave": summary.paidLeaves += 0.5; break;
      case "Absent": summary.unpaidLeaves++; break;
      default: break;
    }
  });

  summary.payableDays = summary.presentDays + summary.paidLeaves + summary.weekOffs + summary.holidays;
  return summary;
}

// Finds the salary row effective for the given month/year.
async function findEffectiveSalary(teacherId, year, month) {
  return TeacherSalaryDetails.findOne({
    teacherId,
    $or: [
      { "effectiveMonthOfChange.year": { $lt: year } },
      { "effectiveMonthOfChange.year": year, "effectiveMonthOfChange.month": { $lte: month } },
    ],
  }).sort({ "effectiveMonthOfChange.year": -1, "effectiveMonthOfChange.month": -1 });
}

function calcEarningAmount(earning, attendance) {
  if (earning.calculation === "Fixed") return earning.amount;
  if (earning.calculation === "Flat Rate") return earning.amount;
  // "On Attendance": pro-rate by payableDays / daysInMonth
  if (attendance.daysInMonth === 0) return 0;
  let payable = attendance.payableDays;
  if (earning.roundHalfDayToFull) payable = Math.round(payable);
  if (earning.deductOnPaidLeave) payable -= attendance.paidLeaves;
  return Math.round((earning.amount * payable) / attendance.daysInMonth);
}

// POST /api/teacher-payroll/process
// Body: { teacherId, month, year, userId }
// Computes and saves (or re-computes, if not yet finalized) one month's
// payroll for a teacher, using their effective salary row + attendance.
export const processPayroll = async (req, res) => {
  try {
    const { teacherId, month, year } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!teacherId || !month || !year) {
      return res.status(400).json({ message: "teacherId, month and year are required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const existing = await TeacherPayrollResult.findOne({ teacherId, month, year });
    // if (existing?.payrollFinalized) {
    //   return res.status(409).json({ message: "Payroll for this month is already finalized" });
    // }

    const salaryDoc = await findEffectiveSalary(teacherId, year, month);
    if (!salaryDoc) return res.status(400).json({ message: "No salary details set up for this teacher yet" });

    const attendanceDoc = await TeacherAttendance.findOne({ teacherId });
    const attendance = getMonthAttendanceSummary(attendanceDoc, year, month);

    // ---- Earnings ----
    let baseSalary = 0, hra = 0, otherAllowance = 0;
    (salaryDoc.earnings || []).forEach((e) => {
      const amt = calcEarningAmount(e, attendance);
      const headLower = e.head.toLowerCase();
      if (headLower.includes("basic")) baseSalary += amt;
      else if (headLower.includes("hra")) hra += amt;
      else otherAllowance += amt;
    });

        // Carry over this month's existing lineItems and attendance adjustments
    // (incentives/bonuses/reimbursements/work-basis/overtime-lump/other/
    // loan-repayment, plus per-day late/early/OT rows) if this is a re-run,
    // so manual additions aren't lost.
    const lineItems = existing?.lineItems || [];
    const lateFineAdjustments = existing?.lateFineAdjustments || [];
    const earlyFineAdjustments = existing?.earlyFineAdjustments || [];
    const overtimeAdjustments = existing?.overtimeAdjustments || [];
    const payments = existing?.payments || [];

    const incentiveTotal = lineItems.filter((l) => l.type === "Incentive").reduce((s, l) => s + l.amount, 0);
    const bonusTotal = lineItems.filter((l) => l.type === "Bonus").reduce((s, l) => s + l.amount, 0);
    const reimbursementTotal = lineItems.filter((l) => l.type === "Reimbursement").reduce((s, l) => s + l.amount, 0);
    const workBasisTotal = lineItems.filter((l) => l.type === "WorkBasisPayment").reduce((s, l) => s + l.amount, 0);
    const otherEarningsTotal = lineItems.filter((l) => l.type === "Other").reduce((s, l) => s + l.amount, 0);
    const loanRepaymentTotal = lineItems.filter((l) => l.type === "LoanRepayment").reduce((s, l) => s + l.amount, 0);
    // Overtime can come from either the lump lineItems entries or the
    // per-day overtimeAdjustments rows — sum both so either UI path works.
    const overtimeLumpTotal = lineItems.filter((l) => l.type === "Overtime").reduce((s, l) => s + l.amount, 0);
    const overtimeAdjustmentTotal = overtimeAdjustments.reduce((s, a) => s + a.amount, 0);
    const overtimeTotal = overtimeLumpTotal + overtimeAdjustmentTotal;

    const grossEarned = baseSalary + hra + otherAllowance;
    const totalEarnings =
      grossEarned + incentiveTotal + bonusTotal + reimbursementTotal + workBasisTotal + otherEarningsTotal + overtimeTotal;

    // ---- Deductions: fixed/flat deduction heads ----
    let otherDeductions = 0;
    (salaryDoc.deductions || []).forEach((d) => {
      if (d.calculation === "On Attendance") {
        otherDeductions += attendance.daysInMonth ? Math.round((d.amount * (attendance.daysInMonth - attendance.payableDays)) / attendance.daysInMonth) : 0;
      } else {
        otherDeductions += d.amount;
      }
    });

        // ---- Compliance deductions ----
        const comp = salaryDoc.compliances || {};
        const pf = comp.pfEmployee?.enabled ? Math.round(baseSalary * 0.12) : 0;
        const esi = comp.esiEmployee?.enabled ? Math.round(grossEarned * 0.0075) : 0;
        const professionalTax = comp.professionalTax?.enabled ? 200 : 0;
        const tds = existing?.deductions?.tds || 0; // not auto-computed yet — carried over / set manually
        const employerPf = comp.pfEmployer?.enabled ? Math.round(baseSalary * 0.12) : 0;
        const employerEsi = comp.esiEmployer?.enabled ? Math.round(grossEarned * 0.0325) : 0;
    
        // ---- Attendance-driven fines: per-day adjustments only get totaled
        // here; the rows themselves are managed via the dedicated endpoint. ----
        const lateFineTotal = lateFineAdjustments.reduce((s, a) => s + a.amount, 0);
        const earlyFineTotal = earlyFineAdjustments.reduce((s, a) => s + a.amount, 0);
    
        // ---- Loan deductions: active loans, up to outstanding balance ----
        const loanDeductions = [];
        let loanDeductionTotal = 0;
        for (const loan of salaryDoc.loans || []) {
          if (loan.status !== "Active" || loan.outstandingBalance <= 0) continue;
          const amt = Math.min(loan.monthlyDeduction, loan.outstandingBalance);
          loanDeductions.push({ loanId: loan._id, amountDeducted: amt });
          loanDeductionTotal += amt;
        }
    
        const totalDeductions =
          pf + esi + professionalTax + tds + otherDeductions + loanDeductionTotal + lateFineTotal + earlyFineTotal + loanRepaymentTotal;
        const netPay = totalEarnings - totalDeductions;
    
        // ---- Payments already recorded (advances / salary paid) ----
        const paidAmount = payments.filter((p) => p.type === "SalaryPayment").reduce((s, p) => s + p.amount, 0) || existing?.paidAmount || 0;

    const payPeriodStart = new Date(Date.UTC(year, month - 1, 1));
    const payPeriodEnd = new Date(Date.UTC(year, month, 0));

    const payrollData = {
      teacherId,
      collegeId: teacher.collegeId,
      branchId: teacher.branchId,
      salaryDetailsId: salaryDoc._id,
      month, year, payPeriodStart, payPeriodEnd,
      attendance,
      earnings: {
        baseSalary, hra, otherAllowance, workBasisTotal, incentiveTotal, bonusTotal,
        reimbursementTotal, overtimeTotal, otherEarningsTotal, grossEarned, totalEarnings,
      },
      deductions: {
        pf, esi, professionalTax, tds, lateFine: lateFineTotal, earlyFine: earlyFineTotal,
        loanDeductionTotal, loanRepaymentTotal, otherDeductions, totalDeductions,
      },
      policySnapshot: {
        lateComingEnabled: Boolean(salaryDoc.penaltySettings?.lateComingPolicy?.enabled ?? existing?.policySnapshot?.lateComingEnabled),
        earlyLeavingEnabled: Boolean(salaryDoc.penaltySettings?.earlyLeavingPolicy?.enabled ?? existing?.policySnapshot?.earlyLeavingEnabled),
        overtimeEnabled: Boolean(salaryDoc.penaltySettings?.overtimePolicy?.enabled ?? existing?.policySnapshot?.overtimeEnabled),
      },
      employer: { pf: employerPf, esi: employerEsi },
      lineItems,
      lateFineAdjustments,
      earlyFineAdjustments,
      overtimeAdjustments,
      loanDeductions,
      payments,
      netPay,
      pendingAmount: netPay - paidAmount,
      paymentStatus: existing?.paymentStatus || "Pending",
      paidAmount,
      processedBy: userId,
      payrollFinalized: false,
    };

    let result;
    if (existing) {
      Object.assign(existing, payrollData);
      result = await existing.save();
    } else {
      result = await TeacherPayrollResult.create(payrollData);
    }

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} processed payroll for ${teacher.userId?.name} — ${month}/${year} (Net Pay ₹${netPay}).`,
    });

    return res.status(200).json(result);
  } catch (error) {
    console.error("PROCESS PAYROLL ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teacher-payroll/:teacherId?month=&year=
export const getPayrollForMonth = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const year = Number(req.query.year) || new Date().getFullYear();
    const month = Number(req.query.month) || new Date().getMonth() + 1;

    const result = await TeacherPayrollResult.findOne({ teacherId, month, year });
    if (!result) return res.status(404).json({ message: "No payroll processed for that month yet" });
    return res.status(200).json(result);
  } catch (error) {
    console.error("GET PAYROLL FOR MONTH ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teacher-payroll/:teacherId/history
export const getPayrollHistory = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const results = await TeacherPayrollResult.find({ teacherId }).sort({ year: -1, month: -1 });
    return res.status(200).json(results);
  } catch (error) {
    console.error("GET PAYROLL HISTORY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teacher-payroll/:payrollId/line-items
// Body: { type, label, amount, isTaxable, note, userId }
// Adds a line item (Incentive/Bonus/Reimbursement/WorkBasisPayment/
// Overtime/Other/LoanRepayment) to a not-yet-finalized month, and
// recomputes the totals affected by line items.
export const addLineItem = async (req, res) => {
  try {
    const { type, label, amount, isTaxable, note } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    const VALID_TYPES = ["Incentive", "Bonus", "Reimbursement", "WorkBasisPayment", "Overtime", "Other", "LoanRepayment"];
    if (!VALID_TYPES.includes(type)) {
      return res.status(400).json({ message: "Invalid line item type" });
    }
    if (!label?.trim() || amount === undefined || amount === null || Number(amount) < 0) {
      return res.status(400).json({ message: "label and a non-negative amount are required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const payroll = await TeacherPayrollResult.findById(req.params.payrollId);
    if (!payroll) return res.status(404).json({ message: "Payroll record not found" });
    // if (payroll.payrollFinalized) return res.status(409).json({ message: "Cannot modify a finalized payroll" });
    payroll.payrollFinalized = false;

    payroll.lineItems.push({
      type, label: label.trim(), amount: Number(amount), isTaxable: isTaxable !== false, note: note || "", addedBy: userId,
    });

    // Recompute totals affected by line items.
    const li = payroll.lineItems;
    payroll.earnings.incentiveTotal = li.filter((l) => l.type === "Incentive").reduce((s, l) => s + l.amount, 0);
    payroll.earnings.bonusTotal = li.filter((l) => l.type === "Bonus").reduce((s, l) => s + l.amount, 0);
    payroll.earnings.reimbursementTotal = li.filter((l) => l.type === "Reimbursement").reduce((s, l) => s + l.amount, 0);
    payroll.earnings.workBasisTotal = li.filter((l) => l.type === "WorkBasisPayment").reduce((s, l) => s + l.amount, 0);
    payroll.earnings.otherEarningsTotal = li.filter((l) => l.type === "Other").reduce((s, l) => s + l.amount, 0);
    const overtimeLumpTotal = li.filter((l) => l.type === "Overtime").reduce((s, l) => s + l.amount, 0);
    const overtimeAdjustmentTotal = (payroll.overtimeAdjustments || []).reduce((s, a) => s + a.amount, 0);
    payroll.earnings.overtimeTotal = overtimeLumpTotal + overtimeAdjustmentTotal;

    payroll.deductions.loanRepaymentTotal = li.filter((l) => l.type === "LoanRepayment").reduce((s, l) => s + l.amount, 0);

    payroll.earnings.totalEarnings =
      payroll.earnings.grossEarned +
      payroll.earnings.incentiveTotal +
      payroll.earnings.bonusTotal +
      payroll.earnings.reimbursementTotal +
      payroll.earnings.workBasisTotal +
      payroll.earnings.otherEarningsTotal +
      payroll.earnings.overtimeTotal;

    payroll.deductions.totalDeductions =
      payroll.deductions.pf +
      payroll.deductions.esi +
      payroll.deductions.professionalTax +
      (payroll.deductions.tds || 0) +
      payroll.deductions.otherDeductions +
      payroll.deductions.loanDeductionTotal +
      (payroll.deductions.lateFine || 0) +
      (payroll.deductions.earlyFine || 0) +
      payroll.deductions.loanRepaymentTotal;

    payroll.netPay = payroll.earnings.totalEarnings - payroll.deductions.totalDeductions;
    payroll.pendingAmount = payroll.netPay - (payroll.paidAmount || 0);

    await payroll.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} added a ${type} of ₹${amount} ("${label.trim()}") to a teacher's ${payroll.month}/${payroll.year} payroll.`,
    });

    return res.status(201).json(payroll);
  } catch (error) {
    console.error("ADD LINE ITEM ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/teacher-payroll/:payrollId/line-items/:lineItemId
// Body: { userId }
// Removes a single line item row (the trash-bin action in the modal) and
// recomputes totals the same way addLineItem does.
export const removeLineItem = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const payroll = await TeacherPayrollResult.findById(req.params.payrollId);
    if (!payroll) return res.status(404).json({ message: "Payroll record not found" });
    // if (payroll.payrollFinalized) return res.status(409).json({ message: "Cannot modify a finalized payroll" });
    payroll.payrollFinalized = false;

    const item = payroll.lineItems.id(req.params.lineItemId);
    if (!item) return res.status(404).json({ message: "Line item not found" });
    const { type, amount, label } = item;
    item.deleteOne();

    const li = payroll.lineItems;
    payroll.earnings.incentiveTotal = li.filter((l) => l.type === "Incentive").reduce((s, l) => s + l.amount, 0);
    payroll.earnings.bonusTotal = li.filter((l) => l.type === "Bonus").reduce((s, l) => s + l.amount, 0);
    payroll.earnings.reimbursementTotal = li.filter((l) => l.type === "Reimbursement").reduce((s, l) => s + l.amount, 0);
    payroll.earnings.workBasisTotal = li.filter((l) => l.type === "WorkBasisPayment").reduce((s, l) => s + l.amount, 0);
    payroll.earnings.otherEarningsTotal = li.filter((l) => l.type === "Other").reduce((s, l) => s + l.amount, 0);
    const overtimeLumpTotal = li.filter((l) => l.type === "Overtime").reduce((s, l) => s + l.amount, 0);
    const overtimeAdjustmentTotal = (payroll.overtimeAdjustments || []).reduce((s, a) => s + a.amount, 0);
    payroll.earnings.overtimeTotal = overtimeLumpTotal + overtimeAdjustmentTotal;
    payroll.deductions.loanRepaymentTotal = li.filter((l) => l.type === "LoanRepayment").reduce((s, l) => s + l.amount, 0);

    payroll.earnings.totalEarnings =
      payroll.earnings.grossEarned +
      payroll.earnings.incentiveTotal +
      payroll.earnings.bonusTotal +
      payroll.earnings.reimbursementTotal +
      payroll.earnings.workBasisTotal +
      payroll.earnings.otherEarningsTotal +
      payroll.earnings.overtimeTotal;

    payroll.deductions.totalDeductions =
      payroll.deductions.pf +
      payroll.deductions.esi +
      payroll.deductions.professionalTax +
      (payroll.deductions.tds || 0) +
      payroll.deductions.otherDeductions +
      payroll.deductions.loanDeductionTotal +
      (payroll.deductions.lateFine || 0) +
      (payroll.deductions.earlyFine || 0) +
      payroll.deductions.loanRepaymentTotal;

    payroll.netPay = payroll.earnings.totalEarnings - payroll.deductions.totalDeductions;
    payroll.pendingAmount = payroll.netPay - (payroll.paidAmount || 0);

    await payroll.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} removed a ${type} of ₹${amount} ("${label}") from a teacher's ${payroll.month}/${payroll.year} payroll.`,
    });

    return res.status(200).json(payroll);
  } catch (error) {
    console.error("REMOVE LINE ITEM ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teacher-payroll/:payrollId/finalize
// Body: { userId }
export const finalizePayroll = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const payroll = await TeacherPayrollResult.findById(req.params.payrollId);
    if (!payroll) return res.status(404).json({ message: "Payroll record not found" });
    // if (payroll.payrollFinalized) return res.status(409).json({ message: "Already finalized" });

    // Deduct loan installments against the salary doc's outstanding balances.
    const salaryDoc = await TeacherSalaryDetails.findById(payroll.salaryDetailsId);
    if (salaryDoc) {
      payroll.loanDeductions.forEach(({ loanId, amountDeducted }) => {
        const loan = salaryDoc.loans.id(loanId);
        if (loan) {
          loan.outstandingBalance = Math.max(0, loan.outstandingBalance - amountDeducted);
          if (loan.outstandingBalance === 0) loan.status = "Closed";
        }
      });
      await salaryDoc.save();
    }

    payroll.payrollFinalized = true;
    await payroll.save();

    const teacher = await Teacher.findById(payroll.teacherId).populate("userId", "name");
    await notifyMasters({
      actingUser,
      message: `${actingUser.name} finalized payroll for ${teacher?.userId?.name || "a teacher"} — ${payroll.month}/${payroll.year}.`,
    });

    return res.status(200).json(payroll);
  } catch (error) {
    console.error("FINALIZE PAYROLL ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teacher-payroll/:payrollId/payment
// Body: { paidAmount, paymentStatus, userId }
export const recordPayment = async (req, res) => {
  try {
    const { paidAmount, paymentStatus } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const payroll = await TeacherPayrollResult.findById(req.params.payrollId);
    if (!payroll) return res.status(404).json({ message: "Payroll record not found" });

    if (paidAmount !== undefined) payroll.paidAmount = paidAmount;
    if (paymentStatus) payroll.paymentStatus = paymentStatus;
    payroll.pendingAmount = Math.max(0, payroll.netPay - (payroll.paidAmount || 0));

    await payroll.save();

    const teacher = await Teacher.findById(payroll.teacherId).populate("userId", "name");
    await notifyMasters({
      actingUser,
      message: `${actingUser.name} recorded a payment of ₹${paidAmount || 0} for ${teacher?.userId?.name || "a teacher"}'s ${payroll.month}/${payroll.year} payroll.`,
    });

    return res.status(200).json(payroll);
  } catch (error) {
    console.error("RECORD PAYMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};


// PATCH /api/teacher-payroll/:payrollId/attendance-adjustments
// Body: { field, rows, userId }
// field: "lateFineAdjustments" | "earlyFineAdjustments" | "overtimeAdjustments"
// rows: [{ date, inTime, outTime, status, amount, note }, ...] — full
// replacement of that array for this payroll (matches the "Save & Update"
// bulk-save behavior in the Manage Late/Early Fine and Overtime modals).
export const updateAttendanceAdjustments = async (req, res) => {
  try {
    const { field, rows } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    const VALID_FIELDS = ["lateFineAdjustments", "earlyFineAdjustments", "overtimeAdjustments"];
    if (!VALID_FIELDS.includes(field)) {
      return res.status(400).json({ message: "Invalid adjustment field" });
    }
    if (!Array.isArray(rows) || rows.some((r) => Number(r.amount) < 0)) {
      return res.status(400).json({ message: "rows must be an array with non-negative amounts" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const payroll = await TeacherPayrollResult.findById(req.params.payrollId);
    if (!payroll) return res.status(404).json({ message: "Payroll record not found" });
    // if (payroll.payrollFinalized) return res.status(409).json({ message: "Cannot modify a finalized payroll" });
    payroll.payrollFinalized = false;

    payroll[field] = rows.map((r) => ({ ...r, editedBy: userId }));

    const total = payroll[field].reduce((s, r) => s + Number(r.amount || 0), 0);
    if (field === "lateFineAdjustments") payroll.deductions.lateFine = total;
    if (field === "earlyFineAdjustments") payroll.deductions.earlyFine = total;
    if (field === "overtimeAdjustments") {
      const overtimeLumpTotal = payroll.lineItems.filter((l) => l.type === "Overtime").reduce((s, l) => s + l.amount, 0);
      payroll.earnings.overtimeTotal = overtimeLumpTotal + total;
    }

    payroll.earnings.totalEarnings =
      payroll.earnings.grossEarned +
      payroll.earnings.incentiveTotal +
      payroll.earnings.bonusTotal +
      payroll.earnings.reimbursementTotal +
      payroll.earnings.workBasisTotal +
      payroll.earnings.otherEarningsTotal +
      payroll.earnings.overtimeTotal;

    payroll.deductions.totalDeductions =
      payroll.deductions.pf +
      payroll.deductions.esi +
      payroll.deductions.professionalTax +
      (payroll.deductions.tds || 0) +
      payroll.deductions.otherDeductions +
      payroll.deductions.loanDeductionTotal +
      (payroll.deductions.lateFine || 0) +
      (payroll.deductions.earlyFine || 0) +
      payroll.deductions.loanRepaymentTotal;

    payroll.netPay = payroll.earnings.totalEarnings - payroll.deductions.totalDeductions;
    payroll.pendingAmount = payroll.netPay - (payroll.paidAmount || 0);

    await payroll.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated ${field} for a teacher's ${payroll.month}/${payroll.year} payroll.`,
    });

    return res.status(200).json(payroll);
  } catch (error) {
    console.error("UPDATE ATTENDANCE ADJUSTMENTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};


// POST /api/teacher-payroll/:payrollId/payments
// Body: { type, amount, mode, note, userId }
// type: "Advance" | "SalaryPayment"
export const addPayment = async (req, res) => {
  try {
    const { type, amount, mode, note } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    if (!["Advance", "SalaryPayment"].includes(type)) {
      return res.status(400).json({ message: "Invalid payment type" });
    }
    if (amount === undefined || amount === null || Number(amount) < 0) {
      return res.status(400).json({ message: "A non-negative amount is required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const payroll = await TeacherPayrollResult.findById(req.params.payrollId);
    if (!payroll) return res.status(404).json({ message: "Payroll record not found" });

    payroll.payments.push({ type, amount: Number(amount), mode: mode || "", note: note || "", recordedBy: userId });

    payroll.paidAmount = payroll.payments.filter((p) => p.type === "SalaryPayment").reduce((s, p) => s + p.amount, 0);
    payroll.pendingAmount = Math.max(0, payroll.netPay - payroll.paidAmount);
    payroll.paymentStatus = payroll.pendingAmount === 0 ? "Paid" : payroll.paidAmount > 0 ? "Partial" : "Pending";

    await payroll.save();

    const teacher = await Teacher.findById(payroll.teacherId).populate("userId", "name");
    await notifyMasters({
      actingUser,
      message: `${actingUser.name} recorded a ${type} of ₹${amount} for ${teacher?.userId?.name || "a teacher"}'s ${payroll.month}/${payroll.year} payroll.`,
    });

    return res.status(201).json(payroll);
  } catch (error) {
    console.error("ADD PAYMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};