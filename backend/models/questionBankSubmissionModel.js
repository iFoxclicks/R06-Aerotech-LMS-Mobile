import mongoose from "mongoose";

const SUBMISSION_STATUSES = ["Pending", "Correction Requested", "Rejected", "Approved"];
const SOURCES = ["Draft", "Upload"];
const KINDS = ["With Answers", "Questions Only"];
const LEVELS = ["Easy", "Medium", "Hard", "Mixed"];

// A question bank a teacher prepared for one unit of a subject they teach.
// It is NOT part of the course until a master approves it — approval copies the
// file into course -> subject -> unit -> questionBank (what Question Bank &
// Assessments reads). Either an uploaded PDF/Word file, or a draft built in the
// teacher's editor (which is rendered to a PDF before it is sent).
const questionBankSubmissionSchema = new mongoose.Schema(
  {
    teacherId: { type: mongoose.Schema.Types.ObjectId, ref: "Teacher", required: true },
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
    teacherName: { type: String, trim: true },
    collegeId: { type: mongoose.Schema.Types.ObjectId, default: null },
    branchId: { type: mongoose.Schema.Types.ObjectId, default: null },

    // Where it lands once approved
    courseId: { type: mongoose.Schema.Types.ObjectId, ref: "Course", required: true },
    courseName: { type: String, trim: true },
    subjectId: { type: mongoose.Schema.Types.ObjectId, required: true },
    subjectCode: { type: String, trim: true },
    subjectName: { type: String, trim: true },
    unitId: { type: mongoose.Schema.Types.ObjectId, required: true },
    unitName: { type: String, trim: true },

    source: { type: String, enum: SOURCES, required: true },
    kind: { type: String, enum: KINDS, required: true },
    difficulty: { type: String, enum: LEVELS, default: "Mixed" },
    type: { type: String, enum: ["PDF", "Document"], required: true }, // file type
    name: { type: String, required: true, trim: true },
    size: { type: String },
    mimeType: { type: String },
    fileUrl: { type: String }, // /uploads/qb-submissions/<userId>/<file> until approved, then the course path
    note: { type: String, trim: true, default: "" }, // teacher -> master

    // Drafts only: the editor state (so a correction can be re-opened and edited)
    // and the numbers shown to the reviewer.
    draft: { type: mongoose.Schema.Types.Mixed, default: null },
    stats: {
      totalQuestions: { type: Number, default: 0 },
      totalMarks: { type: Number, default: 0 },
      difficulty: {
        Easy: { type: Number, default: 0 },
        Medium: { type: Number, default: 0 },
        Hard: { type: Number, default: 0 },
      },
      sections: {
        type: [
          {
            _id: false,
            type: { type: String },
            marks: Number,
            count: Number,
            eitherOr: Boolean,
          },
        ],
        default: [],
      },
    },

    status: { type: String, enum: SUBMISSION_STATUSES, default: "Pending" },
    reviewNote: { type: String, trim: true, default: "" }, // master -> teacher
    reviewedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
    reviewedByName: { type: String, default: "" },
    reviewedAt: { type: Date, default: null },
    resubmitCount: { type: Number, default: 0 },

    approvedItemId: { type: mongoose.Schema.Types.ObjectId, default: null },
  },
  { timestamps: true }
);

questionBankSubmissionSchema.index({ status: 1, createdAt: -1 });
questionBankSubmissionSchema.index({ userId: 1, subjectId: 1 });

const QuestionBankSubmission = mongoose.model("QuestionBankSubmission", questionBankSubmissionSchema);
export default QuestionBankSubmission;
export { SUBMISSION_STATUSES, SOURCES, KINDS, LEVELS };
