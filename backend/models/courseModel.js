import mongoose from "mongoose";

const MATERIAL_TYPES = ["Video", "PPT", "PDF", "Document"];
const QUESTION_BANK_TYPES = ["PDF", "Document"];
const QUESTION_BANK_KINDS = ["With Answers", "Questions Only"];

// ---- Material ----
const materialSchema = new mongoose.Schema(
  {
    type: { type: String, enum: MATERIAL_TYPES, required: true },
    name: { type: String, required: true, trim: true },
    size: { type: String }, // formatted, e.g. "2.4 MB"
    fileUrl: { type: String }, // storage location once persisted (not just frontend object URL)
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

// ---- Question Bank Item ----
const questionBankItemSchema = new mongoose.Schema(
  {
    type: { type: String, enum: QUESTION_BANK_TYPES, required: true }, // PDF or Document
    kind: { type: String, enum: QUESTION_BANK_KINDS, required: true }, // With Answers / Questions Only
    name: { type: String, required: true, trim: true },
    size: { type: String }, // formatted, e.g. "2.4 MB"
    fileUrl: { type: String }, // storage location once persisted
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

// ---- Unit ----
const unitSchema = new mongoose.Schema(
  {
    name: { type: String, required: true, trim: true },
    materials: { type: [materialSchema], default: [] },
    questionBank: { type: [questionBankItemSchema], default: [] },
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

// ---- Subject ----
const subjectSchema = new mongoose.Schema(
  {
    code: { type: String, required: true, trim: true },
    name: { type: String, required: true, trim: true },
    units: { type: [unitSchema], default: [] },
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

// ---- Semester ----
const semesterSchema = new mongoose.Schema(
  {
    label: { type: String, required: true, trim: true }, // e.g. "Semester I"
    subjects: { type: [subjectSchema], default: [] },
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

// ---- Year ----
const yearSchema = new mongoose.Schema(
  {
    label: { type: String, required: true, trim: true }, // e.g. "Year 1"
    semesters: {
      type: [semesterSchema],
      validate: {
        validator: (v) => v.length >= 1 && v.length <= 2,
        message: "Each year must have between 1 and 2 semesters.",
      },
    },
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

// ---- Course (top-level document) ----
const courseSchema = new mongoose.Schema(
  {
    degreeType: {
      type: String,
      enum: ["B.Sc", "B.A", "B.Com", "B.E / B.Tech", "BBA", "BCA", "M.Sc", "M.A", "MBA", "M.E / M.Tech", "Other"],
      required: true,
    },
    name: { type: String, required: true, trim: true }, // e.g. "B.Sc Aviation"

    totalYears: { type: Number, min: 1, max: 5, required: true },

    years: {
      type: [yearSchema],
      validate: {
        validator: (v) => v.length >= 1 && v.length <= 5,
        message: "A course must have between 1 and 5 years.",
      },
    },

    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

const Course = mongoose.model("Course", courseSchema);

export default Course;
export { MATERIAL_TYPES };