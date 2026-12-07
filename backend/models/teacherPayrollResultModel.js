import mongoose from "mongoose";

// One line item recorded against this month's payroll run — covers every
// clickable "Manage X" category in the Earnings and Deductions sections
// (Incentive, Bonus, Reimbursement, Work Basis Payment, Overtime, Other
// Earnings, Loan Debit, Loan Repayment) so the UI can reuse one generic
// modal/shape for all of them instead of a schema per category.
const payLineItemSchema = new mongoose.Schema(
  {
    type: {
      type: String,
      enum: [
        "Incentive",
        "Bonus",
        "Reimbursement",
        "WorkBasisPayment",
        "Overtime",
        "Other",
        "LoanDebit",
        "LoanRepayment",
      ],
      required: true,
    },
    label: { type: String, required: true, trim: true }, // e.g. "Diwali Bonus", "Travel Reimbursement"
    amount: { type: Number, required: true, min: 0 },
    isTaxable: { type: Boolean, default: true },
    note: { type: String, trim: true, default: "" },
    // For attendance-driven types (Overtime), optionally tie the entry to
    // the specific day it was earned on.
    date: { type: Date, default: null },
    addedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
    addedAt: { type: Date, default: Date.now },
  },
  { _id: true }
);

// Records that this month's payroll deducted an installment against one
// of the teacher's loans (loanId refers to TeacherSalaryDetails.loans._id).
const loanDeductionSchema = new mongoose.Schema(
  {
    loanId: { type: mongoose.Schema.Types.ObjectId, required: true },
    amountDeducted: { type: Number, required: true, min: 0 },
  },
  { _id: false }
);

// Attendance-driven fine/overtime entry — one row per flagged day, so the
// "Manage Late Fine" / "Manage Early Fine" / "Manage Overtime Pay" modals
// can show and edit a per-day amount rather than just a lump sum.
const attendanceAdjustmentSchema = new mongoose.Schema(
  {
    date: { type: Date, required: true },
    inTime: { type: String, default: "" }, // display string, e.g. "10:28 AM"
    outTime: { type: String, default: "" },
    status: { type: String, default: "" }, // e.g. "LATE", "EARLY", "OT"
    amount: { type: Number, required: true, default: 0, min: 0 },
    note: { type: String, trim: true, default: "" },
    editedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
  },
  { _id: true }
);

// One payment made toward this payroll run — either an advance given
// before/during the month, or an actual salary payout. Together their
// amounts roll up into paidAmount/pendingAmount below.
const paymentEntrySchema = new mongoose.Schema(
  {
    type: { type: String, enum: ["Advance", "SalaryPayment"], required: true },
    amount: { type: Number, required: true, min: 0 },
    mode: { type: String, trim: true, default: "" }, // e.g. "UPI", "Bank Transfer", "Cash"
    note: { type: String, trim: true, default: "" },
    paidOn: { type: Date, default: Date.now },
    recordedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
  },
  { _id: true }
);

