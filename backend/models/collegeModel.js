import mongoose from "mongoose";

const classSchema = new mongoose.Schema(
  {
    yearNumber: { type: Number, required: true, min: 1 }, // 1 = first year of the batch, 2 = second, etc.
    semesterNumber: { type: Number, required: true, min: 1, max: 2, default: 1 },
    shiftId: { type: mongoose.Schema.Types.ObjectId, default: null }, 
    label: { type: String, required: true, trim: true }, // e.g. "1st Floor Room 10"
    students: { type: Number, default: 0, min: 0 },
    staff: { type: Number, default: 0, min: 0 },
    status: { type: String, enum: ["Active", "Inactive"], default: "Active" },
    timetableId: { type: mongoose.Schema.Types.ObjectId, ref: "ClassTimetable", default: null }, // ← add
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

const sectionSchema = new mongoose.Schema(
  {
    label: { type: String, required: true, trim: true }, // e.g. "Section 1"
    classes: { type: [classSchema], default: [] },
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

const feeStructureItemSchema = new mongoose.Schema(
  {
    feeType: {
      type: String,
      enum: ["Tuition Fee", "Exam Fee", "Lab Fee", "Hostel Fee", "Transport Fee", "Library Fee", "Other"],
      required: true,
    },
    amount: { type: Number, required: true, min: 0 },
    // Tuition is always "Year"; everything else is "Semester" (enforced in controller)
    scope: { type: String, enum: ["Year", "Semester"], default: "Semester" },
  },
  { _id: true }
);

const feeStructureYearSchema = new mongoose.Schema(
  {
    yearNumber: { type: Number, required: true, min: 1 },
    items: { type: [feeStructureItemSchema], default: [] },
  },
  { _id: false }
);

const batchSchema = new mongoose.Schema(
  {
    label: { type: String, required: true, trim: true }, // e.g. "Batch 2026-2029"
    startYear: { type: Number, required: true, min: 1800 },
    durationYears: { type: Number, required: true, min: 1 },
    autoCreated: { type: Boolean, default: false }, // true if created by the current-year auto-check
    sections: { type: [sectionSchema], default: [] },
    feeStructure: { type: [feeStructureYearSchema], default: [] },
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

const departmentSchema = new mongoose.Schema(
  {
    name: { type: String, required: true, trim: true }, // e.g. "B.Sc Aviation - II"
    courseId: { type: mongoose.Schema.Types.ObjectId, ref: "Course", required: true },
    status: { type: String, enum: ["Active", "Inactive"], default: "Active" },
    batches: { type: [batchSchema], default: [] },
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

// ---- SHIFT PERIODS ----
// One period slot within a shift's day — a class period, a break, lunch,
// or a free period. Different shifts on the same branch can each have a
// completely independent set of these (different lengths, different break
// placement), which is why periods live under shift, not under branch.
const shiftPeriodSchema = new mongoose.Schema(
  {
    label: { type: String, required: true, trim: true },   // "Period 1", "Break", "Lunch", "Free Period"
    startTime: { type: String, required: true },             // 24hr "HH:MM", e.g. "08:00"
    endTime: { type: String, required: true },                // "08:45"
    type: { type: String, enum: ["Class", "Break", "Lunch", "Free"], default: "Class" },
  },
  { _id: true }
);
 
// ---- SHIFTS ----
// A branch can run multiple shifts (Morning, Evening, Mid), each with its
// own boundary and its own independent period structure.
const shiftSchema = new mongoose.Schema(
  {
    name: { type: String, required: true, trim: true },   // "Morning Shift", "Evening Shift"
    startTime: { type: String, required: true },            // "08:00"
    endTime: { type: String, required: true },              // "13:00"
    periods: { type: [shiftPeriodSchema], default: [] },
    status: { type: String, enum: ["Active", "Inactive"], default: "Active" },
  },
  { _id: true }
);

const branchSchema = new mongoose.Schema(
  {
    label: { type: String, required: true, trim: true }, // e.g. "Main Campus"
    address: { type: String, required: true, trim: true },
    city: { type: String, required: true, trim: true },
    state: { type: String, required: true, trim: true },
    pincode: { type: String, required: true, trim: true },
    status: { type: String, enum: ["Active", "Inactive"], default: "Active" },
    location: {
      lat: { type: Number, default: null },
      lng: { type: Number, default: null },
    },
    attendanceRadiusMeters: { type: Number, default: 30 },
    shifts: { type: [shiftSchema], default: [] }, // ← replaces the old flat "schedule" field
    departments: { type: [departmentSchema], default: [] },
    teacherIds: [{ type: mongoose.Schema.Types.ObjectId, ref: "Teacher" }],
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

const collegeSchema = new mongoose.Schema(
  {
    // ---- Institution Details ----
    name: { type: String, required: true, trim: true }, // display name
    legalName: { type: String, trim: true },
    type: {
      type: String,
      enum: ["Arts College", "Engineering College", "University Campus", "Polytechnic"],
      required: true,
    },
    affiliation: {
      type: String,
      enum: ["AICTE", "UGC", "DGCA", "State University", "Autonomous", "Deemed University", "NCTE", "Other"],
      required: true,
    },
    approvalNumber: { type: String, trim: true },
    gstin: { type: String, trim: true },

    headOfficeAddress: { type: String, required: true, trim: true },
    headOfficeCity: { type: String, required: true, trim: true },
    headOfficeState: { type: String, required: true, trim: true },
    headOfficePincode: { type: String, required: true, trim: true },
    headOfficeIsBranch: { type: Boolean, default: true },

    branches: { type: [branchSchema], default: [] },

    // ---- Director ----
    directorId: { type: mongoose.Schema.Types.ObjectId, ref: "Director", required: true },

    // ---- Admin / Operations contact (optional, plain text) ----
    adminName: { type: String, trim: true },
    adminEmail: { type: String, trim: true, lowercase: true },
    adminPhone: { type: String, trim: true },

    // ---- Academic Scope ----
courseIds: [{ type: mongoose.Schema.Types.ObjectId, ref: "Course", required: true }],
    studentStrength: { type: Number, min: 1 }, // optional, per instruction
    academicStartMonth: {
      type: String,
      enum: ["April", "May", "June", "July", "August", "September"],
      default: "June",
    },

    // ---- Billing ----
    billingContactName: { type: String, trim: true },
    billingEmail: { type: String, trim: true, lowercase: true },

    // ---- Status ----
    status: { type: String, enum: ["Active", "Inactive"], default: "Active" },
    
    // ---- Audit ----
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

const College = mongoose.model("College", collegeSchema);

export default College;