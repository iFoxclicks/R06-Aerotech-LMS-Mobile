import mongoose from "mongoose";

const studentRemarkSchema = new mongoose.Schema(
  {
    studentId: { type: mongoose.Schema.Types.ObjectId, ref: "Student", required: true, index: true },
    studentUserId: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
    collegeId: { type: mongoose.Schema.Types.ObjectId, ref: "College", required: true },
    branchId: { type: mongoose.Schema.Types.ObjectId, default: null },
    classId: { type: mongoose.Schema.Types.ObjectId, default: null },
    yearNumber: { type: Number, default: null },

    teacherId: { type: mongoose.Schema.Types.ObjectId, ref: "Teacher", required: true, index: true },
    teacherUserId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
    teacherName: { type: String, trim: true },
    // How the teacher is related to this student at the time of writing
    relation: { type: String, enum: ["Class Teacher", "Subject Teacher"], required: true },
    subject: { type: String, trim: true, default: null },

    sentiment: { type: String, enum: ["Positive", "Neutral", "Needs Attention"], default: "Neutral" },
    category: {
      type: String,
      enum: ["Academic", "Attendance", "Behaviour", "Participation", "Achievement", "General"],
      default: "General",
    },
    message: { type: String, required: true, trim: true, maxlength: 1000 },
  },
  { timestamps: true }
);

const StudentRemark = mongoose.model("StudentRemark", studentRemarkSchema);
export default StudentRemark;