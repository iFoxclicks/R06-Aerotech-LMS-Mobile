import mongoose from "mongoose";

// ---- Leave policy: what's allowed per leave type, per cycle ----
const leavePolicyDetailSchema = new mongoose.Schema(
  {
    leaveTypeId: { type: mongoose.Schema.Types.ObjectId, ref: "LeaveType", required: true },
    allowedLeaves: { type: Number, required: true, min: 0 },      // e.g. 12 casual leaves/year
    carryForwardLeaves: { type: Number, required: true, min: 0 }, // max leaves that roll into next cycle
  },
  { _id: false }
);

// ---- Leave balance: current standing per leave type ----
const leaveBalanceDetailSchema = new mongoose.Schema(
  {
    leaveTypeId: { type: mongoose.Schema.Types.ObjectId, ref: "LeaveType", required: true },
    current: { type: Number, default: 0 }, // Opening + New - Taken, kept live
    taken: { type: Number, default: 0 },   // Taken so far in this cycle
  },
  { _id: false }
);

const leaveRequestSchema = new mongoose.Schema(
  {
    leaveTypeId: { type: mongoose.Schema.Types.ObjectId, ref: "LeaveType", required: true },
    fromDate: { type: Date, required: true },
    toDate: { type: Date, required: true },
    isHalfDay: { type: Boolean, default: false },
    reason: { type: String, required: true },
    documentUrl: { type: String, default: null },
    status: { type: String, enum: ["pending", "approved", "rejected"], default: "pending" },
    requestedAt: { type: Date, default: Date.now },
    decidedAt: { type: Date, default: null },
    decidedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
  },
  { _id: true }
);

// ---- Permission policy: quota for short same-day absences ----
const permissionPolicySchema = new mongoose.Schema(
  {
    cycleType: { type: String, enum: ["Monthly", "Yearly"], default: "Monthly" },
    allowedCount: { type: Number, default: 0, min: 0 },        // e.g. 2 permissions/month
    allowedMinutes: { type: Number, default: 0, min: 0 },      // e.g. 120 total minutes/month, if capped by time instead of count
    maxDurationPerRequestMinutes: { type: Number, default: 300, min: 1 }, // e.g. 5hrs max per single request
  },
  { _id: false }
);

const permissionRequestSchema = new mongoose.Schema(
  {
    date: { type: Date, required: true },
    fromTime: { type: String, required: true }, // "HH:mm" 24hr, e.g. "13:00"
    toTime: { type: String, required: true },   // "HH:mm" 24hr, e.g. "14:00"
    durationMinutes: { type: Number, required: true },
    reason: { type: String, required: true },
    status: { type: String, enum: ["pending", "approved", "rejected"], default: "pending" },
    requestedAt: { type: Date, default: Date.now },
    decidedAt: { type: Date, default: null },
    decidedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
  },
  { _id: true }
);

const teacherLeaveAndBalanceSchema = new mongoose.Schema(
  {
    teacherId: { type: mongoose.Schema.Types.ObjectId, ref: "Teacher", required: true, unique: true },
    collegeId: { type: mongoose.Schema.Types.ObjectId, ref: "College", required: true },
    branchId: { type: mongoose.Schema.Types.ObjectId, required: true },

    // ---- Leave ----
    policyType: { type: String, enum: ["Monthly", "Yearly"], required: true, default: "Monthly" },
    policies: { type: [leavePolicyDetailSchema], default: [] },   // per-leave-type allowance/carry-forward
    balances: { type: [leaveBalanceDetailSchema], default: [] },  // per-leave-type live balance
    leaveRequests: { type: [leaveRequestSchema], default: [] },

    // ---- Permission ----
    permissionPolicy: { type: permissionPolicySchema, default: () => ({}) },
    permissionRequests: { type: [permissionRequestSchema], default: [] },

    lastProcessed: { type: Date, default: Date.now }, // last time carry-forward/reset ran
  },
  { timestamps: true }
);

const TeacherLeaveAndBalance = mongoose.model("TeacherLeaveAndBalance", teacherLeaveAndBalanceSchema);
export default TeacherLeaveAndBalance;