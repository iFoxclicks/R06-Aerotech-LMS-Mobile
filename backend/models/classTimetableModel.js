import mongoose from "mongoose";

// ---- CLASS TIMETABLE SLOT ----
// One period on one day, for one semester's timetable, for one specific
// classroom (a given class of a given batch/section/department/branch).
// References the specific shift + period on the branch this slot was
// assigned from, and the teacher taking it — mirrors teacherModel's
// timetableSlotSchema but from the class's point of view instead of the
// teacher's.
const classTimetableSlotSchema = new mongoose.Schema(
  {
    day: {
      type: String,
      enum: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"],
      required: true,
    },

    shiftId: { type: mongoose.Schema.Types.ObjectId, required: true },   // → branch.shifts._id
    periodId: { type: mongoose.Schema.Types.ObjectId, required: true },  // → branch.shifts.periods._id

    // Denormalized at assignment time so this slot stays readable even if
    // the branch later edits or removes that shift/period definition —
    // past semesters' timetables must not silently change or break.
    periodLabel: { type: String, trim: true },
    startTime: { type: String }, // "HH:MM", captured at assignment time
    endTime: { type: String },

    // The subject taught in this slot, and which subject/unit structure it
    // maps to in the Course curriculum (courseModel: subjectSchema._id).
    // subject/subjectCode denormalized so the slot stays readable even if
    // the course curriculum changes later.
    subjectId: { type: mongoose.Schema.Types.ObjectId, default: null }, // → Course.years.semesters.subjects._id
    subject: { type: String, trim: true, default: null },               // denormalized subject name, null for Break/Lunch/Free
    subjectCode: { type: String, trim: true, default: null },           // denormalized subject code

    teacherId: { type: mongoose.Schema.Types.ObjectId, ref: "Teacher", default: null }, // who takes this period

    // Students don't move rooms except for a lab period — no per-slot
    // room field otherwise. When isLab is true, labRoom names where they
    // go (e.g. "Physics Lab", "Computer Lab 1"); when false, they're in
    // their own classroom and no room value is stored here at all.
    isLab: { type: Boolean, default: false },
    labRoom: { type: String, trim: true, default: null },
  },
  { _id: true }
);

// ---- ONE SEMESTER'S TIMETABLE (for one class) ----
// A full, independent snapshot tied to a specific Semester record — same
// versioning pattern as teacherModel's semesterTimetableSchema. Nothing
// here is overwritten when a new semester starts; a new entry is pushed
// and the old one marked inactive, so past semesters stay viewable.
const classSemesterTimetableSchema = new mongoose.Schema(
  {
    semesterId: { type: mongoose.Schema.Types.ObjectId, ref: "Semester", required: true },

    // This class's own working-hours boundary for this semester — kept
    // separate from any shift's start/end time, matching the same
    // reasoning as teacherModel (the class's real day may not align
    // exactly with a single shift's boundary).
    classTeacherId: { type: mongoose.Schema.Types.ObjectId, ref: "Teacher", default: null },
    workingHoursStart: { type: String, default: null }, // "HH:MM"
    workingHoursEnd: { type: String, default: null },

    slots: { type: [classTimetableSlotSchema], default: [] },

    isActive: { type: Boolean, default: true }, // false once superseded by a newer semester's timetable
  },
  { _id: true, timestamps: true }
);

// ---- CLASS TIMETABLE (top-level document) ----
// One document per classroom — i.e. per (branch, department, batch,
// section, class) combination, since that's the actual unit that has a
// single timetable. A 1st-year batch's Section 1 class has its own
// document; a different section or a different year has its own. All
// path pieces are stored so the class can be located without walking
// through College every time, mirroring how Teacher stores branchId/
// departmentId directly rather than only via College.
const classTimetableSchema = new mongoose.Schema(
  {
    collegeId: { type: mongoose.Schema.Types.ObjectId, ref: "College", required: true },
    branchId: { type: mongoose.Schema.Types.ObjectId, required: true },      // → College.branches._id
    departmentId: { type: mongoose.Schema.Types.ObjectId, required: true },  // → branch.departments._id
    batchId: { type: mongoose.Schema.Types.ObjectId, required: true },       // → department.batches._id
    sectionId: { type: mongoose.Schema.Types.ObjectId, required: true },     // → batch.sections._id
    classId: { type: mongoose.Schema.Types.ObjectId, required: true },       // → section.classes._id (this class's own room is classSchema.label)

    // Which curriculum year/semester of the Course this class is currently
    // following — determines which subjects are even eligible to be
    // scheduled (courseModel.years[yearNumber-1].semesters[...]).
    courseId: { type: mongoose.Schema.Types.ObjectId, ref: "Course", required: true },
    yearNumber: { type: Number, required: true, min: 1 }, // matches classSchema.yearNumber in collegeModel

    timetableHistory: { type: [classSemesterTimetableSchema], default: [] },

    creatorId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

// One timetable document per classroom.
classTimetableSchema.index(
  { branchId: 1, departmentId: 1, batchId: 1, sectionId: 1, classId: 1 },
  { unique: true }
);

const ClassTimetable = mongoose.model("ClassTimetable", classTimetableSchema);

export default ClassTimetable;