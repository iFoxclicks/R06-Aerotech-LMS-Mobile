import mongoose from "mongoose";

// One record per teacher. Re-used across versions — when the linked
// HRDocument gets a new version, we don't create a new row, we just
// flip `accepted` back to false and bump `requiredVersion`. History of
// past acceptances is kept in `history` for audit purposes.
const acceptanceHistorySchema = new mongoose.Schema(
  {
    documentVersion: { type: Number, required: true },
    acceptedAt: { type: Date, required: true },
    ip: { type: String, default: null },
  },
  { _id: false }
);

const teacherEthicsAcceptanceSchema = new mongoose.Schema(
  {
    teacherId: { type: mongoose.Schema.Types.ObjectId, ref: "Teacher", required: true, unique: true },
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },

    // The HRDocument this acceptance is tracked against (the Code of Ethics doc)
    documentId: { type: mongoose.Schema.Types.ObjectId, ref: "HRDocument", required: true },

    // Whether the teacher has accepted the CURRENT required version
    accepted: { type: Boolean, default: false },
    acceptedAt: { type: Date, default: null },
    acceptedVersion: { type: Number, default: null }, // version they last accepted

    // Version they are currently required to accept (mirrors document.currentVersion
    // at the time this was last synced — see requireEthicsAcceptance middleware)
    requiredVersion: { type: Number, required: true },

    // ---- OTP verification state for the current acceptance attempt ----
    otpCodeHash: { type: String, default: null },
    otpExpiresAt: { type: Date, default: null },
    otpAttempts: { type: Number, default: 0 },
    otpVerifiedForVersion: { type: Number, default: null }, // set once OTP confirmed, cleared on accept

    history: { type: [acceptanceHistorySchema], default: [] },
  },
  { timestamps: true }
);

export default mongoose.model("TeacherEthicsAcceptance", teacherEthicsAcceptanceSchema);