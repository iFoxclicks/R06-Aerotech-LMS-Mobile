import mongoose from "mongoose";

const MATERIAL_TYPES = ["Video", "PPT", "PDF", "Document"];
const SUBMISSION_STATUSES = ["Pending", "Correction Requested", "Rejected", "Approved"];

// A study material a teacher uploaded for one of their subjects.
// It is NOT part of the course until a master approves it — approval copies it
// into course -> subject -> unit -> materials (the Course Builder data).
const materialSubmissionSchema = new mongoose.Schema(
  {
    teacherId: { type: mongoose.Schema.Types.ObjectId, ref: "Teacher", required: true },
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
    teacherName: { type: String, trim: true },
    collegeId: { type: mongoose.Schema.Types.ObjectId, default: null },
    branchId: { type: mongoose.Schema.Types.ObjectId, default: null },

    // Where it should land once approved
    courseId: { type: mongoose.Schema.Types.ObjectId, ref: "Course", required: true },
    courseName: { type: String, trim: true },
    subjectId: { type: mongoose.Schema.Types.ObjectId, required: true },
    subjectCode: { type: String, trim: true },
    subjectName: { type: String, trim: true },
    // Either an existing unit ...
    unitId: { type: mongoose.Schema.Types.ObjectId, default: null },
    // ... or a unit the teacher proposes (created on approval)
    newUnitName: { type: String, trim: true, default: null },
    unitName: { type: String, trim: true }, // snapshot for display

    type: { type: String, enum: MATERIAL_TYPES, required: true },
    name: { type: String, required: true, trim: true },
    size: { type: String },
    mimeType: { type: String },
    fileUrl: { type: String }, // /uploads/submissions/<userId>/<file> until approved, then the course path
    note: { type: String, trim: true, default: "" }, // teacher -> master

    status: { type: String, enum: SUBMISSION_STATUSES, default: "Pending" },
    reviewNote: { type: String, trim: true, default: "" }, // master -> teacher
    reviewedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
    reviewedByName: { type: String, default: "" },
    reviewedAt: { type: Date, default: null },
    resubmitCount: { type: Number, default: 0 },

    approvedUnitId: { type: mongoose.Schema.Types.ObjectId, default: null },
    approvedMaterialId: { type: mongoose.Schema.Types.ObjectId, default: null },
  },
  { timestamps: true }
);

materialSubmissionSchema.index({ status: 1, createdAt: -1 });
materialSubmissionSchema.index({ userId: 1, subjectId: 1 });

const MaterialSubmission = mongoose.model("MaterialSubmission", materialSubmissionSchema);
export default MaterialSubmission;
export { SUBMISSION_STATUSES };