const teacherPayrollResultSchema = new mongoose.Schema(
  {
    teacherId: { type: mongoose.Schema.Types.ObjectId, ref: "Teacher", required: true },
    collegeId: { type: mongoose.Schema.Types.ObjectId, ref: "College", required: true },
    branchId: { type: mongoose.Schema.Types.ObjectId, required: true },
    salaryDetailsId: { type: mongoose.Schema.Types.ObjectId, ref: "TeacherSalaryDetails", required: true }, // which effective salary row this run used

    month: { type: Number, required: true, min: 1, max: 12 },
    year: { type: Number, required: true },
    payPeriodStart: { type: Date, required: true },
    payPeriodEnd: { type: Date, required: true },
    payrollDate: { type: Date, default: Date.now },

    attendance: {
      daysInMonth: { type: Number, default: 0 },
      payableDays: { type: Number, default: 0 },
      presentDays: { type: Number, default: 0 },
      weekOffs: { type: Number, default: 0 },
      holidays: { type: Number, default: 0 },
      paidLeaves: { type: Number, default: 0 },
      unpaidLeaves: { type: Number, default: 0 },
      halfDays: { type: Number, default: 0 },
    },

    earnings: {
      baseSalary: { type: Number, default: 0 },
      hra: { type: Number, default: 0 },
      otherAllowance: { type: Number, default: 0 },
      workBasisTotal: { type: Number, default: 0 },     // sum of lineItems where type === "WorkBasisPayment"
      incentiveTotal: { type: Number, default: 0 },      // sum of lineItems where type === "Incentive"
      bonusTotal: { type: Number, default: 0 },          // sum of lineItems where type === "Bonus"
      reimbursementTotal: { type: Number, default: 0 },  // sum of lineItems where type === "Reimbursement"
      overtimeTotal: { type: Number, default: 0 },       // sum of overtimeAdjustments amounts
      otherEarningsTotal: { type: Number, default: 0 },  // sum of lineItems where type === "Other"
      grossEarned: { type: Number, default: 0 },
      totalEarnings: { type: Number, default: 0 },
    },

    deductions: {
      pf: { type: Number, default: 0 },
      esi: { type: Number, default: 0 },
      professionalTax: { type: Number, default: 0 },
      tds: { type: Number, default: 0 },
      lateFine: { type: Number, default: 0 },            // sum of lateFineAdjustments amounts
      earlyFine: { type: Number, default: 0 },            // sum of earlyFineAdjustments amounts
      loanDeductionTotal: { type: Number, default: 0 },  // sum of loanDeductions (Loan Debit)
      loanRepaymentTotal: { type: Number, default: 0 },  // sum of lineItems where type === "LoanRepayment"
      otherDeductions: { type: Number, default: 0 },
      totalDeductions: { type: Number, default: 0 },
    },

    // Whether each attendance-driven policy was enabled at the time this
    // payroll ran — mirrors TeacherPenaltyAndOvertime.*.enabled so the UI
    // can show the "policy disabled" notice even after settings change later.
    policySnapshot: {
      lateComingEnabled: { type: Boolean, default: false },
      earlyLeavingEnabled: { type: Boolean, default: false },
      overtimeEnabled: { type: Boolean, default: false },
    },

    employer: {
      pf: { type: Number, default: 0 },
      esi: { type: Number, default: 0 },
    },

    // Individual incentive/bonus/reimbursement/work-basis/overtime-lump/
    // other-earnings/loan-debit/loan-repayment entries for this month —
    // the relevant totals above are the sum of these, filtered by type.
    lineItems: { type: [payLineItemSchema], default: [] },

    // Per-day Late Fine adjustments (Manage Late Fine modal).
    lateFineAdjustments: { type: [attendanceAdjustmentSchema], default: [] },
    // Per-day Early Fine adjustments (Manage Early Fine modal).
    earlyFineAdjustments: { type: [attendanceAdjustmentSchema], default: [] },
    // Per-day Overtime adjustments (Manage Overtime Pay modal).
    overtimeAdjustments: { type: [attendanceAdjustmentSchema], default: [] },

    // Which of the teacher's standing loans were deducted this month, and
    // by how much (Manage Loan Debit modal).
    loanDeductions: { type: [loanDeductionSchema], default: [] },

    // Advance Given + Salary Paid history (Manage Advance Given / Manage
    // Salary Paid modals) — paidAmount/pendingAmount below are derived
    // from summing this array's SalaryPayment entries (Advances are
    // tracked separately and typically recovered via loanDeductions/
    // lineItems.LoanRepayment in a later month).
    payments: { type: [paymentEntrySchema], default: [] },

    netPay: { type: Number, required: true },
    paymentStatus: { type: String, enum: ["Pending", "Partial", "Paid"], default: "Pending" },
    paidAmount: { type: Number, default: 0 },
    pendingAmount: { type: Number, default: 0 },

    payrollFinalized: { type: Boolean, default: false },
    slipShared: { type: Boolean, default: false },

    processedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
  },
  { timestamps: true }
);

// One payroll result per teacher per month — prevents double-processing.
teacherPayrollResultSchema.index({ teacherId: 1, month: 1, year: 1 }, { unique: true });

export const TeacherPayrollResult = mongoose.model("TeacherPayrollResult", teacherPayrollResultSchema);