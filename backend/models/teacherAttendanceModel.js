import mongoose from "mongoose";

// ---- PERIOD-LEVEL PUNCH ----
// Mirrors punchInSchema/punchOutSchema from attendanceModel, but scoped to
// a single class period rather than the whole day.
const periodPunchSchema = new mongoose.Schema(
  {
    time: { type: Date, default: null },
    status: { type: String, enum: ["Late", "On Time", "Early"], default: null },
    punchedFrom: { type: String, default: null }, // "Web", "Mobile", "Biometric", "Face"
    photo: { type: String, default: null },       // URL/filename, e.g. face-match capture
    location: {
      lat: { type: Number, default: null },
      lng: { type: Number, default: null },
      address: { type: String, default: null },
    },
    faceMatchPct: { type: Number, default: null },
  },
  { _id: false }
);

// ---- ONE PERIOD'S ATTENDANCE ----
// One entry per scheduled (or ad-hoc) class slot in a teacher's day.
const periodAttendanceSchema = new mongoose.Schema(
  {
    // Link back to the specific timetable slot this period came from, if it
    // was scheduled — null for special/extra classes added manually.
    timetableSlotId: { type: mongoose.Schema.Types.ObjectId, default: null },

    period: { type: String, required: true, trim: true }, // e.g. "9:00 AM", "Period 3"
    subject: { type: String, trim: true, default: null },
    departmentId: { type: mongoose.Schema.Types.ObjectId, default: null },
    batchId: { type: mongoose.Schema.Types.ObjectId, default: null },
    sectionId: { type: mongoose.Schema.Types.ObjectId, default: null },
    classId: { type: mongoose.Schema.Types.ObjectId, default: null },
    subjectId: { type: mongoose.Schema.Types.ObjectId, default: null }, // curriculum subject picked by the teacher (optional)
    // True when the teacher picked/changed the class & subject themselves
    // (timetable varies daily) instead of using what the timetable said.
    classChanged: { type: Boolean, default: false },
    room: { type: String, trim: true, default: null },
    shiftId: { type: mongoose.Schema.Types.ObjectId, default: null },
periodDefId: { type: mongoose.Schema.Types.ObjectId, default: null },

    // True when this period wasn't on the regular timetable — e.g. a
    // substitution, special class, or extra session added for that day only.
    isSpecialClass: { type: Boolean, default: false },
    specialClassNote: { type: String, trim: true, default: null },
    isSubstitute: { type: Boolean, default: false },
    // Teacher had no class in this period: a punchable "free period" (no class / students).
    isFreePeriod: { type: Boolean, default: false },

    status: {
      type: String,
      enum: [
        "Punched In", "Missed Punch", "On Leave", "Upcoming",
        "Late", "Present", "Absent", "Half Day", "Permission", "Leave",
        "Paid Leave", "Paid Half Day Leave", "Unpaid Leave",
      ],
      default: "Upcoming",
    },

    punchIn: { type: periodPunchSchema, default: null },
    punchOut: { type: periodPunchSchema, default: null },

    minutesLate: { type: Number, default: 0 },
    remarks: { type: String, trim: true, default: "" },
    lastEditedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
lastEditedAt: { type: Date, default: null },

    // Set when a master/director manually overrides this period's status.
    override: {
      status: { type: String, default: null },
      note: { type: String, default: null },
      editedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
      editedAt: { type: Date, default: null },
    },
  },
  { _id: true }
);

// ---- ONE DAY'S ATTENDANCE ----
const dayAttendanceSchema = new mongoose.Schema(
  {
    date: { type: Date, required: true },

    // Day-level rollup status — derived from periods but stored for fast
    // reads (calendar views, monthly summaries) without recomputing.
    dayStatus: {
      type: String,
      enum: ["Present", "Absent", "Half Day", "Paid Leave", "Paid Half Day Leave", "Unpaid Leave", "Week Off", "Holiday"],
      default: "Absent",
    },

    isWeekOff: { type: Boolean, default: false },
    isHoliday: { type: Boolean, default: false },
    leaveTypeId: { type: mongoose.Schema.Types.ObjectId, ref: "LeaveType", default: null }, // set when dayStatus is a paid-leave variant
    periods: { type: [periodAttendanceSchema], default: [] },

    remarks: { type: String, trim: true, default: "" },
        dayPunchIn: { type: periodPunchSchema, default: null },
    dayPunchOut: { type: periodPunchSchema, default: null },
  },
  { _id: false }
);

// ---- ONE MONTH'S ATTENDANCE (for one teacher) ----
const monthAttendanceSchema = new mongoose.Schema(
  {
    month: { type: Number, required: true, min: 1, max: 12 }, // 1 = Jan
    days: { type: [dayAttendanceSchema], default: [] },
  },
  { _id: false }
);

// ---- ONE YEAR'S ATTENDANCE (for one teacher) ----
const yearAttendanceSchema = new mongoose.Schema(
  {
    year: { type: Number, required: true },
    months: { type: [monthAttendanceSchema], default: [] },
  },
  { _id: false }
);

// ---- TOP-LEVEL: ONE DOCUMENT PER TEACHER ----
// All years/months/days/periods for a teacher live in this single document,
// avoiding a separate record per day/month across all teachers.
const teacherAttendanceSchema = new mongoose.Schema(
  {
    teacherId: { type: mongoose.Schema.Types.ObjectId, ref: "Teacher", required: true, unique: true },
    collegeId: { type: mongoose.Schema.Types.ObjectId, ref: "College", required: true },
    branchId: { type: mongoose.Schema.Types.ObjectId, required: true },

    years: { type: [yearAttendanceSchema], default: [] },
  },
  { timestamps: true }
);

// teacherAttendanceSchema.index({ teacherId: 1 }, { unique: true });

const TeacherAttendance = mongoose.model("TeacherAttendance", teacherAttendanceSchema);

export default TeacherAttendance;