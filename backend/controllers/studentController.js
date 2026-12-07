import { notifyMastersOfActivity } from "../utils/notify.js";
import fs from "fs";
import path from "path";
import Student from "../models/studentModel.js";
import User from "../models/userModel.js";
import { checkRoleLink, attachRole, actingRole } from "../utils/userRoles.js";
import College from "../models/collegeModel.js";
import Course from "../models/courseModel.js";
import SecurityAlert from "../models/securityAlertModel.js";
import UnitUnlock from "../models/unitUnlockModel.js";
import StudentSubjectProgress from "../models/studentProgressModel.js";
import MaterialWatchProgress from "../models/materialWatchProgressModel.js";
import { applyFeeStructureToStudent } from "../utils/feeSync.js";
import ClassTimetable from "../models/classTimetableModel.js";
import Semester from "../models/semesterModel.js";
import Teacher from "../models/teacherModel.js";
import TeacherAttendance from "../models/teacherAttendanceModel.js";

function requireUser(req, res) {
  const userId = req.authUser?.userId || req.body.userId || req.query.userId;
  if (!userId) {
    res.status(400).json({ message: "userId is required" });
    return null;
  }
  return userId;
}

async function loadActingUser(userId, res) {
  const user = await User.findById(userId);
  if (!user) {
    res.status(404).json({ message: "Acting user not found" });
    return null;
  }
  return user;
}

async function resolveCourseInfo(student) {
  const college = await College.findById(student.collegeId);
  const branch = college?.branches?.id(student.branchId);
  const department = branch?.departments?.id(student.departmentId);
  if (!department?.courseId) return { courseId: null, courseName: null, departmentName: department?.name || null };

  const course = await Course.findById(department.courseId).select("name degreeType");
  return {
    courseId: department.courseId,
    courseName: course ? `${course.degreeType} - ${course.name}` : null,
    departmentName: department.name,
  };
}

async function notifyMasters({ actingUser, message }) {
  const masters = await User.find({ $or: [{ role: "master" }, { roles: "master" }] }).select("_id");
  const notifiedRoles = masters.map((m) => m._id.toString());

  const alertDoc = new SecurityAlert({
    role: actingUser.role,
    userId: actingUser._id,
    name: actingUser.name,
    message,
    notifiedRoles,
  });
  alertDoc.$locals.skipPush = true; // notifyMastersOfActivity below sends the bell + push
  await alertDoc.save();
  notifyMastersOfActivity({ actingUser, message, kind: "student" }); // bell + push (not awaited)
}

async function notifyUser({ userId, message }) {
  // Reuses SecurityAlert so it works with your existing notification
  // pipeline — notifiedRoles carries just this one user's id.
  const user = await User.findById(userId).select("role");
  if (!user) return;
  await SecurityAlert.create({
    role: user.role,
    userId,
    name: "System",
    message,
    notifiedRoles: [userId.toString()],
  });
}

function shapeStudent(student) {
  return {
    _id: student._id,
    userId: student.userId?._id || student.userId,
    name: student.userId?.name,
    email: student.userId?.email,
    phone: student.userId?.phone,
    collegeId: student.collegeId,
    branchId: student.branchId,
    departmentId: student.departmentId,
    batchId: student.batchId,
    sectionId: student.sectionId,
    currentClassId: student.currentClassId,
    currentYearNumber: student.currentYearNumber,
    currentSemesterNumber: student.currentSemesterNumber,
    classHistory: student.classHistory,
    roll: student.roll,
    gender: student.gender,
    bloodGroup: student.bloodGroup,
    address: student.address,
    guardianName: student.guardianName,
    guardianPhone: student.guardianPhone,
    guardianRelation: student.guardianRelation,   // ← add
guardianAddress: student.guardianAddress, 
studentProfile: student.studentProfile,
    dateOfBirth: student.dateOfBirth,
    status: student.status,
    createdAt: student.createdAt,

    // ---- Master details form fields ----
    nationality: student.nationality,
    category: student.category,
    religion: student.religion,
    motherTongue: student.motherTongue,
    identificationMark: student.identificationMark,
    aadharNumber: student.aadharNumber,
    personalEmail: student.userId?.email,
    personalPhone: student.userId?.phone,
    currentAddress: student.currentAddress,
    permanentAddress: student.permanentAddress,
    sameAsCurrentAddress: student.sameAsCurrentAddress,
    fatherName: student.fatherName,
    fatherOccupation: student.fatherOccupation,
    fatherPhone: student.fatherPhone,
    motherName: student.motherName,
    motherOccupation: student.motherOccupation,
    motherPhone: student.motherPhone,
    parentAnnualIncome: student.parentAnnualIncome,
    siblings: student.siblings,

    tenthSchool: student.tenthSchool,
    tenthPercentage: student.tenthPercentage,
    tenthYear: student.tenthYear,
    twelfthSchool: student.twelfthSchool,
    twelfthPercentage: student.twelfthPercentage,
    twelfthYear: student.twelfthYear,
    entranceExam: student.entranceExam,
    entranceRank: student.entranceRank,
    admissionNumber: student.admissionNumber,
    previousInstitution: student.previousInstitution,
    ugCourseName: student.ugCourseName,
    ugInstitution: student.ugInstitution,
    ugUniversity: student.ugUniversity,
    ugPercentageOrCgpa: student.ugPercentageOrCgpa,
    ugYearOfPassing: student.ugYearOfPassing,
    semesterMarks: student.semesterMarks,

    internships: student.internships,
    achievements: student.achievements,
    fees: student.fees,

    emergencyName: student.emergencyName,
    emergencyRelation: student.emergencyRelation,
    emergencyPhone: student.emergencyPhone,
    emergencyAddress: student.emergencyAddress,

    documents: student.documents,
  };
}

// Helper: walk down to the batch + section + class sub-docs for a given
// path, or null pieces if any hop is missing. Defaults to the batch's
// first section (Section 1) if sectionId isn't provided, for callers that
// haven't been updated to pass one yet.
function locateClass(college, branchId, departmentId, batchId, sectionId, classId) {
    const branch = college.branches.id(branchId);
    if (!branch) return {};
    const department = branch.departments.id(departmentId);
    if (!department) return { branch };
    const batch = department.batches.id(batchId);
    if (!batch) return { branch, department };
  
    let section = null;
    if (batch.sections && batch.sections.length > 0) {
      section = sectionId ? batch.sections.id(sectionId) : batch.sections[0];
    }
    if (!section) return { branch, department, batch };
  
    const cls = classId ? section.classes.id(classId) : null;
    return { branch, department, batch, section, cls };
  }

  // Locate a fee receipt by id across all semesters/items of a student.
function findReceipt(student, receiptId) {
  for (const sem of student.fees) {
    for (const item of sem.items) {
      const receipt = item.receipts.id(receiptId);
      if (receipt) return { sem, item, receipt };
    }
  }
  return null;
}

// Categories that count toward "KYC incomplete" — Passport/PAN deliberately excluded per business rule
const REQUIRED_KYC_CATEGORIES = [
  "Identity Proof",
  "Community Certificate",
  "Transfer Certificate",
  "Photo",
  "10th Marksheet",
  "12th Marksheet",
];

function getMissingKycCategories(student) {
  const docs = Array.isArray(student.documents) ? student.documents : [];
  const presentCategories = new Set(docs.map((d) => d.category));
  return REQUIRED_KYC_CATEGORIES.filter((cat) => !presentCategories.has(cat));
}

