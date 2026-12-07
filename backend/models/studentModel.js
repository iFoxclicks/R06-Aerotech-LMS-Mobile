import mongoose from "mongoose";

// One entry per academic year the student has been enrolled in — their
// classroom assignment for that year. Preserves history as they progress
// from Year 1 to Year 2, etc.
const classHistorySchema = new mongoose.Schema(
  {
    yearNumber: { type: Number, required: true, min: 1 },
    semesterNumber: { type: Number, min: 1, max: 2, default: null },
    classId: { type: mongoose.Schema.Types.ObjectId, required: true }, // sub-doc id within batch.classes
  },
  { _id: false }
);

/* ------------------------------------------------------------------ */
/*  New sub-schemas — mirror the Master Student Details Form tabs      */
/* ------------------------------------------------------------------ */

const siblingSchema = new mongoose.Schema(
  {
    name: { type: String, trim: true },
    relation: { type: String, enum: ["Brother", "Sister"] },
    age: { type: Number, min: 0 },
    occupation: { type: String, trim: true },
  },
  { _id: false }
);

const semesterMarkSchema = new mongoose.Schema(
  {
    semesterNumber: { type: Number, required: true, min: 1 },
    type: { type: String, enum: ["Percentage", "CGPA"], default: "Percentage" },
    value: { type: String, trim: true }, // kept as string to match form input; parse on read if needed
  },
  { _id: false }
);

const internshipCertificateSchema = new mongoose.Schema(
  {
    fileUrl: { type: String, trim: true },
    fileName: { type: String, trim: true },
  },
  { _id: false }
);

const internshipSchema = new mongoose.Schema(
  {
    semesterNumber: { type: Number, required: true, min: 1 },
    companyName: { type: String, trim: true },
    role: { type: String, trim: true },
    startDate: { type: Date, default: null },
    endDate: { type: Date, default: null },
    status: { type: String, enum: ["Ongoing", "Completed", "Upcoming"], default: "Ongoing" },
    stipend: { type: String, trim: true },
    description: { type: String, trim: true },
    certificate: { type: internshipCertificateSchema, default: () => ({}) },
  },
  { timestamps: true }
);

const achievementCertificateSchema = new mongoose.Schema(
  {
    fileUrl: { type: String, trim: true },
    fileName: { type: String, trim: true },
  },
  { _id: false }
);

const achievementSchema = new mongoose.Schema(
  {
    title: { type: String, trim: true },
    category: { type: String, enum: ["Academic", "Sports", "Cultural", "Technical", "Other"], default: "Academic" },
    date: { type: Date, default: null },
    description: { type: String, trim: true },
    certificate: { type: achievementCertificateSchema, default: () => ({}) },
  },
  { timestamps: true }
);

const feeReceiptSchema = new mongoose.Schema(
  {
    amount: { type: Number, required: true, min: 0 },
    receiptFileUrl: { type: String, trim: true },
    receiptFileName: { type: String, trim: true },
    date: { type: Date, required: true },
    mode: { type: String, enum: ["Cash", "UPI", "Bank Transfer", "Cheque", "Card", "Other"], default: "UPI" },
    submittedByStudent: { type: Boolean, default: false },
    status: { type: String, enum: ["Pending Review", "Confirmed", "Rejected"], default: "Confirmed" },
    // ---- new ----
    verifiedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
    verifiedByName: { type: String, trim: true, default: null },
    verifiedAt: { type: Date, default: null },
    reuploadRequested: { type: Boolean, default: false },
    reuploadReason: { type: String, trim: true, default: null },
    reuploadRequestedAt: { type: Date, default: null },
  },
  { timestamps: true }
);

const feeItemSchema = new mongoose.Schema(
  {
    feeType: {
      type: String,
      enum: ["Tuition Fee", "Exam Fee", "Lab Fee", "Hostel Fee", "Transport Fee", "Library Fee", "Other"],
      default: "Tuition Fee",
    },
    amount: { type: Number, default: 0, min: 0 },
    receipts: { type: [feeReceiptSchema], default: [] },
    // ---- new ----
    feeScope: { type: String, enum: ["Year", "Semester"], default: "Semester" },
    yearNumber: { type: Number, default: null },
    fromStructure: { type: Boolean, default: false },   // true = auto-created from batch fee structure
    structureItemId: { type: mongoose.Schema.Types.ObjectId, default: null },
    amountOverridden: { type: Boolean, default: false }, // set true if master manually edits the amount
  },
  { timestamps: true }
);

const feeSemesterSchema = new mongoose.Schema(
  {
    semesterNumber: { type: Number, required: true, min: 1 },
    items: { type: [feeItemSchema], default: [] },
  },
  { _id: false }
);

const documentSchema = new mongoose.Schema(
  {
    name: { type: String, trim: true },
    category: {
      type: String,
      enum: [
        "Identity Proof", "Address Proof", "Passport", "Community Certificate",
        "10th Marksheet", "12th Marksheet",
        "Transfer Certificate", "Migration Certificate", "Photo",
        "Internship Certificate", "Semester Certificate", "Course Completion Certificate", "Other",
      ],
    },
    semester: { type: String, trim: true }, // e.g. "Semester 3" — only relevant for Semester Certificate category
    fileUrl: { type: String, trim: true },
    fileName: { type: String, trim: true },
    side: { type: String, enum: ["front", "back"], default: null },
    verified: { type: Boolean, default: false }, // defaults checked/verified per current UI behavior
    verifiedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
    verifiedByName: { type: String, trim: true, default: null },
    verifiedAt: { type: Date, default: null },
    reuploadRequested: { type: Boolean, default: false },
reuploadReason: { type: String, trim: true, default: null },
reuploadRequestedAt: { type: Date, default: null },
  },
  { timestamps: true }
);

