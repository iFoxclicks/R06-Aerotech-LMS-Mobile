import mongoose from "mongoose";

// ---- PAST EMPLOYMENT (reused pattern from employeeModel) ----
const pastEmploymentSchema = new mongoose.Schema(
  {
    companyName: String,
    designation: String,
    dateOfJoining: Date,
    dateOfLeaving: Date,
    currency: {
      type: String,
      enum: ["INR", "IDR", "MYR", "MUR", "PHP", "ZAR", "AED", "SGD", "USD", "MXN", "THB"],
      default: null,
    },
    salary: Number,
    companyGst: String,
  },
  { _id: false }
);

// ---- EMPLOYMENT DETAILS (reused pattern from employeeModel) ----
const employmentDetailsSchema = new mongoose.Schema(
  {
    employeeType: {
      type: String,
      enum: ["Full Time", "Permanent", "Part Time", "Consultant", "Temporary", "Probation", "Intern", "Contract"],
      default: null,
    },
    dateOfJoining: Date,
    dateOfLeaving: Date,
    esiNumber: String,
    pfNumber: String,
    probationPeriod: {
      type: Number, // months, e.g. 0,1,3,6,9,12
      default: 0,
    },
    probationStatus: {
      type: String,
      enum: ["No Probation", "Ongoing", "Completed"],
      default: "No Probation",
    },
    probationEndDate: {
      type: Date,
      default: null,
    },
    pastEmployments: [pastEmploymentSchema],
  },
  { _id: false }
);

// ---- PERSONAL DETAILS ----
const personalDetailsSchema = new mongoose.Schema(
  {
    personalEmail: { type: String, trim: true, lowercase: true },
    officialEmail: { type: String, trim: true, lowercase: true },
    dob: Date,
    gender: { type: String, enum: ["Male", "Female", "Other"], default: null },
    maritalStatus: { type: String, enum: ["Married", "Unmarried", "Divorced", "Widow"], default: null },
    bloodGroup: { type: String, enum: ["A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-"], default: null },
    currentAddress: { type: String, trim: true },
    permanentAddress: { type: String, trim: true },

    aadharNumber: { type: String, trim: true },
    panNumber: { type: String, trim: true },
    drivingLicenseNumber: { type: String, trim: true },
    voterIdNumber: { type: String, trim: true },
    uanNumber: { type: String, trim: true },

    staffProfile: { type: String, default: null }, // path/URL to passport-size photo
  },
  { _id: false }
);

// ---- EMERGENCY CONTACT ----
const emergencyContactSchema = new mongoose.Schema(
  {
    name: { type: String, trim: true },
    relationship: { type: String, trim: true },
    contactNumber: { type: String, trim: true },
    address: { type: String, trim: true },
  },
  { _id: false }
);

const bankDetailsSchema = new mongoose.Schema(
  {
    accountHolderName: { type: String, trim: true },
    accountNumber: { type: String, trim: true },
    ifsc: { type: String, trim: true, uppercase: true },
    bankName: { type: String, trim: true },
    branch: { type: String, trim: true },
    accountType: { type: String, enum: ["Savings", "Current"], default: null },
  },
  { _id: false }
);

// ---- TEACHING ASSIGNMENTS ----
// What this teacher teaches — subject, to which batch/section/class, in
// which department — independent of the weekly timetable slot timing.
const teachingAssignmentSchema = new mongoose.Schema(
  {
    departmentId: { type: mongoose.Schema.Types.ObjectId, required: true }, // sub-doc id within branch.departments
    batchId: { type: mongoose.Schema.Types.ObjectId, required: true },      // sub-doc id within department.batches
    sectionId: { type: mongoose.Schema.Types.ObjectId, default: null },     // sub-doc id within batch.sections
    classId: { type: mongoose.Schema.Types.ObjectId, default: null },       // sub-doc id within section.classes (specific year/room)
    subject: { type: String, required: true, trim: true },
    academicYear: { type: String, trim: true, default: null }, // e.g. "2026-2027"
    status: { type: String, enum: ["Active", "Completed"], default: "Active" },
  },
  { _id: true }
);

// ---- TIMETABLE SLOT ----
// One period on one day, for one semester's timetable. References the
// specific shift + period on the branch this slot was assigned from — a
// teacher's day can freely mix periods from different shifts (e.g. an early
// Morning-shift period at 8:00 and a later Evening-shift period at 2:30),
// since nothing here restricts a teacher to a single shift.
const timetableSlotSchema = new mongoose.Schema(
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
 
    subject: { type: String, trim: true, default: null }, // null for Break/Lunch/Free periods
    departmentId: { type: mongoose.Schema.Types.ObjectId, default: null },
    batchId: { type: mongoose.Schema.Types.ObjectId, default: null },
    sectionId: { type: mongoose.Schema.Types.ObjectId, default: null },
    classId: { type: mongoose.Schema.Types.ObjectId, default: null },
    room: { type: String, trim: true, default: null }, // e.g. "Room 204", or "Staff Room" for free periods
  },
  { _id: true }
);
 
