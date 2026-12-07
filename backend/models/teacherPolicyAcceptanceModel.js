import mongoose from "mongoose";

// Generic "teacher must read + OTP-sign this HR document" record.
// One row per (teacher, roleTag). The Code of Ethics keeps its own model; this
// one serves every NEW mandatory document (Daily Reporting Guidelines, ...).
const historySchema = new mongoose.Schema(
  {
    documentVersion: { type: Number, required: true },
    acceptedAt: { type: Date, required: true },
    ip: { type: String, default: null },
  },
  { _id: false }
);

const schema = new mongoose.Schema(
  {
    teacherId: { type: mongoose.Schema.Types.ObjectId, ref: "Teacher", required: true },
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
    roleTag: { type: String, required: true }, // e.g. "daily_reporting_guidelines"
    documentId: { type: mongoose.Schema.Types.ObjectId, ref: "HRDocument", required: true },

    accepted: { type: Boolean, default: false },
    acceptedAt: { type: Date, default: null },
    acceptedVersion: { type: Number, default: null },
    requiredVersion: { type: Number, required: true },

    otpCodeHash: { type: String, default: null },
    otpExpiresAt: { type: Date, default: null },
    otpAttempts: { type: Number, default: 0 },
    otpVerifiedForVersion: { type: Number, default: null },

    history: { type: [historySchema], default: [] },
  },
  { timestamps: true }
);

schema.index({ teacherId: 1, roleTag: 1 }, { unique: true });
schema.index({ userId: 1, roleTag: 1 });

export default mongoose.model("TeacherPolicyAcceptance", schema);