const studentSchema = new mongoose.Schema(
  {
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },

    collegeId: { type: mongoose.Schema.Types.ObjectId, ref: "College", required: true },
    branchId: { type: mongoose.Schema.Types.ObjectId, required: true }, // sub-doc id within College.branches
    departmentId: { type: mongoose.Schema.Types.ObjectId, required: true }, // sub-doc id within branch.departments
    batchId: { type: mongoose.Schema.Types.ObjectId, required: true }, // sub-doc id within department.batches
    sectionId: { type: mongoose.Schema.Types.ObjectId, required: true }, // sub-doc id within batch.sections

    currentClassId: { type: mongoose.Schema.Types.ObjectId, required: true }, // this year's classroom (batch.classes sub-doc id)
    currentYearNumber: { type: Number, required: true, min: 1 }, // which academic year they're currently in
    currentSemesterNumber: { type: Number, min: 1, max: 2, default: 1 },

    classHistory: { type: [classHistorySchema], default: [] }, // full year-by-year classroom trail, including current

    roll: { type: String, required: true, trim: true },
    gender: { type: String, enum: ["Male", "Female", "Other"], required: true },
    bloodGroup: { type: String, enum: ["A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-"] },
    address: { type: String, trim: true },
    dateOfBirth: { type: Date, default: null },

    guardianName: { type: String, trim: true },
    guardianPhone: { type: String, trim: true },
    guardianRelation: { type: String, trim: true },   // ← add
guardianAddress: { type: String, trim: true },
studentProfile: { type: String, default: null },
resumeId: { type: mongoose.Schema.Types.ObjectId, ref: "Resume", default: null },

    status: { type: String, enum: ["Active", "Inactive"], default: "Active" },

    creatorId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },

    /* ================================================================ */
    /*  Personal — identity                                              */
    /* ================================================================ */
    nationality: { type: String, enum: ["Indian", "Other"], default: "Indian" },
    category: { type: String, enum: ["General", "OBC", "SC", "ST", "EWS", "Other"] },
    religion: { type: String, trim: true },
    motherTongue: { type: String, trim: true },
    identificationMark: { type: String, trim: true },
    aadharNumber: { type: String, trim: true },

    /* ---------------- Personal — contact ---------------- */
    personalEmail: { type: String, trim: true, lowercase: true },
    personalPhone: { type: String, trim: true },

    /* ---------------- Personal — address ---------------- */
    currentAddress: { type: String, trim: true },
    permanentAddress: { type: String, trim: true },
    sameAsCurrentAddress: { type: Boolean, default: false },

    /* ---------------- Personal — family ---------------- */
    fatherName: { type: String, trim: true },
    fatherOccupation: { type: String, trim: true },
    fatherPhone: { type: String, trim: true },
    motherName: { type: String, trim: true },
    motherOccupation: { type: String, trim: true },
    motherPhone: { type: String, trim: true },
    parentAnnualIncome: { type: Number, min: 0 },

    /* ---------------- Personal — siblings ---------------- */
    siblings: { type: [siblingSchema], default: [] },

    /* ================================================================ */
    /*  Academic                                                         */
    /* ================================================================ */
    tenthSchool: { type: String, trim: true },
    tenthPercentage: { type: String, trim: true },
    tenthYear: { type: Number },

    twelfthSchool: { type: String, trim: true },
    twelfthPercentage: { type: String, trim: true },
    twelfthYear: { type: Number },

    entranceExam: { type: String, trim: true },
    entranceRank: { type: String, trim: true },
    admissionNumber: { type: String, trim: true },
    previousInstitution: { type: String, trim: true },

    /* ---------------- UG history (postgrad students only) ---------------- */
    ugCourseName: { type: String, trim: true },
    ugInstitution: { type: String, trim: true },
    ugUniversity: { type: String, trim: true },
    ugPercentageOrCgpa: { type: String, trim: true },
    ugYearOfPassing: { type: Number },

    /* ---------------- Semester-wise marks, current course ---------------- */
    semesterMarks: { type: [semesterMarkSchema], default: [] },

    /* ================================================================ */
    /*  Internships — semester-wise                                      */
    /* ================================================================ */
    internships: { type: [internshipSchema], default: [] },

    /* ================================================================ */
    /*  Achievements                                                     */
    /* ================================================================ */
    achievements: { type: [achievementSchema], default: [] },

    /* ================================================================ */
    /*  Fees — semester-wise                                             */
    /* ================================================================ */
    fees: { type: [feeSemesterSchema], default: [] },

    /* ================================================================ */
    /*  Emergency contact                                                */
    /* ================================================================ */
    emergencyName: { type: String, trim: true },
    emergencyRelation: {
      type: String,
      enum: ["Parent", "Spouse", "Sibling", "Relative", "Friend", "Other"],
    },
    emergencyPhone: { type: String, trim: true },
    emergencyAddress: { type: String, trim: true },

    /* ================================================================ */
    /*  Documents                                                        */
    /* ================================================================ */
    documents: { type: [documentSchema], default: [] },
  },
  { timestamps: true }
);

const Student = mongoose.model("Student", studentSchema);

export default Student;