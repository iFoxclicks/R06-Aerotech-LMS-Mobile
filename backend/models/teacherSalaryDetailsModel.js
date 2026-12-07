import mongoose from "mongoose";

// One historical entry — when a salary change becomes effective. Multiple
// rows per teacher over time form the increment trail; payroll processing
// picks whichever row is effective for the month being run.
const effectiveMonthOfChangeSchema = new mongoose.Schema(
  {
    month: { type: Number, required: true, min: 1, max: 12 },
    year: { type: Number, required: true },
  },
  { _id: false }
);

const earningsSchema = new mongoose.Schema(
  {
    head: { type: String, required: true }, // e.g. "Basic", "HRA", "Other Allowance"
    calculation: { type: String, enum: ["On Attendance", "Flat Rate", "Fixed"], required: true },
    amount: { type: Number, required: true },
    deductOnPaidLeave: { type: Boolean, default: false },
    roundHalfDayToFull: { type: Boolean, default: false },
  },
  { _id: false }
);

const deductionSchema = new mongoose.Schema(
  {
    head: { type: String, required: true },
    calculation: { type: String, enum: ["On Attendance", "Flat Rate", "Fixed"], required: true },
    amount: { type: Number, required: true },
  },
  { _id: false }
);

// PF / ESI / Professional Tax — per-teacher, mirrors the compliance shape
// from the reference Employee model.
const complianceSettingSchema = new mongoose.Schema(
  {
    enabled: { type: Boolean, default: false },
    includedInCTC: { type: Boolean, default: true },
    type: { type: String, default: "Statutory" }, // e.g. "Statutory (12%)"
  },
  { _id: false }
);

const complianceConfigurationSchema = new mongoose.Schema(
  {
    pfEmployee: { type: complianceSettingSchema, default: () => ({}) },
    esiEmployee: { type: complianceSettingSchema, default: () => ({}) },
    professionalTax: { type: complianceSettingSchema, default: () => ({}) },
    pfEmployer: { type: complianceSettingSchema, default: () => ({}) },
    esiEmployer: { type: complianceSettingSchema, default: () => ({}) },
  },
  { _id: false }
);

// A standing loan/advance against this teacher. outstandingBalance is
// decremented each month as TeacherPayrollResult records a deduction
// against it — see loanDeductions in the payroll model.
const loanSchema = new mongoose.Schema(
  {
    type: { type: String, enum: ["Salary Advance", "Loan"], default: "Loan" },
    principalAmount: { type: Number, required: true },
    monthlyDeduction: { type: Number, required: true },
    outstandingBalance: { type: Number, required: true },
    issueDate: { type: Date, default: Date.now },
    status: { type: String, enum: ["Active", "Closed", "On Hold"], default: "Active" },
    note: { type: String, trim: true, default: "" },
  },
  { timestamps: true }
);

const teacherSalaryDetailsSchema = new mongoose.Schema(
  {
    teacherId: { type: mongoose.Schema.Types.ObjectId, ref: "Teacher", required: true },
    collegeId: { type: mongoose.Schema.Types.ObjectId, ref: "College", required: true },
    branchId: { type: mongoose.Schema.Types.ObjectId, required: true },

    effectiveMonthOfChange: { type: effectiveMonthOfChangeSchema, required: true },

    salaryType: { type: String, enum: ["Per Year", "Per Month", "Per Day", "Per Hour"], required: true, default: "Per Month" },
    salaryStructure: { type: String, required: true, default: "Custom" },
    templateId: { type: mongoose.Schema.Types.ObjectId, ref: "SalaryTemplate", default: null }, // ← new: null when Custom, set when derived from a template
    calculationBasis: { type: String, enum: ["Calendar Month", "Working Days", "Custom"], default: "Calendar Month" },
    customCalculationDays: { type: Number, min: 1, max: 31, default: 26 },

    CTCAmount: { type: Number, default: 0 },
    yearlyCTCAmount: { type: Number, default: 0 },

    earnings: { type: [earningsSchema], default: [] },
    deductions: { type: [deductionSchema], default: [] },
    compliances: { type: complianceConfigurationSchema, default: () => ({}) },

    // Standing loans/advances against this teacher — outstandingBalance
    // updated as monthly payroll runs deduct against them.
    loans: { type: [loanSchema], default: [] },

    creatorId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

// Fast lookup for "which salary row is effective for teacher X in month/year Y"
teacherSalaryDetailsSchema.index({ teacherId: 1, "effectiveMonthOfChange.year": 1, "effectiveMonthOfChange.month": 1 });

export const TeacherSalaryDetails = mongoose.model("TeacherSalaryDetails", teacherSalaryDetailsSchema);