// POST /api/colleges/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId/sections/:sectionId/classes/:classId/students
// Body: { name, email, phone, roll, gender, bloodGroup, address, guardianName, guardianPhone, userId }
// userId here is the ACTING admin/director/teacher creating this student
export const createStudent = async (req, res) => {
    try {
      const { name, email, phone, roll, gender, bloodGroup, address, guardianName, guardianPhone } = req.body;
      const { collegeId, branchId, departmentId, batchId, sectionId, classId } = req.params;
  
      const actingUserId = requireUser(req, res);
      if (!actingUserId) return;
  
      if (!name?.trim()) return res.status(400).json({ message: "Student name is required" });
      // if (!email?.trim()) return res.status(400).json({ message: "Email is required" });
      if (!phone?.trim()) return res.status(400).json({ message: "Phone is required" });
      if (!roll?.trim()) return res.status(400).json({ message: "Roll number is required" });
      if (!gender) return res.status(400).json({ message: "Gender is required" });
  
      const actingUser = await loadActingUser(actingUserId, res);
      if (!actingUser) return;
  
      const college = await College.findById(collegeId);
      if (!college) return res.status(404).json({ message: "College not found" });
  
      const { branch, department, batch, section, cls } = locateClass(college, branchId, departmentId, batchId, sectionId, classId);
      if (!branch) return res.status(404).json({ message: "Branch not found" });
      if (!department) return res.status(404).json({ message: "Department not found" });
      if (!batch) return res.status(404).json({ message: "Batch not found" });
      if (!section) return res.status(404).json({ message: "Section not found" });
      if (!cls) return res.status(404).json({ message: "Classroom not found" });

      const normalizedEmail = email?.trim() ? email.trim().toLowerCase() : undefined;
    const normalizedPhone = phone.trim();

    const orConditions = [{ phone: normalizedPhone }];
    if (normalizedEmail) orConditions.push({ email: normalizedEmail }); 

    const existingUsers = await User.find({ $or: orConditions });
    let reuseUser = null;
    if (existingUsers.length > 0) {
      const link = checkRoleLink(existingUsers, { role: "student", email: normalizedEmail, phone: normalizedPhone, confirmed: req.body.linkExistingUser === true });
      if (link.status) return res.status(link.status).json(link.body);
      reuseUser = link.user;
    }

    const dupRoll = await Student.findOne({ batchId, sectionId: section._id, roll: roll.trim() });
    if (dupRoll) {
      return res.status(409).json({ message: "That roll number is already used in this batch" });
    }

    const newStudentUser = reuseUser
      ? await attachRole(reuseUser, "student")
      : await User.create({
          name: name.trim(),
          email: normalizedEmail,
          phone: normalizedPhone,
          password: null,
          role: "student",
        });

    const student = await Student.create({
        userId: newStudentUser._id,
        collegeId,
        branchId,
        departmentId,
        batchId,
        sectionId: section._id,
        currentClassId: cls._id,
        currentYearNumber: cls.yearNumber,
        currentSemesterNumber: cls.semesterNumber,
        classHistory: [{ yearNumber: cls.yearNumber, semesterNumber: cls.semesterNumber, classId: cls._id }],
        roll: roll.trim(),
        gender,
        bloodGroup,
        address: address?.trim(),
        guardianName: guardianName?.trim(),
        guardianPhone: guardianPhone?.trim(),
        creatorId: actingUserId,
      });
      applyFeeStructureToStudent(student, batch);
    await student.save();
      cls.students = (cls.students || 0) + 1;
      college.userId = actingUserId;
      await college.save();
  
      await notifyMasters({
        actingUser,
        message: `${actingUser.name} added student ${newStudentUser.name} (Roll ${student.roll}) to Year ${cls.yearNumber} - "${cls.label}" in "${section.label}", "${batch.label}", department "${department.name}", college "${college.name}".`,
      });

    const populated = await Student.findById(student._id).populate("userId", "name email phone");
    return res.status(201).json(shapeStudent(populated));
  } catch (error) {
    console.error("CREATE STUDENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/students?collegeId=&branchId=&departmentId=&batchId=&classId=
export const getStudents = async (req, res) => {
  try {
    const filter = {};
    if (req.query.collegeId) filter.collegeId = req.query.collegeId;
    if (req.query.branchId) filter.branchId = req.query.branchId;
    if (req.query.departmentId) filter.departmentId = req.query.departmentId;
    if (req.query.batchId) filter.batchId = req.query.batchId;
    if (req.query.sectionId) filter.sectionId = req.query.sectionId;
    if (req.query.classId) filter.currentClassId = req.query.classId;

    const students = await Student.find(filter).sort({ createdAt: -1 }).populate("userId", "name email phone status");
    return res.status(200).json(students.map(shapeStudent));
  } catch (error) {
    console.error("GET STUDENTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/students/:studentId
export const getStudentById = async (req, res) => {
  try {
    const student = await Student.findById(req.params.studentId).populate("userId", "name email phone status");
    if (!student) return res.status(404).json({ message: "Student not found" });
    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("GET STUDENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/students/:studentId/status
// Body: { status: "Active" | "Inactive", userId }
export const updateStudentStatus = async (req, res) => {
  try {
    const { status } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!["Active", "Inactive"].includes(status)) {
      return res.status(400).json({ message: "Status must be 'Active' or 'Inactive'" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    student.status = status;
    await student.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${status === "Active" ? "activated" : "deactivated"} student ${student.userId?.name} (Roll ${student.roll}).`,
    });

    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("UPDATE STUDENT STATUS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/students/:studentId/promote
// Body: { userId } — moves student to the next year's classroom within the same batch
export const promoteStudent = async (req, res) => {
  try {
    const { targetClassId } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!targetClassId) return res.status(400).json({ message: "targetClassId is required" });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    const college = await College.findById(student.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const { branch, department, batch, section } = locateClass(college, student.branchId, student.departmentId, student.batchId, student.sectionId, null);
    if (!section) return res.status(404).json({ message: "Section not found" });

    const targetClass = section.classes.id(targetClassId);
    if (!targetClass) return res.status(404).json({ message: "Target classroom not found" });

    const currentClass = section.classes.id(student.currentClassId);
    if (currentClass && currentClass.students > 0) currentClass.students -= 1;
    targetClass.students = (targetClass.students || 0) + 1;

    student.currentClassId = targetClass._id;
    student.currentYearNumber = targetClass.yearNumber;
    student.currentSemesterNumber = targetClass.semesterNumber;
    student.classHistory.push({ yearNumber: targetClass.yearNumber, semesterNumber: targetClass.semesterNumber, classId: targetClass._id });
    applyFeeStructureToStudent(student, batch);
    await student.save();

    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} promoted student ${student.userId?.name} (Roll ${student.roll}) to Year ${targetClass.yearNumber}, Semester ${targetClass.semesterNumber} — "${targetClass.label}" in "${batch.label}", department "${department?.name}", college "${college.name}".`,
    });

    const populated = await Student.findById(student._id).populate("userId", "name email phone");
    return res.status(200).json(shapeStudent(populated));
  } catch (error) {
    console.error("PROMOTE STUDENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/students/:studentId
// Body: { userId }
export const deleteStudent = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    const studentName = student.userId?.name || "Unknown";
    const roll = student.roll;

    const college = await College.findById(student.collegeId);
    if (college) {
      const { section } = locateClass(college, student.branchId, student.departmentId, student.batchId, student.sectionId, null);
      if (section) {
        const currentClass = section.classes.id(student.currentClassId);
        if (currentClass && currentClass.students > 0) currentClass.students -= 1;
      }
      college.userId = userId;
      await college.save();
    }

    if (student.userId) {
      await User.findByIdAndDelete(student.userId._id || student.userId);
    }
    await Student.findByIdAndDelete(req.params.studentId);

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} removed student ${studentName} (Roll ${roll}).`,
    });

    return res.status(200).json({ message: "Student deleted" });
  } catch (error) {
    console.error("DELETE STUDENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/students/:studentId/details
// Body: { name, email, phone, gender, bloodGroup, address, guardianName, guardianPhone, userId }
// Updates a student's editable profile fields. name/email/phone live on the
// linked User doc; the rest live directly on Student.
export const updateStudentDetails = async (req, res) => {
  try {
    const { name, email, phone, gender, bloodGroup, address, guardianName, guardianPhone, guardianRelation, guardianAddress, dateOfBirth, studentProfile } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const student = await Student.findById(req.params.studentId).populate("userId", "name email phone");
    if (!student) return res.status(404).json({ message: "Student not found" });

    if (name !== undefined && !name.trim()) {
      return res.status(400).json({ message: "Name cannot be empty" });
    }

    if (email !== undefined || phone !== undefined) {
      const normalizedEmail = email !== undefined ? email.trim().toLowerCase() : student.userId.email;
      const normalizedPhone = phone !== undefined ? phone.trim() : student.userId.phone;

      const conflict = await User.findOne({
        _id: { $ne: student.userId._id },
        $or: [{ email: normalizedEmail }, { phone: normalizedPhone }],
      });
      if (conflict) {
        return res.status(409).json({ message: "A user with that email or phone number already exists" });
      }

      // updateOne (not doc.save()) so an unrelated invalid field on the record cannot make this fail.
      const userSet = {};
      if (name !== undefined) userSet.name = name.trim();
      if (email !== undefined) userSet.email = normalizedEmail;
      if (phone !== undefined) userSet.phone = normalizedPhone;
      if (Object.keys(userSet).length) await User.updateOne({ _id: student.userId._id }, { $set: userSet });
    } else if (name !== undefined) {
      await User.updateOne({ _id: student.userId._id }, { $set: { name: name.trim() } });
    }

    // Update only the fields that were sent. student.save() re-validates the WHOLE student document, so one
    // missing/invalid value elsewhere (e.g. imported records) made this fail with "Something went wrong".
    const $set = {};
    const $unset = {};
    if (gender) $set.gender = gender; // gender is required - ignore a blank value
    if (bloodGroup !== undefined) {
      if (bloodGroup) $set.bloodGroup = bloodGroup;
      else $unset.bloodGroup = "";
    }
    if (address !== undefined) $set.address = String(address).trim();
    if (guardianName !== undefined) $set.guardianName = String(guardianName).trim();
    if (guardianPhone !== undefined) $set.guardianPhone = String(guardianPhone).trim();
    if (guardianRelation !== undefined) $set.guardianRelation = String(guardianRelation).trim();
    if (guardianAddress !== undefined) $set.guardianAddress = String(guardianAddress).trim();
    if (dateOfBirth !== undefined) {
      const d = dateOfBirth ? new Date(dateOfBirth) : null;
      $set.dateOfBirth = d && !Number.isNaN(d.getTime()) ? d : null;
    }
    if (studentProfile !== undefined) $set.studentProfile = studentProfile;
    const update = {};
    if (Object.keys($set).length) update.$set = $set;
    if (Object.keys($unset).length) update.$unset = $unset;
    if (Object.keys(update).length) await Student.updateOne({ _id: student._id }, update, { runValidators: true });

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated profile details for student ${name?.trim() || student.userId.name} (Roll ${student.roll}).`,
    });

    const populated = await Student.findById(student._id).populate("userId", "name email phone");
    return res.status(200).json(shapeStudent(populated));
  } catch (error) {
    console.error("UPDATE STUDENT DETAILS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/students/:studentId/profile-photo
// multipart/form-data — field name: "photo"
export const uploadStudentProfilePhoto = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!req.file) return res.status(400).json({ message: "No image file provided" });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    // Delete the old photo file if one exists, to avoid orphaned files piling up
    if (student.studentProfile) {
      const oldPath = path.join(process.cwd(), student.studentProfile);
      fs.unlink(oldPath, () => {}); // fire-and-forget, ignore errors
    }

    // Store only the relative path, e.g. "/uploads/students/abc123-169999.jpg"
    student.studentProfile = `/uploads/students/${req.file.filename}`;
    await student.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated the profile photo for student ${student.userId?.name} (Roll ${student.roll}).`,
    });

    const populated = await Student.findById(student._id).populate("userId", "name email phone");
    return res.status(200).json(shapeStudent(populated));
  } catch (error) {
    console.error("UPLOAD STUDENT PROFILE PHOTO ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/students/:studentId/personal
// Body: { dob, gender, bloodGroup, nationality, category, religion, motherTongue,
//         identificationMark, aadharNumber, personalEmail, personalPhone,
//         currentAddress, permanentAddress, sameAsCurrentAddress,
//         fatherName, fatherOccupation, fatherPhone, motherName, motherOccupation,
//         motherPhone, parentAnnualIncome, siblings, userId }
export const updateStudentPersonal = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    const {
      dob, gender, bloodGroup, nationality, category, religion, motherTongue,
      identificationMark, aadharNumber, personalEmail, personalPhone,
      currentAddress, permanentAddress, sameAsCurrentAddress,
      fatherName, fatherOccupation, fatherPhone, motherName, motherOccupation,
      motherPhone, parentAnnualIncome, siblings,
    } = req.body;

    // personalEmail / personalPhone live on the linked User doc, same as updateStudentDetails
    if (personalEmail !== undefined || personalPhone !== undefined) {
      const normalizedEmail = personalEmail !== undefined ? personalEmail.trim().toLowerCase() : student.userId.email;
      const normalizedPhone = personalPhone !== undefined ? personalPhone.trim() : student.userId.phone;

      const conflict = await User.findOne({
        _id: { $ne: student.userId._id },
        $or: [{ email: normalizedEmail }, { phone: normalizedPhone }],
      });
      if (conflict) {
        return res.status(409).json({ message: "A user with that email or phone number already exists" });
      }

      const userDoc = await User.findById(student.userId._id);
      if (personalEmail !== undefined) userDoc.email = normalizedEmail;
      if (personalPhone !== undefined) userDoc.phone = normalizedPhone;
      await userDoc.save();
    }

    if (dob !== undefined) student.dateOfBirth = dob || null;
    if (gender !== undefined) student.gender = gender || undefined;
if (bloodGroup !== undefined) student.bloodGroup = bloodGroup || undefined;
if (nationality !== undefined) student.nationality = nationality || undefined;
if (category !== undefined) student.category = category || undefined;
    if (religion !== undefined) student.religion = religion;
    if (motherTongue !== undefined) student.motherTongue = motherTongue;
    if (identificationMark !== undefined) student.identificationMark = identificationMark;
    if (aadharNumber !== undefined) student.aadharNumber = aadharNumber;
    // if (personalEmail !== undefined) student.personalEmail = personalEmail;
    // if (personalPhone !== undefined) student.personalPhone = personalPhone;
    if (currentAddress !== undefined) student.currentAddress = currentAddress;
    if (permanentAddress !== undefined) student.permanentAddress = permanentAddress;
    if (sameAsCurrentAddress !== undefined) student.sameAsCurrentAddress = sameAsCurrentAddress;
    if (fatherName !== undefined) student.fatherName = fatherName;
    if (fatherOccupation !== undefined) student.fatherOccupation = fatherOccupation;
    if (fatherPhone !== undefined) student.fatherPhone = fatherPhone;
    if (motherName !== undefined) student.motherName = motherName;
    if (motherOccupation !== undefined) student.motherOccupation = motherOccupation;
    if (motherPhone !== undefined) student.motherPhone = motherPhone;
    if (parentAnnualIncome !== undefined) student.parentAnnualIncome = parentAnnualIncome;
    if (siblings !== undefined) {
      student.siblings = siblings.map((s) => ({ ...s, relation: s.relation || undefined }));
    }

    // Auto-fill emergency contact from father/mother details if emergency contact is empty
const hasEmergencyContact = (student.emergencyName && student.emergencyName.trim()) ||
(student.emergencyPhone && student.emergencyPhone.trim());

if (!hasEmergencyContact) {
const effectiveFatherName = fatherName !== undefined ? fatherName : student.fatherName;
const effectiveFatherPhone = fatherPhone !== undefined ? fatherPhone : student.fatherPhone;
const effectiveMotherName = motherName !== undefined ? motherName : student.motherName;
const effectiveMotherPhone = motherPhone !== undefined ? motherPhone : student.motherPhone;

if (effectiveFatherName?.trim() || effectiveFatherPhone?.trim()) {
student.emergencyName = effectiveFatherName;
student.emergencyPhone = effectiveFatherPhone;
student.emergencyRelation = "Parent";
} else if (effectiveMotherName?.trim() || effectiveMotherPhone?.trim()) {
student.emergencyName = effectiveMotherName;
student.emergencyPhone = effectiveMotherPhone;
student.emergencyRelation = "Parent";
}
}

    await student.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated personal details for student ${student.userId?.name} (Roll ${student.roll}).`,
    });

    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("UPDATE STUDENT PERSONAL ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/students/:studentId/academic
// Body: { tenthSchool, tenthPercentage, tenthYear, twelfthSchool, twelfthPercentage,
//         twelfthYear, entranceExam, entranceRank, admissionNumber, previousInstitution,
//         ugCourseName, ugInstitution, ugUniversity, ugPercentageOrCgpa, ugYearOfPassing,
//         semesterMarks, userId }
export const updateStudentAcademic = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    const {
      tenthSchool, tenthPercentage, tenthYear, twelfthSchool, twelfthPercentage,
      twelfthYear, entranceExam, entranceRank, admissionNumber, previousInstitution,
      ugCourseName, ugInstitution, ugUniversity, ugPercentageOrCgpa, ugYearOfPassing,
      semesterMarks,
    } = req.body;

    if (tenthSchool !== undefined) student.tenthSchool = tenthSchool;
    if (tenthPercentage !== undefined) student.tenthPercentage = tenthPercentage;
    if (tenthYear !== undefined) student.tenthYear = tenthYear;
    if (twelfthSchool !== undefined) student.twelfthSchool = twelfthSchool;
    if (twelfthPercentage !== undefined) student.twelfthPercentage = twelfthPercentage;
    if (twelfthYear !== undefined) student.twelfthYear = twelfthYear;
    if (entranceExam !== undefined) student.entranceExam = entranceExam;
    if (entranceRank !== undefined) student.entranceRank = entranceRank;
    if (admissionNumber !== undefined) student.admissionNumber = admissionNumber;
    if (previousInstitution !== undefined) student.previousInstitution = previousInstitution;
    if (ugCourseName !== undefined) student.ugCourseName = ugCourseName;
    if (ugInstitution !== undefined) student.ugInstitution = ugInstitution;
    if (ugUniversity !== undefined) student.ugUniversity = ugUniversity;
    if (ugPercentageOrCgpa !== undefined) student.ugPercentageOrCgpa = ugPercentageOrCgpa;
    if (ugYearOfPassing !== undefined) student.ugYearOfPassing = ugYearOfPassing;
    if (semesterMarks !== undefined) student.semesterMarks = semesterMarks;

    await student.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated academic details for student ${student.userId?.name} (Roll ${student.roll}).`,
    });

    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("UPDATE STUDENT ACADEMIC ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PUT /api/students/:studentId/internships
// Body: { internships: [...], userId } — full replace, matches the form's semester-wise state
export const updateStudentInternships = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    const { internships } = req.body;
if (internships === undefined) return res.status(400).json({ message: "internships is required" });
student.internships = internships.map((it) => ({ ...it, status: it.status || undefined }));
    await student.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated internship records for student ${student.userId?.name} (Roll ${student.roll}).`,
    });

    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("UPDATE STUDENT INTERNSHIPS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* ------------------------------------------------------------------ */
/*  Internships — single-record endpoints (used by the student portal)  */
/*  POST   /api/students/:studentId/internships                         */
/*  PATCH  /api/students/:studentId/internships/:internshipId           */
/*  DELETE /api/students/:studentId/internships/:internshipId           */
/*  Student -> notifies class teacher + masters.                        */
/*  Master/others -> notifies masters (same as the full-replace PUT).   */
/* ------------------------------------------------------------------ */

// Same rule as the master's details form: semesters unlocked = (year - 1) * 2 + 1
function maxInternshipSemester(student) {
  // currentSemesterNumber is 1 or 2 *within* the year, so convert to an absolute semester
  return ((student.currentYearNumber || 1) - 1) * 2 + (student.currentSemesterNumber || 1);
}

// Class teacher's User id for the student's current class (same lookup the leave flow uses)
async function findClassTeacherUserId(student) {
  const timetable = await ClassTimetable.findOne({
    branchId: student.branchId,
    departmentId: student.departmentId,
    batchId: student.batchId,
    sectionId: student.sectionId,
    classId: student.currentClassId,
  });
  if (!timetable) return null;
  const activeSem = await Semester.findOne({ branchId: student.branchId, status: "Active" }).select("_id");
  const entry =
    (activeSem && timetable.timetableHistory.find((h) => String(h.semesterId) === String(activeSem._id))) ||
    timetable.timetableHistory.find((h) => h.isActive) ||
    null;
  if (!entry?.classTeacherId) return null;
  const teacher = await Teacher.findById(entry.classTeacherId).select("userId");
  return teacher?.userId || null;
}

async function notifyInternshipChange({ actingUser, student, byStudent, message }) {
  await notifyMasters({ actingUser, message });
  if (!byStudent) return;
  const teacherUserId = await findClassTeacherUserId(student);
  if (!teacherUserId) return;
  await SecurityAlert.create({
    role: "student",
    userId: actingUser._id,
    name: actingUser.name,
    message,
    notifiedRoles: [String(teacherUserId)],
  });
}

async function loadInternshipContext(req, res) {
  const userId = requireUser(req, res);
  if (!userId) return null;
  const actingUser = await loadActingUser(userId, res);
  if (!actingUser) return null;
  const student = await Student.findById(req.params.studentId).populate("userId", "name");
  if (!student) {
    res.status(404).json({ message: "Student not found" });
    return null;
  }
  const byStudent = actingRole(req, actingUser) === "student";
  if (byStudent && String(student.userId?._id) !== String(actingUser._id)) {
    res.status(403).json({ message: "You can only manage your own internships" });
    return null;
  }
  return { actingUser, student, byStudent };
}

// Returns { data } or { error }
function cleanInternshipBody(body, student) {
  const semesterNumber = Number(body.semesterNumber);
  const max = maxInternshipSemester(student);
  if (!Number.isInteger(semesterNumber) || semesterNumber < 1 || semesterNumber > max) {
    return { error: `Semester must be between 1 and ${max}` };
  }
  const companyName = String(body.companyName || "").trim();
  const role = String(body.role || "").trim();
  if (!companyName) return { error: "Company name is required" };
  if (!role) return { error: "Role is required" };
  const status = ["Ongoing", "Completed", "Upcoming"].includes(body.status) ? body.status : "Ongoing";
  const startDate = body.startDate ? new Date(body.startDate) : null;
  const endDate = body.endDate ? new Date(body.endDate) : null;
  if (startDate && endDate && endDate < startDate) return { error: "End date cannot be before start date" };
  return {
    data: {
      semesterNumber,
      companyName,
      role,
      startDate,
      endDate,
      status,
      stipend: String(body.stipend || "").trim(),
      description: String(body.description || "").trim(),
      certificate: {
        // only accept paths our own upload endpoint produced
        fileUrl: String(body.certificate?.fileUrl || "").startsWith("/uploads/students/") ? body.certificate.fileUrl : "",
        fileName: body.certificate?.fileName || "",
      },
    },
  };
}

export const createStudentInternship = async (req, res) => {
  try {
    const ctx = await loadInternshipContext(req, res);
    if (!ctx) return;
    const { actingUser, student, byStudent } = ctx;

    const { data, error } = cleanInternshipBody(req.body, student);
    if (error) return res.status(400).json({ message: error });

    student.internships.push(data);
    await student.save();

    await notifyInternshipChange({
      actingUser, student, byStudent,
      message: `${student.userId?.name} (Roll ${student.roll}) added an internship at ${data.companyName} for Semester ${data.semesterNumber}.`,
    });
    return res.status(201).json(shapeStudent(student));
  } catch (error) {
    console.error("CREATE STUDENT INTERNSHIP ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

export const updateStudentInternship = async (req, res) => {
  try {
    const ctx = await loadInternshipContext(req, res);
    if (!ctx) return;
    const { actingUser, student, byStudent } = ctx;

    const item = student.internships.id(req.params.internshipId);
    if (!item) return res.status(404).json({ message: "Internship not found" });

    const { data, error } = cleanInternshipBody(req.body, student);
    if (error) return res.status(400).json({ message: error });

    item.set(data);
    await student.save();

    await notifyInternshipChange({
      actingUser, student, byStudent,
      message: `${student.userId?.name} (Roll ${student.roll}) updated the internship at ${data.companyName} (Semester ${data.semesterNumber}).`,
    });
    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("UPDATE STUDENT INTERNSHIP ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

export const deleteStudentInternship = async (req, res) => {
  try {
    const ctx = await loadInternshipContext(req, res);
    if (!ctx) return;
    const { actingUser, student, byStudent } = ctx;

    const item = student.internships.id(req.params.internshipId);
    if (!item) return res.status(404).json({ message: "Internship not found" });
    const label = `${item.companyName || "an internship"} (Semester ${item.semesterNumber})`;

    student.internships.pull({ _id: req.params.internshipId });
    await student.save();

    await notifyInternshipChange({
      actingUser, student, byStudent,
      message: `${student.userId?.name} (Roll ${student.roll}) removed the internship at ${label}.`,
    });
    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("DELETE STUDENT INTERNSHIP ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PUT /api/students/:studentId/achievements
// Body: { achievements: [...], userId } — full replace
export const updateStudentAchievements = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    const { achievements } = req.body;
    if (achievements === undefined) return res.status(400).json({ message: "achievements is required" });
student.achievements = achievements.map((a) => ({ ...a, category: a.category || undefined }));
    await student.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated achievement records for student ${student.userId?.name} (Roll ${student.roll}).`,
    });

    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("UPDATE STUDENT ACHIEVEMENTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PUT /api/students/:studentId/fees
// Body: { fees: [...], userId } — full replace, matches the form's semester-wise fee state
export const updateStudentFees = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    const { fees } = req.body;
if (fees === undefined) return res.status(400).json({ message: "fees is required" });
// student.fees = fees.map((sem) => ({
//   ...sem,
//   items: (sem.items || []).map((item) => ({
//     ...item,
//     feeType: item.feeType || undefined,
//     receipts: (item.receipts || []).map((r) => ({ ...r, mode: r.mode || undefined })),
//   })),
// }));
const oldItems = new Map();
for (const sem of student.fees) {
  for (const it of sem.items) oldItems.set(String(it._id), it);
}

student.fees = fees.map((sem) => ({
  ...sem,
  items: (sem.items || []).map((item) => {
    const old = item._id ? oldItems.get(String(item._id)) : null;
    const amountChanged = old && Number(old.amount) !== Number(item.amount);
    return {
      ...item,
      feeType: item.feeType || undefined,
      feeScope: item.feeScope || old?.feeScope || "Semester",
      yearNumber: item.yearNumber ?? old?.yearNumber ?? null,
      fromStructure: item.fromStructure ?? old?.fromStructure ?? false,
      structureItemId: item.structureItemId ?? old?.structureItemId ?? null,
      amountOverridden: amountChanged ? true : (item.amountOverridden ?? old?.amountOverridden ?? false),
      receipts: (item.receipts || []).map((r) => ({
        ...r,
        mode: r.mode || undefined,
        status: r.status || "Confirmed",
        submittedByStudent: r.submittedByStudent ?? false,
      })),
    };
  }),
}));
    await student.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated fee records for student ${student.userId?.name} (Roll ${student.roll}).`,
    });

    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("UPDATE STUDENT FEES ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/students/:studentId/emergency-contact
// Body: { emergencyName, emergencyRelation, emergencyPhone, emergencyAddress, userId }
export const updateStudentEmergencyContact = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    const { emergencyName, emergencyRelation, emergencyPhone, emergencyAddress } = req.body;

    if (emergencyName !== undefined) student.emergencyName = emergencyName;
    if (emergencyRelation !== undefined) student.emergencyRelation = emergencyRelation || undefined;
    if (emergencyPhone !== undefined) student.emergencyPhone = emergencyPhone;
    if (emergencyAddress !== undefined) student.emergencyAddress = emergencyAddress;

    await student.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated emergency contact for student ${student.userId?.name} (Roll ${student.roll}).`,
    });

    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("UPDATE STUDENT EMERGENCY CONTACT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PUT /api/students/:studentId/documents
// Body: { documents: [...], userId } — full replace
export const updateStudentDocuments = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    const { documents } = req.body;
    if (documents === undefined) return res.status(400).json({ message: "documents is required" });

    const existingDocs = Array.isArray(student.documents) ? student.documents : [];

    // Block any change (edit or removal) to a currently-verified document
    for (const oldDoc of existingDocs) {
      if (!oldDoc.verified) continue;
      const stillPresentUnchanged = documents.find(
        (d) => d.category === oldDoc.category && d.name === oldDoc.name && d.side === oldDoc.side && d.fileUrl === oldDoc.fileUrl && d.verified === true
      );
      if (!stillPresentUnchanged) {
        return res.status(403).json({ message: `"${oldDoc.name}" is verified and cannot be modified or removed.` });
      }
    }

    // ---- Work out what actually happened, for an accurate message ----
    const oldByKey = new Map(
      existingDocs.map((d) => [`${d.category}__${d.name}__${d.side || ""}`, d])
    );
    const newKeys = new Set(documents.map((d) => `${d.category}__${d.name}__${d.side || ""}`));

    const removedNames = existingDocs
    .filter((d) => !newKeys.has(`${d.category}__${d.name}__${d.side || ""}`))
    .map((d) => d.name);

    const addedNames = [];
    const replacedNames = [];
    for (const d of documents) {
      const key = `${d.category}__${d.name}__${d.side || ""}`;
      const old = oldByKey.get(key);
      if (!old) addedNames.push(d.name);
      else if (old.fileUrl !== d.fileUrl) replacedNames.push(d.name);
    }

    student.documents = documents.map((d) => ({
      ...d, category: d.category || undefined, verifiedBy: d.verifiedBy || null, verifiedByName: d.verifiedByName || null, verifiedAt: d.verifiedAt || null,
    }));
    await student.save();

    let action;
    if (removedNames.length && !addedNames.length && !replacedNames.length) {
      action = `deleted document(s) ${removedNames.join(", ")}`;
    } else if (replacedNames.length) {
      action = `re-uploaded document(s) ${replacedNames.join(", ")}`;
    } else if (addedNames.length) {
      action = `added document(s) ${addedNames.join(", ")}`;
    } else {
      action = "updated documents";
    }

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${action} for student ${student.userId?.name} (Roll ${student.roll}).`,
    });

    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("UPDATE STUDENT DOCUMENTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/students/:studentId/upload-file
// multipart/form-data — field name: "file"
// Returns { fileUrl, fileName } — frontend attaches this to the document/receipt/certificate object, then saves that array normally via PUT
export const uploadStudentFile = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!req.file) return res.status(400).json({ message: "No file provided" });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const student = await Student.findById(req.params.studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const fileUrl = `/uploads/students/${req.params.studentId}/documents/${req.file.filename}`;

    return res.status(200).json({ fileUrl, fileName: req.file.originalname });
  } catch (error) {
    console.error("UPLOAD STUDENT FILE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/students/:studentId/documents/:documentId/request-reupload
// Body: { remarks, userId } — flips doc to unverified + notifies the student and all masters
export const requestStudentDocumentReupload = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const { remarks } = req.body;

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    const doc = student.documents.id(req.params.documentId);
    if (!doc) return res.status(404).json({ message: "Document not found" });

    doc.verified = false;
    doc.verifiedBy = null;
    doc.verifiedByName = null;
    doc.verifiedAt = null;
    doc.reuploadRequested = true;
doc.reuploadReason = remarks?.trim() || null;
doc.reuploadRequestedAt = new Date();
    await student.save();

    const remarkSuffix = remarks?.trim() ? ` Reason: ${remarks.trim()}` : "";

    await notifyUser({
      userId: student.userId?._id || student.userId,
      message: `${actingUser.name} requested you re-upload "${doc.name}" (${doc.category}).${remarkSuffix}`,
    });

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} requested re-upload of "${doc.name}" (${doc.category}) from student ${student.userId?.name} (Roll ${student.roll}).${remarkSuffix}`,
    });

    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("REQUEST STUDENT DOCUMENT REUPLOAD ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/students/by-user/:userId
export const getStudentByUserId = async (req, res) => {
  try {
    const student = await Student.findOne({ userId: req.params.userId }).populate("userId", "name email phone status");
    if (!student) return res.status(404).json({ message: "Student not found" });
    const { courseId, courseName, departmentName } = await resolveCourseInfo(student);
    return res.status(200).json({ ...shapeStudent(student), courseId, courseName, departmentName });
  } catch (error) {
    console.error("GET STUDENT BY USER ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/students/:studentId/current-subjects
// Resolves Student -> College -> Department -> Course, then returns
// just the subjects for the student's current year + semester.
export const getStudentCurrentSubjects = async (req, res) => {
  try {
    const student = await Student.findById(req.params.studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const college = await College.findById(student.collegeId);
    const branch = college?.branches?.id(student.branchId);
    const department = branch?.departments?.id(student.departmentId);
    if (!department?.courseId) {
      return res.status(200).json({ courseName: null, semesterLabel: null, subjects: [] });
    }

    const course = await Course.findById(department.courseId);
    if (!course) return res.status(200).json({ courseName: null, semesterLabel: null, subjects: [] });

    const year = course.years.find((y) => y.label === `Year ${student.currentYearNumber}`)
      || course.years[student.currentYearNumber - 1];
    const semester = year?.semesters?.[student.currentSemesterNumber - 1] || null;

    // Which subjects have Unit 1 unlocked for this student's batch?
    const unlocks = await UnitUnlock.find({ batchId: student.batchId, status: "Active" });
    const unlockedSubjectIds = new Set(unlocks.map((u) => String(u.subjectId)));

    // Student's own progress, for per-unit completion counts
    const progresses = await StudentSubjectProgress.find({
      studentId: student._id,
      subjectId: { $in: (semester?.subjects || []).map((s) => s._id) },
    });
    const progressBySubject = new Map(progresses.map((p) => [String(p.subjectId), p]));

    const subjects = (semester?.subjects || []).map((s) => {
      const isUnlocked = unlockedSubjectIds.has(String(s._id));
      const progress = progressBySubject.get(String(s._id));
      const completedUnits = progress ? progress.units.filter((u) => u.completed).length : 0;

      return {
        _id: s._id,
        code: s.code,
        name: s.name,
        totalUnits: s.units?.length || 0,
        completedUnits,
        locked: !isUnlocked,
      };
    });

    return res.status(200).json({
      courseName: `${course.degreeType} - ${course.name}`,
      semesterLabel: semester?.label || `Semester ${student.currentSemesterNumber}`,
      subjects,
    });
  } catch (error) {
    console.error("GET STUDENT CURRENT SUBJECTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/students/:studentId/subjects/:subjectId/units/:unitId
// Returns one unit's materials for a student's current subject.
export const getStudentUnitMaterials = async (req, res) => {
  try {
    const student = await Student.findById(req.params.studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const college = await College.findById(student.collegeId);
    const branch = college?.branches?.id(student.branchId);
    const department = branch?.departments?.id(student.departmentId);
    if (!department?.courseId) return res.status(404).json({ message: "Course not found" });

    const course = await Course.findById(department.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    const year = course.years.find((y) => y.label === `Year ${student.currentYearNumber}`)
      || course.years[student.currentYearNumber - 1];
    const semester = year?.semesters?.[student.currentSemesterNumber - 1];
    const subject = semester?.subjects?.id(req.params.subjectId);
    if (!subject) return res.status(404).json({ message: "Subject not found" });

    const unit = subject.units?.id(req.params.unitId);
    if (!unit) return res.status(404).json({ message: "Unit not found" });

    return res.status(200).json({
      _id: unit._id,
      courseId: course._id,
      name: unit.name,
      subjectName: subject.name,
      materials: (unit.materials || []).map((m) => ({ _id: m._id, type: m.type, name: m.name, size: m.size })),
      // questionBank: (unit.questionBank || []).map((q) => ({ _id: q._id, type: q.type, kind: q.kind, name: q.name, size: q.size })),
    });
  } catch (error) {
    console.error("GET STUDENT UNIT MATERIALS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/students/:studentId/subjects/:subjectId
export const getStudentSubjectDetail = async (req, res) => {
  try {
    const student = await Student.findById(req.params.studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const college = await College.findById(student.collegeId);
    const branch = college?.branches?.id(student.branchId);
    const department = branch?.departments?.id(student.departmentId);
    if (!department?.courseId) return res.status(404).json({ message: "Course not found" });

    const course = await Course.findById(department.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    const year = course.years.find((y) => y.label === `Year ${student.currentYearNumber}`)
      || course.years[student.currentYearNumber - 1];
    const semester = year?.semesters?.[student.currentSemesterNumber - 1];
    const subject = semester?.subjects?.id(req.params.subjectId);
    if (!subject) return res.status(404).json({ message: "Subject not found" });

    const progress = await StudentSubjectProgress.findOne({ studentId: student._id, subjectId: subject._id });
    const { default: AssessmentModel } = await import("../models/assessmentModel.js");
    const finalConfigured = !!(await AssessmentModel.exists({ subjectId: subject._id, type: "Final", status: "Published" }));
    const fp = progress?.finalAssessment;

    return res.status(200).json({
      _id: subject._id,
      code: subject.code,
      name: subject.name,
      finalAssessment: {
        configured: finalConfigured,
        unlocked: !!fp?.unlocked,
        completed: !!fp?.completed,
        bestScorePercentage: fp?.bestScorePercentage || 0,
        attemptCount: fp?.attempts?.length || 0,
      },
      units: (subject.units || []).map((u, idx) => {
        const unitOrder = idx + 1;
        const up = progress?.units.find((pu) => pu.unitOrder === unitOrder);
        return {
          _id: u._id,
          name: u.name,
          order: unitOrder,
          unlocked: !!up?.unlocked,
          completed: !!up?.completed,
          bestScorePercentage: up?.bestScorePercentage || 0,
        };
      }),
    });
  } catch (error) {
    console.error("GET STUDENT SUBJECT DETAIL ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/students/:studentId/videos
export const getStudentVideos = async (req, res) => {
  try {
    const student = await Student.findById(req.params.studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const college = await College.findById(student.collegeId);
    const branch = college?.branches?.id(student.branchId);
    const department = branch?.departments?.id(student.departmentId);
    if (!department?.courseId) return res.status(200).json({ videos: [] });

    const course = await Course.findById(department.courseId);
    const year = course.years.find((y) => y.label === `Year ${student.currentYearNumber}`)
      || course.years[student.currentYearNumber - 1];
    const semester = year?.semesters?.[student.currentSemesterNumber - 1];
    if (!semester) return res.status(200).json({ videos: [] });

    const unlocks = await UnitUnlock.find({ sectionId: student.sectionId, status: "Active" });
    const unlockedUnitIds = new Set(unlocks.map((u) => String(u.unitId)));

    const progresses = await StudentSubjectProgress.find({
      studentId: student._id,
      subjectId: { $in: semester.subjects.map((s) => s._id) },
    });

    const videos = [];
    for (const subject of semester.subjects) {
      subject.units.forEach((unit, idx) => {
        const unitOrder = idx + 1;
        const progress = progresses.find((p) => String(p.subjectId) === String(subject._id));
        const unitProgress = progress?.units.find((u) => u.unitOrder === unitOrder);
        const isUnlocked = unlockedUnitIds.has(String(unit._id)) || !!unitProgress?.unlocked;

        unit.materials.filter((m) => m.type === "Video").forEach((m) => {
          videos.push({
            _id: m._id,
            name: m.name,
            unitId: unit._id,
            unitName: unit.name,
            subjectId: subject._id,
            subjectName: subject.name,
            courseId: course._id,
            unlocked: isUnlocked,
          });
        });
      });
    }

    return res.status(200).json({ videos });
  } catch (error) {
    console.error("GET STUDENT VIDEOS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/students/:studentId/watch-progress?materialIds=id1,id2,id3
export const getBulkWatchProgress = async (req, res) => {
  try {
    const { studentId } = req.params;
    const materialIds = (req.query.materialIds || "").split(",").filter(Boolean);
    if (materialIds.length === 0) return res.status(200).json({});

    const records = await MaterialWatchProgress.find({
      studentId,
      materialId: { $in: materialIds },
    });

    const byMaterialId = {};
    records.forEach((r) => {
      byMaterialId[String(r.materialId)] = {
        lastPositionSeconds: r.lastPositionSeconds,
        durationSeconds: r.durationSeconds,
        completed: r.completed,
      };
    });
    return res.status(200).json(byMaterialId);
  } catch (error) {
    console.error("GET BULK WATCH PROGRESS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/students/:studentId/timetable
// Resolves the student's current classroom (section+class for their
// current year), then returns that classroom's active timetable —
// shift periods, working hours, and slots — shaped for read-only display.
// Classes teachers added / changed for today (Add class, Change class) live in
// the teacher's attendance record, not in the fixed class timetable. Returns
// today's periods for this student's class so the app can show them.
async function getTodayExtraPeriods(student, college) {
  try {
    const now = new Date();
    const dateOnly = new Date(Date.UTC(now.getFullYear(), now.getMonth(), now.getDate()));
    const rows = await TeacherAttendance.aggregate([
      { $match: { "years.months.days.periods.classId": student.currentClassId } },
      { $unwind: "$years" },
      { $match: { "years.year": now.getFullYear() } },
      { $unwind: "$years.months" },
      { $match: { "years.months.month": now.getMonth() + 1 } },
      { $unwind: "$years.months.days" },
      { $match: { "years.months.days.date": dateOnly } },
      { $unwind: "$years.months.days.periods" },
      { $match: { "years.months.days.periods.classId": student.currentClassId } },
      { $project: { teacherId: 1, period: "$years.months.days.periods" } },
    ]);

    const out = [];
    const teacherCache = new Map();
    for (const r of rows) {
      const key = String(r.teacherId);
      if (!teacherCache.has(key)) {
        teacherCache.set(key, await Teacher.findById(r.teacherId).populate("userId", "name"));
      }
      const teacher = teacherCache.get(key);
      if (!teacher) continue;

      const p = r.period;
      const activeEntry = (teacher.timetableHistory || []).find((e) => e.isActive);
      const slot = p.timetableSlotId ? activeEntry?.slots.id(p.timetableSlotId) : null;
      let startTime = slot?.startTime;
      let endTime = slot?.endTime;
      if (!startTime && p.shiftId && p.periodDefId) {
        const branch = college?.branches?.id(teacher.branchId);
        const def = branch?.shifts?.id(p.shiftId)?.periods?.id(p.periodDefId);
        startTime = def?.startTime;
        endTime = def?.endTime;
      }
      if (!startTime) continue;

      out.push({
        period: p.period,
        subject: p.subject || p.period,
        teacherName: teacher.userId?.name || teacher.name || null,
        startTime,
        endTime: endTime || null,
        isSubstitute: !!p.isSubstitute,
        isSpecialClass: !!p.isSpecialClass,
      });
    }
    return out;
  } catch (err) {
    console.error("TODAY EXTRA PERIODS ERROR:", err);
    return []; // never break the timetable because of this
  }
}

export const getStudentTimetable = async (req, res) => {
  try {
    const student = await Student.findById(req.params.studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const college = await College.findById(student.collegeId);
    const branch = college?.branches?.id(student.branchId);
    const department = branch?.departments?.id(student.departmentId);
    const batch = department?.batches?.id(student.batchId);
    const section = batch?.sections?.id(student.sectionId);
    const cls = section?.classes?.id(student.currentClassId);

    if (!branch || !department || !batch || !section || !cls) {
      return res.status(200).json({ available: false, reason: "Your class assignment could not be found." });
    }

    const todayExtras = await getTodayExtraPeriods(student, college);

    if (!cls.timetableId) {
      return res.status(200).json({
        todayExtras,
        available: false,
        reason: "Your instructor hasn't set up a timetable for your class yet.",
        context: {
          collegeName: college.name,
          branchLabel: branch.label,
          departmentName: department.name,
          batchLabel: batch.label,
          sectionLabel: section.label,
          classLabel: cls.label,
          yearNumber: student.currentYearNumber,
          semesterNumber: student.currentSemesterNumber,
        },
      });
    }

    const ClassTimetable = (await import("../models/classTimetableModel.js")).default;
    const timetable = await ClassTimetable.findById(cls.timetableId)
  .populate({ path: "timetableHistory.classTeacherId", select: "userId", populate: { path: "userId", select: "name phone" } })
  .populate({ path: "timetableHistory.slots.teacherId", select: "userId", populate: { path: "userId", select: "name" } });

    const activeEntry = timetable?.timetableHistory.find((h) => h.isActive) || null;

    if (!activeEntry || (activeEntry.slots || []).length === 0) {
      return res.status(200).json({
        todayExtras,
        available: false,
        reason: "Your instructor hasn't set up a timetable for your class yet.",
        classTeacher: activeEntry?.classTeacherId
          ? { name: activeEntry.classTeacherId.userId?.name || null, phone: activeEntry.classTeacherId.userId?.phone || null }
          : null,
        context: {
          collegeName: college.name, branchLabel: branch.label, departmentName: department.name,
          batchLabel: batch.label, sectionLabel: section.label, classLabel: cls.label,
          yearNumber: student.currentYearNumber, semesterNumber: student.currentSemesterNumber,
        },
      });
    }

    // Match this entry's shift periods so the frontend can render columns
    // in the same order/labels the admin editor used, without a second
    // fetch. We infer the shift from the first slot's shiftId (a class
    // draws from one shift at a time in the current model).
    let shift = null;
    if (activeEntry?.slots?.length) {
      const firstShiftId = activeEntry.slots[0].shiftId;
      shift = branch.shifts.id(firstShiftId) || null;
    } else if (branch.shifts?.length) {
      shift = branch.shifts[0];
    }

    const classPeriods = shift?.periods || [];

    return res.status(200).json({
      available: true,
      todayExtras,
      context: {
        collegeName: college.name,
        branchLabel: branch.label,
        departmentName: department.name,
        batchLabel: batch.label,
        sectionLabel: section.label,
        classLabel: cls.label,
        yearNumber: student.currentYearNumber,
        semesterNumber: student.currentSemesterNumber,
      },
      workingHoursStart: activeEntry?.workingHoursStart || null,
      workingHoursEnd: activeEntry?.workingHoursEnd || null,
      periods: classPeriods.map((p) => ({
        periodId: p._id,
        label: p.label,
        startTime: p.startTime,
        endTime: p.endTime,
        type: p.type,
      })),
      classTeacher: activeEntry?.classTeacherId
  ? { name: activeEntry.classTeacherId.userId?.name || null, phone: activeEntry.classTeacherId.userId?.phone || null }
  : null,
      slots: (activeEntry?.slots || []).map((s) => ({
        day: s.day,
        periodId: s.periodId,
        periodLabel: s.periodLabel,
        startTime: s.startTime,
        endTime: s.endTime,
        subject: s.subject,
        subjectCode: s.subjectCode,
        teacherName: s.teacherId?.userId?.name || null,
        isLab: s.isLab,
        labRoom: s.labRoom,
      })),
    });
  } catch (error) {
    console.error("GET STUDENT TIMETABLE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/students/:studentId/marks-progress
// Per-subject average, computed only across units that are unlocked,
// using each unit's bestScorePercentage from StudentSubjectProgress.
export const getStudentMarksProgress = async (req, res) => {
  try {
    const student = await Student.findById(req.params.studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const college = await College.findById(student.collegeId);
    const branch = college?.branches?.id(student.branchId);
    const department = branch?.departments?.id(student.departmentId);
    if (!department?.courseId) {
      return res.status(200).json({ subjects: [] });
    }

    const course = await Course.findById(department.courseId);
    if (!course) return res.status(200).json({ subjects: [] });

    const year = course.years.find((y) => y.label === `Year ${student.currentYearNumber}`)
      || course.years[student.currentYearNumber - 1];
    const semester = year?.semesters?.[student.currentSemesterNumber - 1];
    if (!semester) return res.status(200).json({ subjects: [] });

    const unlocks = await UnitUnlock.find({ batchId: student.batchId, status: "Active" });
    const unlockedSubjectIds = new Set(unlocks.map((u) => String(u.subjectId)));

    const progresses = await StudentSubjectProgress.find({
      studentId: student._id,
      subjectId: { $in: semester.subjects.map((s) => s._id) },
    });
    const progressBySubject = new Map(progresses.map((p) => [String(p.subjectId), p]));

    const subjects = semester.subjects.map((s) => {
      const isUnlocked = unlockedSubjectIds.has(String(s._id));
      const progress = progressBySubject.get(String(s._id));
      const totalUnits = s.units?.length || 0;

      if (!isUnlocked || !progress) {
        return {
          _id: s._id,
          code: s.code,
          name: s.name,
          totalUnits,
          unlockedUnitsCount: 0,
          avgScore: null,
          locked: !isUnlocked,
        };
      }

      const unlockedUnits = progress.units.filter((u) => u.unlocked);
      const isDone = (a) => a.status !== "InProgress" && a.status !== "PendingApproval";
      // Average only units the student has actually attempted — unattempted units are not "0%".
      const attemptedUnits = unlockedUnits.filter((u) => (u.attempts || []).some(isDone));

      const avgScore = attemptedUnits.length
        ? Math.round(attemptedUnits.reduce((sum, u) => sum + (u.bestScorePercentage || 0), 0) / attemptedUnits.length)
        : null;

      return {
        _id: s._id,
        code: s.code,
        name: s.name,
        totalUnits,
        unlockedUnitsCount: unlockedUnits.length,
        attemptedUnitsCount: attemptedUnits.length,
        avgScore,
        locked: false,
        units: unlockedUnits.map((u) => ({
          unitOrder: u.unitOrder,
          name: s.units?.[u.unitOrder - 1]?.name || `Unit ${u.unitOrder}`,
          bestScorePercentage: u.bestScorePercentage || 0,
          attemptCount: (u.attempts || []).length,
          completed: !!u.completed,
        })),
        finalAssessment: progress.finalAssessment?.unlocked
          ? {
              unlocked: true,
              bestScorePercentage: progress.finalAssessment.bestScorePercentage || 0,
              attemptCount: (progress.finalAssessment.attempts || []).length,
              completed: !!progress.finalAssessment.completed,
            }
          : null,
      };
    });

    return res.status(200).json({
      semesterLabel: semester.label || `Semester ${student.currentSemesterNumber}`,
      subjects,
    });
  } catch (error) {
    console.error("GET STUDENT MARKS PROGRESS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/students/:studentId/documents/:documentId/verify
// Body: { verified: true|false, userId }
export const verifyStudentDocument = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const { verified } = req.body;
    if (typeof verified !== "boolean") {
      return res.status(400).json({ message: "verified must be true or false" });
    }

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    const doc = student.documents.id(req.params.documentId);
    if (!doc) return res.status(404).json({ message: "Document not found" });

    doc.verified = verified;
    doc.verifiedBy = verified ? actingUser._id : null;
    doc.verifiedByName = verified ? actingUser.name : null;
    doc.verifiedAt = verified ? new Date() : null;
    await student.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${verified ? "verified" : "unverified"} "${doc.name}" (${doc.category}) for student ${student.userId?.name} (Roll ${student.roll}).`,
    });

    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("VERIFY STUDENT DOCUMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/students/:studentId/fees/:semesterId/items/:itemId/submit-payment
// Body: { amount, date, mode, receiptFileUrl, receiptFileName, userId }
// Student-facing: adds a receipt to an existing fee item. Does not allow
// creating fee types or setting amounts — those remain master-controlled.
export const submitStudentFeePayment = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const { semesterId, itemId } = req.params;

    const { amount, date, mode, receiptFileUrl, receiptFileName } = req.body;
    if (!amount || Number(amount) <= 0) return res.status(400).json({ message: "A valid amount is required" });
    if (!date) return res.status(400).json({ message: "Payment date is required" });
    if (!receiptFileUrl) return res.status(400).json({ message: "Receipt file is required" });

    let student;
    let item;
    let semester;
    const MAX_RETRIES = 3;

    for (let attempt = 0; attempt < MAX_RETRIES; attempt++) {
      student = await Student.findById(req.params.studentId).populate("userId", "name");
      if (!student) return res.status(404).json({ message: "Student not found" });

      // Only the student themself may submit their own payment
      if (String(student.userId?._id || student.userId) !== String(userId)) {
        return res.status(403).json({ message: "Not authorized to submit payment for this student" });
      }

      semester = student.fees.find(s => s.semesterNumber === Number(semesterId));
      if (!semester) return res.status(404).json({ message: "Fee semester record not found" });

      item = semester.items.id(itemId);
      if (!item) return res.status(404).json({ message: "Fee item not found" });

      const alreadyPaid = (item.receipts || [])
      .filter((r) => r.status !== "Rejected")
      .reduce((sum, r) => sum + (r.amount || 0), 0);
    const balance = (item.amount || 0) - alreadyPaid;
      if (Number(amount) > balance) {
        return res.status(400).json({ message: `Amount exceeds remaining balance of ₹${balance}` });
      }

      item.receipts.push({
        amount: Number(amount),
        date,
        mode: mode || undefined,
        receiptFileUrl,
        receiptFileName,
        submittedByStudent: true,
        status: "Pending Review", // master reviews/confirms it
      });

      try {
        await student.save();
        break; // success — exit retry loop
      } catch (err) {
        if (err.name === "VersionError" && attempt < MAX_RETRIES - 1) {
          continue; // re-fetch fresh doc and retry
        }
        throw err;
      }
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    await notifyMasters({
      actingUser,
      message: `${student.userId?.name} (Roll ${student.roll}) submitted a payment of ₹${amount} for "${item.feeType}" (Semester ${semester.semesterNumber}). Awaiting confirmation.`,
    });

    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("SUBMIT STUDENT FEE PAYMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/students/:studentId/fees/receipts/:receiptId/resubmit
// multipart optional (field "file") OR JSON { receiptFileUrl, receiptFileName }
// Body: { amount?, date?, mode?, receiptFileUrl?, receiptFileName?, userId }
// Student replaces a receipt that is still Pending Review or was Rejected.
export const resubmitStudentFeeReceipt = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    if (String(student.userId?._id || student.userId) !== String(userId)) {
      return res.status(403).json({ message: "Not authorized to modify this receipt" });
    }

    const found = findReceipt(student, req.params.receiptId);
    if (!found) return res.status(404).json({ message: "Receipt not found" });
    const { item, sem, receipt } = found;

    if (!receipt.submittedByStudent) {
      return res.status(403).json({ message: "Only receipts you submitted can be changed." });
    }
    if (receipt.status === "Confirmed") {
      return res.status(403).json({ message: "This payment is verified and can no longer be changed." });
    }

    const { amount, date, mode, receiptFileUrl, receiptFileName } = req.body;

    if (amount !== undefined) {
      const amt = Number(amount);
      if (!amt || amt <= 0) return res.status(400).json({ message: "A valid amount is required" });
      const otherPaid = item.receipts
        .filter((r) => String(r._id) !== String(receipt._id) && r.status !== "Rejected")
        .reduce((sum, r) => sum + (r.amount || 0), 0);
      const balance = (item.amount || 0) - otherPaid;
      if (amt > balance) {
        return res.status(400).json({ message: `Amount exceeds remaining balance of ₹${balance}` });
      }
      receipt.amount = amt;
    }
    if (date) receipt.date = date;
    if (mode) receipt.mode = mode;
    if (receiptFileUrl) {
      receipt.receiptFileUrl = receiptFileUrl;
      receipt.receiptFileName = receiptFileName;
    }

    receipt.status = "Pending Review";
    receipt.reuploadRequested = false;
    receipt.reuploadReason = null;
    receipt.reuploadRequestedAt = null;
    await student.save();

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;
    await notifyMasters({
      actingUser,
      message: `${student.userId?.name} (Roll ${student.roll}) re-submitted a payment of ₹${receipt.amount} for "${item.feeType}" (Semester ${sem.semesterNumber}). Awaiting confirmation.`,
    });

    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("RESUBMIT FEE RECEIPT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/students/:studentId/fees/receipts/verify
// Body: { receiptIds: [..], verified: true|false, userId }
// Master verifies (or un-verifies) one or many receipts at once.
export const verifyStudentFeeReceipts = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const { receiptIds, verified } = req.body;
    if (!Array.isArray(receiptIds) || receiptIds.length === 0) {
      return res.status(400).json({ message: "receiptIds is required" });
    }
    if (typeof verified !== "boolean") {
      return res.status(400).json({ message: "verified must be true or false" });
    }

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    let total = 0;
    let count = 0;
    for (const id of receiptIds) {
      const found = findReceipt(student, id);
      if (!found) continue;
      const { receipt } = found;

      receipt.status = verified ? "Confirmed" : "Pending Review";
      receipt.verifiedBy = verified ? actingUser._id : null;
      receipt.verifiedByName = verified ? actingUser.name : null;
      receipt.verifiedAt = verified ? new Date() : null;
      receipt.reuploadRequested = false;
      receipt.reuploadReason = null;
      receipt.reuploadRequestedAt = null;
      total += receipt.amount || 0;
      count += 1;
    }

    if (count === 0) return res.status(404).json({ message: "No matching receipts found" });
    await student.save();

    if (verified) {
      await notifyUser({
        userId: student.userId?._id || student.userId,
        message: `${actingUser.name} verified ${count} fee payment${count > 1 ? "s" : ""} totalling ₹${total.toLocaleString("en-IN")}.`,
      });
    }

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${verified ? "verified" : "unverified"} ${count} fee payment(s) (₹${total.toLocaleString("en-IN")}) for student ${student.userId?.name} (Roll ${student.roll}).`,
    });

    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("VERIFY FEE RECEIPTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/students/:studentId/fees/receipts/:receiptId/request-reupload
// Body: { remarks, userId }
export const requestFeeReceiptReupload = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const { remarks } = req.body;

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    const found = findReceipt(student, req.params.receiptId);
    if (!found) return res.status(404).json({ message: "Receipt not found" });
    const { item, receipt } = found;

    receipt.status = "Rejected";
    receipt.verifiedBy = null;
    receipt.verifiedByName = null;
    receipt.verifiedAt = null;
    receipt.reuploadRequested = true;
    receipt.reuploadReason = remarks?.trim() || null;
    receipt.reuploadRequestedAt = new Date();
    // Allow the student to resubmit even for receipts entered by master
    receipt.submittedByStudent = true;
    await student.save();

    const suffix = remarks?.trim() ? ` Reason: ${remarks.trim()}` : "";

    await notifyUser({
      userId: student.userId?._id || student.userId,
      message: `${actingUser.name} asked you to re-upload the receipt of ₹${receipt.amount.toLocaleString("en-IN")} for "${item.feeType}".${suffix}`,
    });

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} requested re-upload of a ₹${receipt.amount.toLocaleString("en-IN")} fee receipt from student ${student.userId?.name} (Roll ${student.roll}).${suffix}`,
    });

    return res.status(200).json(shapeStudent(student));
  } catch (error) {
    console.error("REQUEST FEE RECEIPT REUPLOAD ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/students/batch-compliance?collegeId=&departmentId=&batchId=
// Returns counts + lists for: not-registered (password null) and
// KYC-incomplete (missing 1+ of the required categories) students in this batch.
export const getBatchComplianceSummary = async (req, res) => {
  try {
    const { collegeId, departmentId, batchId } = req.query;
    if (!collegeId || !departmentId || !batchId) {
      return res.status(400).json({ message: "collegeId, departmentId, and batchId are required" });
    }

    const students = await Student.find({ collegeId, departmentId, batchId }).populate(
      "userId",
      "name email phone password"
    );

    const notRegistered = [];
    const kycIncomplete = [];

    for (const s of students) {
      if (!s.userId?.password) {
        notRegistered.push({
          _id: s._id,
          name: s.userId?.name || "—",
          roll: s.roll,
          phone: s.userId?.phone || "—",
        });
      }

      const missing = getMissingKycCategories(s);
      if (missing.length > 0) {
        kycIncomplete.push({
          _id: s._id,
          name: s.userId?.name || "—",
          roll: s.roll,
          phone: s.userId?.phone || "—",
          missingDocs: missing,
        });
      }
    }

    return res.status(200).json({
      notRegisteredCount: notRegistered.length,
      notRegistered,
      kycIncompleteCount: kycIncomplete.length,
      kycIncomplete,
    });
  } catch (error) {
    console.error("GET BATCH COMPLIANCE SUMMARY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};