import mongoose from "mongoose";

// --------- Early Leaving Policy ---------
const earlyLeavingPolicySchema = new mongoose.Schema(
  {
    enabled: { type: Boolean, default: false },
    allowedEarlyLeavingDays: { type: Number, required: true, min: 0 }, // grace count per cycle before deductions start
    onlyDeductIfEarlierThan: { type: Number, required: true, min: 0 }, // minutes — ignore trivial early-leaves under this
    deductionMode: {
      type: String,
      enum: ["No, use a fixed deduction for early leaving", "Yes, deduct based on how early they left"],
      required: true,
    },
    deductionType: {
      type: String,
      enum: ["Half Day Salary", "Full Day Salary", "1.5x Daily Salary", "Custom Multiplier", "Fixed Daily Rate"],
      required: true,
    },
    amount: { type: Number, required: true, min: 0 }, // multiplier value or fixed ₹ amount, depending on deductionType
  },
  { _id: false }
);

// --------- Late Coming Policy ---------
const lateComingPolicySchema = new mongoose.Schema(
  {
    enabled: { type: Boolean, default: false },
    allowedLateDays: { type: Number, required: true, min: 0 },
    onlyDeductIfLateByMoreThan: { type: Number, required: true, min: 0 }, // minutes
    deductionMode: {
      type: String,
      enum: ["No, use a fixed deduction for late arrival", "Yes, deduct based on how late they arrived"],
      required: true,
    },
    deductionType: {
      type: String,
      enum: ["Half Day Salary", "Full Day Salary", "1.5x Daily Salary", "Custom Multiplier", "Fixed Daily Rate"],
      required: true,
    },
    amount: { type: Number, required: true, min: 0 },
  },
  { _id: false }
);

// --------- Overtime: working-day rate ---------
const workingDaysOvertimeSchema = new mongoose.Schema(
  {
    overtimeConsideredAfter: { type: Number, required: true, min: 0 }, // minutes past shift end before OT counts
    extraHoursPay: {
      type: String,
      enum: ["0.5x Hourly Salary", "1.0x Hourly Salary", "1.5x Hourly Salary", "Custom Multiplier", "Fixed Hourly Rate"],
      required: true,
    },
    amount: { type: Number, required: true, min: 0 },
  },
  { _id: false }
);

// --------- Overtime: week-off / holiday rate ---------
const weekoffAndHolidayOvertimeSchema = new mongoose.Schema(
  {
    publicHolidayPay: {
      type: String,
      enum: ["Half Day Salary", "Full Day Salary", "1.5x Daily Salary", "Custom Multiplier", "Fixed Daily Rate"],
      required: true,
    },
    amountPublicHolidayPay: { type: Number, required: true, min: 0 },
    weekOffPay: {
      type: String,
      enum: ["Half Day Salary", "Full Day Salary", "1.5x Daily Salary", "Custom Multiplier", "Fixed Daily Rate"],
      required: true,
    },
    amountWeekOffPay: { type: Number, required: true, min: 0 },
  },
  { _id: false }
);

const overtimePolicySchema = new mongoose.Schema(
  {
    enabled: { type: Boolean, default: false },
    workingDays: { type: workingDaysOvertimeSchema, default: null },
    weekoffsAndHolidays: { type: weekoffAndHolidayOvertimeSchema, default: null },
  },
  { _id: false }
);

const teacherPenaltyAndOvertimeSchema = new mongoose.Schema(
  {
    teacherId: { type: mongoose.Schema.Types.ObjectId, ref: "Teacher", required: true, unique: true },
    collegeId: { type: mongoose.Schema.Types.ObjectId, ref: "College", required: true },
    branchId: { type: mongoose.Schema.Types.ObjectId, required: true },

    // Each policy carries its own `enabled` flag, so a college can turn on
    // late-coming penalties without being forced to configure overtime or
    // early-leaving too — unlike the reference, none of these three are
    // globally required on the document.
    earlyLeavingPolicy: { type: earlyLeavingPolicySchema, default: null },
    lateComingPolicy: { type: lateComingPolicySchema, default: null },
    overtimePolicy: { type: overtimePolicySchema, default: null },

    creatorId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

const TeacherPenaltyAndOvertime = mongoose.model("TeacherPenaltyAndOvertime", teacherPenaltyAndOvertimeSchema);
export default TeacherPenaltyAndOvertime;