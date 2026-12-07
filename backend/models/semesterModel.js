import mongoose from "mongoose";

const semesterSchema = new mongoose.Schema(
  {
    collegeId: { type: mongoose.Schema.Types.ObjectId, ref: "College", required: true },
    branchId: { type: mongoose.Schema.Types.ObjectId, required: true }, // sub-doc id within College.branches

    label: { type: String, required: true, trim: true }, // e.g. "Odd Semester 2026"
    startDate: { type: Date, required: true },
    endDate: { type: Date, required: true },

    status: { type: String, enum: ["Upcoming", "Active", "Completed"], default: "Upcoming" },

    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true }, // creator/last editor
  },
  { timestamps: true }
);

// A branch shouldn't have two semesters with the same label active at once —
// not a hard uniqueness constraint (labels could legitimately repeat across
// years), so left as a plain index for lookup speed rather than unique.
semesterSchema.index({ branchId: 1, startDate: -1 });

const Semester = mongoose.model("Semester", semesterSchema);

export default Semester;