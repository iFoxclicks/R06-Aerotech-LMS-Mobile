import mongoose from "mongoose";

const studentLeaveSchema = new mongoose.Schema(
  {
    studentId: { type: mongoose.Schema.Types.ObjectId, ref: "Student", required: true, index: true },

    // Denormalized at request time so the request stays readable/routable
    // even after the student is promoted or moved.
    collegeId: { type: mongoose.Schema.Types.ObjectId, ref: "College", required: true },
    branchId: { type: mongoose.Schema.Types.ObjectId, required: true },
    departmentId: { type: mongoose.Schema.Types.ObjectId, required: true },
    batchId: { type: mongoose.Schema.Types.ObjectId, required: true },
    sectionId: { type: mongoose.Schema.Types.ObjectId, required: true },
    classId: { type: mongoose.Schema.Types.ObjectId, required: true },
    yearNumber: { type: Number, required: true, min: 1 },
    semesterId: { type: mongoose.Schema.Types.ObjectId, ref: "Semester", default: null },

    leaveType: { type: String, enum: ["Casual", "Sick", "On Duty", "Compensatory Off", "Other"], required: true },
    fromDate: { type: Date, required: true },
    toDate: { type: Date, required: true },
    isHalfDay: { type: Boolean, default: false }, // only valid when fromDate === toDate
    totalDays: { type: Number, required: true, min: 0.5 },
    reason: { type: String, required: true, trim: true },

    // Optional supporting document (e.g. medical certificate for Sick)
    attachmentUrl: { type: String, trim: true, default: null },
    attachmentName: { type: String, trim: true, default: null },

    status: {
      type: String,
      enum: ["Pending", "Approved", "Rejected", "Cancelled"],
      default: "Pending",
      index: true,
    },

    // Who should look at this: resolved from ClassTimetable at request time
    classTeacherId: { type: mongoose.Schema.Types.ObjectId, ref: "Teacher", default: null, index: true },

    decidedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
    decidedByName: { type: String, trim: true, default: null },
    decidedAt: { type: Date, default: null },
    decisionNote: { type: String, trim: true, default: null },

    // In-app notifications for the class teacher (SecurityAlert is master-only)
    teacherNotification: {
      message: { type: String, default: null },
      read: { type: Boolean, default: false },
      createdAt: { type: Date, default: null },
    },
  },
  { timestamps: true }
);

studentLeaveSchema.index({ studentId: 1, fromDate: 1, toDate: 1 });

const StudentLeave = mongoose.model("StudentLeave", studentLeaveSchema);
export default StudentLeave;