// ---- ONE SEMESTER'S TIMETABLE (for one teacher) ----
// A full, independent snapshot tied to a specific Semester record. Nothing
// here is overwritten when a new semester starts — a new entry is pushed
// and the old one is marked inactive, so past semesters stay viewable and
// comparable against the current one.
const semesterTimetableSchema = new mongoose.Schema(
  {
    semesterId: { type: mongoose.Schema.Types.ObjectId, ref: "Semester", required: true },
 
    // This teacher's own working-hours boundary for this semester — kept
    // separate from any shift's start/end time, since a teacher's real day
    // may run earlier, later, or across shift boundaries entirely
    // (e.g. college shifts are 8-1 and 2-6, but this teacher's day is 8-5,
    // another's is 6:30-7).
    workingHoursStart: { type: String, default: null }, // "HH:MM"
    workingHoursEnd: { type: String, default: null },
 
    slots: { type: [timetableSlotSchema], default: [] },
 
    isActive: { type: Boolean, default: true }, // false once superseded by a newer semester's timetable
  },
  { _id: true, timestamps: true }
);

// ---- DOCUMENTS (reused pattern from employeeModel) ----
const documentSchema = new mongoose.Schema(
  {
    name: { type: String, required: true },
    category: { type: String, required: true },
    type: { type: String, default: "other" },
    side: { type: String, enum: ["front", "back"], default: null },
    size: { type: String, default: "—" },
    filePath: { type: String, required: true },
    uploadedOn: { type: Date, default: Date.now },
    verified: { type: Boolean, default: false },
    reuploadRequested: { type: Boolean, default: false },
reuploadReason: { type: String, trim: true, default: null },
reuploadRequestedAt: { type: Date, default: null },
  },
  { _id: true }
);

// ---- VERIFICATION STATUS (reused pattern from employeeModel) ----
const verificationStatusSchema = new mongoose.Schema(
  {
    status: {
      type: String,
      enum: ["not-submitted", "pending", "in-progress", "verified", "failed"],
      default: "not-submitted",
    },
    verifiedOn: { type: Date, default: null },
    remarks: { type: String, default: null },
  },
  { _id: false }
);

const teacherSchema = new mongoose.Schema(
  {
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
    collegeId: { type: mongoose.Schema.Types.ObjectId, ref: "College", required: true },
    branchId: { type: mongoose.Schema.Types.ObjectId, required: true }, // sub-doc id within College.branches
    departmentIds: [{ type: mongoose.Schema.Types.ObjectId, required: true }], // sub-doc ids within branch.departments

    employeeId: { type: String, required: true, trim: true },
    designation: {
      type: String,
      enum: ["Professor", "Associate Professor", "Assistant Professor", "Lecturer", "Guest Faculty"],
      required: true,
    },
    qualification: {
      type: String,
      enum: ["Ph.D", "M.Tech", "M.Sc", "M.A", "M.Com", "MBA", "B.Tech", "Other"],
      required: true,
    },
    subjectsTaught: { type: [String], default: [] },
    isHOD: { type: Boolean, default: false },
    status: { type: String, enum: ["Active", "Inactive"], default: "Active" },

    // ---- Joining ----
    dateOfJoining: { type: Date, default: null },

    // ---- Personal details ----
    personal: { type: personalDetailsSchema, default: () => ({}) },

    // ---- Emergency contact ----
    emergencyContact: { type: emergencyContactSchema, default: () => ({}) },

    // ---- Employment details (current + history) ----
    employment: { type: employmentDetailsSchema, default: () => ({}) },

    bankDetails: { type: bankDetailsSchema, default: () => ({}) },

    // ---- Timetable ----
    timetableHistory: { type: [semesterTimetableSchema], default: [] }, // ← replaces the old flat "timetable" object
    teachingAssignments: { type: [teachingAssignmentSchema], default: [] },

    // ---- Documents ----
    documents: [documentSchema],

    // ---- Verification ----
    verification: {
      aadhar: { type: verificationStatusSchema, default: () => ({}) },
      pan: { type: verificationStatusSchema, default: () => ({}) },
      drivingLicense: { type: verificationStatusSchema, default: () => ({}) },
      voterId: { type: verificationStatusSchema, default: () => ({}) },
      uan: { type: verificationStatusSchema, default: () => ({}) },
      address: { type: verificationStatusSchema, default: () => ({}) },
      pastEmployment: { type: verificationStatusSchema, default: () => ({}) },
    },

    creatorId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

const Teacher = mongoose.model("Teacher", teacherSchema);

export default Teacher;