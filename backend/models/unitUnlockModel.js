import mongoose from "mongoose";

/**
 * Teacher-controlled "unit started" state, scoped to a class/section —
 * NOT per-student. When a teacher starts Unit N for a section, it becomes
 * visible/attemptable for every student in that section, subject to each
 * student's own sequential-completion gate (see StudentUnitProgress).
 *
 * One doc per (sectionId, subjectId, unitId).
 */
const unitUnlockSchema = new mongoose.Schema(
  {
    collegeId: { type: mongoose.Schema.Types.ObjectId, ref: "College", required: true },
    branchId: { type: mongoose.Schema.Types.ObjectId, required: true },
    departmentId: { type: mongoose.Schema.Types.ObjectId, required: true },
    batchId: { type: mongoose.Schema.Types.ObjectId, required: true },
    sectionId: { type: mongoose.Schema.Types.ObjectId, required: true },

    courseId: { type: mongoose.Schema.Types.ObjectId, ref: "Course", required: true },
    subjectId: { type: mongoose.Schema.Types.ObjectId, required: true },
    unitId: { type: mongoose.Schema.Types.ObjectId, required: true },
    unitOrder: { type: Number, required: true, min: 1 }, // position within subject.units, for sequencing checks

    startedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true }, // teacher
    startedAt: { type: Date, default: Date.now },
    status: { type: String, enum: ["Active", "Closed"], default: "Active" },
  },
  { timestamps: true }
);

unitUnlockSchema.index({ sectionId: 1, subjectId: 1, unitId: 1 }, { unique: true });

const UnitUnlock = mongoose.model("UnitUnlock", unitUnlockSchema);

export default UnitUnlock;