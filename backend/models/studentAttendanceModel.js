import mongoose from "mongoose";

// ---- PERIOD-LEVEL PUNCH ----
// Mirrors periodPunchSchema from teacherAttendanceModel — kept for parity
// in case biometric/face-based student check-in is added later. For most
// student attendance this stays null and status is set by the teacher.
const periodPunchSchema = new mongoose.Schema(
  {
    time: { type: Date, default: null },
    status: { type: String, enum: ["Late", "On Time", "Early"], default: null },
    punchedFrom: { type: String, default: null }, // "Web", "Mobile", "Biometric", "Face"
    photo: { type: String, default: null },
    location: {
      lat: { type: Number, default: null },
      lng: { type: Number, default: null },
      address: { type: String, default: null },
    },
    faceMatchPct: { type: Number, default: null },
  },
  { _id: false }
);

// ---- ONE PERIOD'S ATTENDANCE (for one student) ----
// One entry per scheduled class period in the student's day, taken from
// their class's timetable for that semester.
const periodAttendanceSchema = new mongoose.Schema(
  {
    // Link back to the specific timetable slot this period came from, once
    // a ClassTimetable model exists. Null for special/extra/adhoc periods.
    timetableSlotId: { type: mongoose.Schema.Types.ObjectId, ref: "ClassTimetable", default: null },

    period: { type: String, required: true, trim: true }, // e.g. "Period 3", "9:00 AM"
    subjectId: { type: mongoose.Schema.Types.ObjectId, default: null }, // sub-doc id within Course.years.semesters.subjects
    subjectName: { type: String, trim: true, default: null }, // denormalized for fast reads

    // Where this period took place — carried per-record since a student
    // can be promoted/moved mid-year and history should stay accurate.
    collegeId: { type: mongoose.Schema.Types.ObjectId, ref: "College", required: true },
    branchId: { type: mongoose.Schema.Types.ObjectId, required: true },
    departmentId: { type: mongoose.Schema.Types.ObjectId, required: true },
    batchId: { type: mongoose.Schema.Types.ObjectId, required: true },
    sectionId: { type: mongoose.Schema.Types.ObjectId, required: true },
    classId: { type: mongoose.Schema.Types.ObjectId, required: true }, // classroom sub-doc id
    shiftId: { type: mongoose.Schema.Types.ObjectId, default: null },
    room: { type: String, trim: true, default: null },

    // True when this period wasn't on the regular timetable — extra class,
    // makeup session, substitution slot, etc.
    isSpecialClass: { type: Boolean, default: false },
    specialClassNote: { type: String, trim: true, default: null },
    isSubstitute: { type: Boolean, default: false },

    status: {
      type: String,
      enum: [
        "Present", "Absent", "Late", "Half Day", "Permission",
        "Leave", "Paid Leave", "Upcoming", "Not Marked",
      ],
      default: "Upcoming",
    },

    // Who took attendance for this specific period — a class can have a
    // different teacher per subject/period, so this is tracked per record
    // rather than once at the day level.
    markedBy: { type: mongoose.Schema.Types.ObjectId, ref: "Teacher", default: null },
    markedByName: { type: String, trim: true, default: null }, // denormalized for fast display
    markedAt: { type: Date, default: null },

    punchIn: { type: periodPunchSchema, default: null },
    punchOut: { type: periodPunchSchema, default: null },

    minutesLate: { type: Number, default: 0 },
    remarks: { type: String, trim: true, default: "" },

    lastEditedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
    lastEditedAt: { type: Date, default: null },

    // Manual override by a master/director/HOD after the fact.
    override: {
      status: { type: String, default: null },
      note: { type: String, default: null },
      editedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
      editedAt: { type: Date, default: null },
    },
  },
  { _id: true }
);

// ---- ONE DAY'S ATTENDANCE (for one student) ----
const dayAttendanceSchema = new mongoose.Schema(
  {
    date: { type: Date, required: true },

    // Day-level rollup, derived from periods but stored for fast reads
    // (calendar views, monthly summaries) without recomputing every time.
    // Rule of thumb: present in ANY period that day => day is "Present"
    // (see note below on how this gets computed).
    dayStatus: {
      type: String,
      enum: ["Present", "Absent", "Half Day", "Paid Leave", "Unpaid Leave", "Week Off", "Holiday"],
      default: "Absent",
    },

    isWeekOff: { type: Boolean, default: false },
    isHoliday: { type: Boolean, default: false },
    leaveTypeId: { type: mongoose.Schema.Types.ObjectId, ref: "LeaveType", default: null },

    // Which academic year/semester this day falls under, at the time
    // attendance was recorded — keeps history correct even if the student
    // is later promoted to the next year/semester.
    yearNumber: { type: Number, required: true, min: 1 },
    semesterLabel: { type: String, trim: true, default: null }, // e.g. "Semester I"

    periods: { type: [periodAttendanceSchema], default: [] },
    totalPeriods: { type: Number, default: 0 },
    presentPeriods: { type: Number, default: 0 },

    remarks: { type: String, trim: true, default: "" },
  },
  { _id: false }
);

// ---- ONE MONTH'S ATTENDANCE (for one student) ----
const monthAttendanceSchema = new mongoose.Schema(
  {
    month: { type: Number, required: true, min: 1, max: 12 }, // 1 = Jan
    days: { type: [dayAttendanceSchema], default: [] },
  },
  { _id: false }
);

// ---- ONE YEAR'S ATTENDANCE (for one student) ----
const yearAttendanceSchema = new mongoose.Schema(
  {
    year: { type: Number, required: true }, // calendar year, e.g. 2026
    months: { type: [monthAttendanceSchema], default: [] },
  },
  { _id: false }
);

// ---- TOP-LEVEL: ONE DOCUMENT PER STUDENT ----
// All years/months/days/periods for a student live in this single
// document, mirroring TeacherAttendance's shape.
const studentAttendanceSchema = new mongoose.Schema(
  {
    studentId: { type: mongoose.Schema.Types.ObjectId, ref: "Student", required: true, unique: true },

    collegeId: { type: mongoose.Schema.Types.ObjectId, ref: "College", required: true },
    branchId: { type: mongoose.Schema.Types.ObjectId, required: true },
    departmentId: { type: mongoose.Schema.Types.ObjectId, required: true },
    courseId: { type: mongoose.Schema.Types.ObjectId, ref: "Course", required: true },
    batchId: { type: mongoose.Schema.Types.ObjectId, required: true },
    sectionId: { type: mongoose.Schema.Types.ObjectId, required: true },

    years: { type: [yearAttendanceSchema], default: [] },
  },
  { timestamps: true }
);

// studentAttendanceSchema.index({ studentId: 1 }, { unique: true });

const StudentAttendance = mongoose.model("StudentAttendance", studentAttendanceSchema);

export default StudentAttendance;