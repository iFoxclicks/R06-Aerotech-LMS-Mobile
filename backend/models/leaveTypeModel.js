import mongoose from "mongoose";

const leaveTypeSchema = new mongoose.Schema(
  {
    collegeId: { type: mongoose.Schema.Types.ObjectId, ref: "College", required: true, index: true },
    // Display name shown in UI, e.g. "Casual Leave", "Sick Leave", "Birthday Leave"
    name: { type: String, required: true, trim: true },
    // Marks system defaults — every college gets CASUAL and SICK rows
    // auto-created; anything else a college adds is CUSTOM.
    code: { type: String, enum: ["CASUAL", "SICK", "CUSTOM"], default: "CUSTOM" },
    isActive: { type: Boolean, default: true },
    isSystemDefault: { type: Boolean, default: false }, // true for the auto-created Casual/Sick rows — blocks deletion
  },
  { timestamps: true }
);

// A college cannot have two leave types with the same name
leaveTypeSchema.index({ collegeId: 1, name: 1 }, { unique: true });

const LeaveType = mongoose.model("LeaveType", leaveTypeSchema);
export default LeaveType;