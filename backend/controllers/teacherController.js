import { notifyMastersOfActivity } from "../utils/notify.js";
import mongoose from "mongoose";
import Teacher from "../models/teacherModel.js";
import User from "../models/userModel.js";
import { checkRoleLink, attachRole, actingRole, hasRole, getRoles } from "../utils/userRoles.js";
import {
  resolveTeacher, listTeacherDocs, checkCanTeachInCollege, crossCollegeClash, describePlacements,
} from "../utils/teacherPlacements.js";
import Course from "../models/courseModel.js"
import College from "../models/collegeModel.js"
import SecurityAlert from "../models/securityAlertModel.js";
import TeacherAttendance from "../models/teacherAttendanceModel.js"; // add this import
import Student from "../models/studentModel.js";
import Assessment from "../models/assessmentModel.js";
import AssessmentOverride from "../models/assessmentOverrideModel.js";
import StudentSubjectProgress from "../models/studentProgressModel.js";
import Semester from "../models/semesterModel.js"; // ← add
import ClassTimetable from "../models/classTimetableModel.js";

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
  notifyMastersOfActivity({ actingUser, message, kind: "teacher" }); // bell + push (not awaited)
}

async function notifyUser({ userId, message }) {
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

function shapeTeacher(teacher) {
  return {
    _id: teacher._id,
    userId: teacher.userId?._id || teacher.userId,
    name: teacher.userId?.name,
    email: teacher.userId?.email,
    phone: teacher.userId?.phone,
    isMaster: teacher.userId?.role ? hasRole(teacher.userId, "master") : undefined,
    collegeId: teacher.collegeId,
    branchId: teacher.branchId,
    departmentIds: teacher.departmentIds,
    employeeId: teacher.employeeId,
    designation: teacher.designation,
    qualification: teacher.qualification,
    subjectsTaught: teacher.subjectsTaught,
    isHOD: teacher.isHOD,
    status: teacher.status,
    createdAt: teacher.createdAt,
    dateOfJoining: teacher.dateOfJoining,
    personal: teacher.personal,
    emergencyContact: teacher.emergencyContact,
    employment: teacher.employment,
    timetableHistory: teacher.timetableHistory,
    teachingAssignments: teacher.teachingAssignments,
    bankDetails: teacher.bankDetails,
    documents: teacher.documents,
    verification: teacher.verification,
  };
}

const norm = (s) => (s || "").toString().trim().toLowerCase().replace(/\s+/g, " ");

function resolveSubject(courseDoc, subjectName, preferredYearNumber) {
  if (!courseDoc || !subjectName) return { id: null, code: null };
  const target = norm(subjectName);

  const years = courseDoc.years || [];
  const ordered = [
    ...years.filter((y) => y.label === `Year ${preferredYearNumber}`),
    ...years.filter((y) => y.label !== `Year ${preferredYearNumber}`),
  ];

  for (const year of ordered) {
    for (const sem of year.semesters || []) {
      const match = (sem.subjects || []).find((sub) => norm(sub.name) === target);
      if (match) return { id: match._id, code: match.code || null };
    }
  }
  return { id: null, code: null };
}

const REQUIRED_TEACHER_KYC = [
  { category: "Identity Proof", name: "Aadhar Card", dualSided: true },
  { category: "Identity Proof", name: "PAN Card", dualSided: true },
  { category: "Bank Proof", name: "Bank Document (Passbook/Cheque Leaf)" },
  { category: "Photo", name: "Passport Size Photograph" },
];

function getMissingTeacherKyc(teacher) {
  const docs = Array.isArray(teacher.documents) ? teacher.documents : [];
  const has = (category, name, side) =>
    docs.some(
      (d) =>
        d.category === category &&
        d.name?.toLowerCase() === name.toLowerCase() &&
        (side ? d.side === side : true)
    );

  const missing = [];
  for (const req of REQUIRED_TEACHER_KYC) {
    if (req.dualSided) {
      const front = has(req.category, req.name, "front");
      const back = has(req.category, req.name, "back");
      if (!front && !back) missing.push(req.name);
      else if (!front) missing.push(`${req.name} (Front)`);
      else if (!back) missing.push(`${req.name} (Back)`);
    } else if (!has(req.category, req.name)) {
      missing.push(req.name);
    }
  }
  return missing;
}

function pickOverride(overrides, { collegeId, departmentId, batchId, courseId, batchLabel }) {
  const s = (v) => (v == null ? "" : String(v));
  const lbl = (v) => (v || "").toString().trim().toLowerCase();

  return (
    overrides.find(
      (o) => o.collegeId && s(o.collegeId) === s(collegeId) && s(o.departmentId) === s(departmentId) && s(o.batchId) === s(batchId)
    ) ||
    overrides.find(
      (o) => !o.collegeId && o.courseId && s(o.courseId) === s(courseId) && o.batchLabel && lbl(o.batchLabel) === lbl(batchLabel)
    ) ||
    overrides.find(
      (o) => !o.collegeId && o.courseId && s(o.courseId) === s(courseId) && !o.batchLabel
    ) ||
    null
  );
}

// POST /api/teachers
export const createTeacher = async (req, res) => {
  try {
    const {
      name, email, phone,
      collegeId, branchId, departmentIds,
      employeeId, designation, qualification,
      subjectsTaught, isHOD,
      dateOfJoining, personal, emergencyContact, employment,
    } = req.body;

    const actingUserId = requireUser(req, res);
    if (!actingUserId) return;

    if (!name || !name.trim()) return res.status(400).json({ message: "Teacher name is required" });
    if (!email || !email.trim()) return res.status(400).json({ message: "Email is required" });
    if (!phone || !phone.trim()) return res.status(400).json({ message: "Phone is required" });
    if (!collegeId) return res.status(400).json({ message: "College is required" });
    if (!branchId) return res.status(400).json({ message: "Branch is required" });
    if (!Array.isArray(departmentIds) || departmentIds.length === 0) {
      return res.status(400).json({ message: "At least one department is required" });
    }
    if (!employeeId) return res.status(400).json({ message: "Employee ID is required" });
    if (!designation) return res.status(400).json({ message: "Designation is required" });
    if (!qualification) return res.status(400).json({ message: "Qualification is required" });

    const actingUser = await loadActingUser(actingUserId, res);
    if (!actingUser) return;

    const college = await College.findById(collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const branch = college.branches.id(branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    for (const deptId of departmentIds) {
      if (!branch.departments.id(deptId)) {
        return res.status(404).json({ message: "One or more selected departments were not found in this branch" });
      }
    }

    const normalizedEmail = email.trim().toLowerCase();
    const normalizedPhone = phone.trim();

    const existingUsers = await User.find({
      $or: [{ email: normalizedEmail }, { phone: normalizedPhone }],
    });
    let reuseUser = null;
    let extraPlacement = false;
    let primaryDoc = null;
    if (existingUsers.length > 0) {
      const link = checkRoleLink(existingUsers, { role: "teacher", email: normalizedEmail, phone: normalizedPhone, confirmed: req.body.linkExistingUser === true });
      if (link.status && link.body?.code === "ALREADY_HAS_ROLE") {
        const u = existingUsers[0];
        const can = await checkCanTeachInCollege(u, collegeId);
        if (!can.ok) return res.status(can.status).json({ code: can.code, message: can.message });
        if (req.body.linkExistingUser !== true) {
          const where = (await describePlacements(u._id)).map((p) => p.collegeName).join(", ");
          return res.status(409).json({
            code: "USER_EXISTS",
            message: "A user with that email or phone number already exists",
            prompt: `${u.name} is a master and already teaches at ${where || "another college"}. Also add them as a teacher at ${college.name}? They keep one login and can switch college inside the Teacher portal.`,
            existingUser: { name: u.name, roles: getRoles(u) },
          });
        }
        reuseUser = u;
        extraPlacement = true;
        primaryDoc = can.docs?.[0] || null;
      } else {
        if (link.status) return res.status(link.status).json(link.body);
        reuseUser = link.user;
        const can = await checkCanTeachInCollege(reuseUser, collegeId);
        if (!can.ok) return res.status(can.status).json({ code: can.code, message: can.message });
      }
    }

    const dupEmployeeId = await Teacher.findOne({ branchId, employeeId });
    if (dupEmployeeId) {
      return res.status(409).json({ message: "That employee ID is already used in this branch" });
    }

    const newTeacherUser = reuseUser
      ? await attachRole(reuseUser, "teacher")
      : await User.create({
          name: name.trim(),
          email: normalizedEmail,
          phone: normalizedPhone,
          password: null,
          role: "teacher",
        });

    const teacher = await Teacher.create({
      userId: newTeacherUser._id,
      collegeId,
      branchId,
      departmentIds,
      employeeId: employeeId.trim(),
      designation,
      qualification,
      subjectsTaught: Array.isArray(subjectsTaught) ? subjectsTaught : [],
      isHOD: Boolean(isHOD),
      creatorId: actingUserId,
      dateOfJoining: dateOfJoining || null,
      personal: personal || (primaryDoc?.personal?.toObject?.() ?? {}),
      emergencyContact: emergencyContact || (primaryDoc?.emergencyContact?.toObject?.() ?? {}),
      employment: employment || {},
      ...(extraPlacement && primaryDoc
        ? {
            bankDetails: primaryDoc.bankDetails?.toObject?.() ?? {},
            documents: (primaryDoc.documents || []).map((d) => {
              const o = d.toObject ? d.toObject() : { ...d };
              delete o._id;
              return o;
            }),
            verification: primaryDoc.verification?.toObject?.() ?? undefined,
          }
        : {}),
    });

    branch.teacherIds.push(teacher._id);
    college.userId = actingUserId;
    await college.save();

    await TeacherAttendance.create({
      teacherId: teacher._id,
      collegeId,
      branchId,
      years: [],
    });

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} added teacher ${newTeacherUser.name} to branch "${branch.label}" in college "${college.name}".`,
    });

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone");
    return res.status(201).json(shapeTeacher(populated));
  } catch (error) {
    console.error("CREATE TEACHER ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teachers?collegeId=&branchId=
export const getTeachers = async (req, res) => {
  try {
    const filter = {};
    if (req.query.collegeId) filter.collegeId = req.query.collegeId;
    if (req.query.branchId) filter.branchId = req.query.branchId;

    const teachers = await Teacher.find(filter).sort({ createdAt: -1 }).populate("userId", "name email phone status role roles");
    return res.status(200).json(teachers.map(shapeTeacher));
  } catch (error) {
    console.error("GET TEACHERS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teachers/:teacherId
export const getTeacherById = async (req, res) => {
  try {
    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name email phone status role roles");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });
    return res.status(200).json(shapeTeacher(teacher));
  } catch (error) {
    console.error("GET TEACHER ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teachers/:teacherId/status
export const updateTeacherStatus = async (req, res) => {
  try {
    const { status } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!["Active", "Inactive"].includes(status)) {
      return res.status(400).json({ message: "Status must be 'Active' or 'Inactive'" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    teacher.status = status;
    await teacher.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${status === "Active" ? "activated" : "deactivated"} teacher ${teacher.userId?.name}.`,
    });

    return res.status(200).json(shapeTeacher(teacher));
  } catch (error) {
    console.error("UPDATE TEACHER STATUS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teachers/:teacherId/hod
export const updateTeacherHOD = async (req, res) => {
  try {
    const { isHOD } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (typeof isHOD !== "boolean") {
      return res.status(400).json({ message: "isHOD must be a boolean" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    teacher.isHOD = isHOD;
    await teacher.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${isHOD ? "set" : "removed"} ${teacher.userId?.name} as HOD.`,
    });

    return res.status(200).json(shapeTeacher(teacher));
  } catch (error) {
    console.error("UPDATE TEACHER HOD ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teachers/:teacherId
export const updateTeacherDetails = async (req, res) => {
  try {
    const { name, designation, qualification, email, phone, dateOfJoining } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    if (name !== undefined && !name.trim()) {
      return res.status(400).json({ message: "Name cannot be empty" });
    }

    let normalizedEmail, normalizedPhone;
    if (email !== undefined) {
      normalizedEmail = email.trim().toLowerCase();
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(normalizedEmail)) {
        return res.status(400).json({ message: "Enter a valid email address" });
      }
    }
    if (phone !== undefined) {
      normalizedPhone = phone.trim();
      if (!/^[6-9]\d{9}$/.test(normalizedPhone)) {
        return res.status(400).json({ message: "Enter a valid 10-digit Indian mobile number" });
      }
    }
    if (dateOfJoining !== undefined && !dateOfJoining) {
      return res.status(400).json({ message: "Joining date is required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name email phone");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const oldName = teacher.userId?.name;

    if (normalizedEmail !== undefined || normalizedPhone !== undefined) {
      const orClauses = [];
      if (normalizedEmail !== undefined && normalizedEmail !== teacher.userId?.email) {
        orClauses.push({ email: normalizedEmail });
      }
      if (normalizedPhone !== undefined && normalizedPhone !== teacher.userId?.phone) {
        orClauses.push({ phone: normalizedPhone });
      }
      if (orClauses.length > 0) {
        const dup = await User.findOne({
          _id: { $ne: teacher.userId?._id || teacher.userId },
          $or: orClauses,
        });
        if (dup) {
          return res.status(409).json({ message: "A user with that email or phone number already exists" });
        }
      }
    }

    const userUpdates = {};
    if (name !== undefined) userUpdates.name = name.trim();
    if (normalizedEmail !== undefined) userUpdates.email = normalizedEmail;
    if (normalizedPhone !== undefined) userUpdates.phone = normalizedPhone;
    if (Object.keys(userUpdates).length > 0 && teacher.userId) {
      await User.findByIdAndUpdate(teacher.userId._id || teacher.userId, userUpdates);
    }

    if (designation !== undefined) teacher.designation = designation;
    if (qualification !== undefined) teacher.qualification = qualification;
    if (dateOfJoining !== undefined) teacher.dateOfJoining = dateOfJoining;

    await teacher.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated teacher ${name?.trim() || oldName}'s details.`,
    });

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone status");
    return res.status(200).json(shapeTeacher(populated));
  } catch (error) {
    console.error("UPDATE TEACHER DETAILS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teachers/:teacherId/subjects
// Body: { subject, classId, className, room, userId }
export const addTeacherSubject = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const { subject, classId, className, room } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    if (!subject) return res.status(400).json({ message: "Subject name is required" });

    const teacher = await Teacher.findById(teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    // 1. Add to subjectsTaught array if not already present
    if (!teacher.subjectsTaught.includes(subject)) {
      teacher.subjectsTaught.push(subject);
    }

    // 2. Add to active timetable if provided (so it shows up in "My Subjects" derived from timetable)
    if (classId) {
      const activeEntry = teacher.timetableHistory?.find(e => e.isActive);
      if (activeEntry) {
        const exists = activeEntry.slots.some(s => s.subject === subject && String(s.classId) === String(classId));
        if (!exists) {
          activeEntry.slots.push({
            day: "Monday",
            shiftId: null,
            periodId: null,
            periodLabel: "New Period",
            startTime: "12:00 PM",
            endTime: "01:00 PM",
            subject,
            room: room || "—",
            classId,
            departmentId: null,
            batchId: null,
            sectionId: null,
          });
        }
      }
    }

    await teacher.save();

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone status");
    return res.status(200).json(shapeTeacher(populated));
  } catch (error) {
    console.error("ADD TEACHER SUBJECT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

function findOrCreateSemesterEntry(teacher, semesterId) {
  if (!teacher.timetableHistory) teacher.timetableHistory = [];
  let entry = teacher.timetableHistory.find((e) => String(e.semesterId) === String(semesterId));
  if (!entry) {
    teacher.timetableHistory.forEach((e) => { e.isActive = false; });
    teacher.timetableHistory.push({ semesterId, slots: [], isActive: true });
    entry = teacher.timetableHistory[teacher.timetableHistory.length - 1];
  }
  return entry;
}

// PATCH /api/teachers/:teacherId/timetable/:semesterId/slot
export const upsertTimetableSlot = async (req, res) => {
  try {
    const {
      day, shiftId, periodId, subject, room,
      departmentId, batchId, sectionId, classId, slotId,
      workingHoursStart, workingHoursEnd,
    } = req.body;
    const { semesterId } = req.params;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!day || !shiftId || !periodId) {
      return res.status(400).json({ message: "Day, shift and period are required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const college = await College.findById(teacher.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });
    const branch = college.branches.id(teacher.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });
    const shift = branch.shifts.id(shiftId);
    if (!shift) return res.status(404).json({ message: "Shift not found" });
    const period = shift.periods.id(periodId);
    if (!period) return res.status(404).json({ message: "Period not found" });

    if (classId || sectionId) {
      const conflictQuery = {
        branchId: teacher.branchId,
        _id: { $ne: teacher._id },
        timetableHistory: {
          $elemMatch: {
            semesterId,
            slots: {
              $elemMatch: {
                day,
                shiftId,
                periodId,
                ...(classId ? { classId } : {}),
                ...(!classId && sectionId ? { sectionId } : {}),
              },
            },
          },
        },
      };
      const conflictingTeacher = await Teacher.findOne(conflictQuery).populate("userId", "name");
      if (conflictingTeacher) {
        return res.status(409).json({
          message: `${conflictingTeacher.userId?.name || "Another teacher"} is already assigned to this class at ${day} ${period.label}.`,
        });
      }
    }

    const clash = await crossCollegeClash(teacher, { day, startTime: period.startTime, endTime: period.endTime });
    if (clash) return res.status(409).json({ message: `${teacher.userId?.name || "This teacher"}: ${clash}` });

    const entry = findOrCreateSemesterEntry(teacher, semesterId);
    if (workingHoursStart !== undefined) entry.workingHoursStart = workingHoursStart;
    if (workingHoursEnd !== undefined) entry.workingHoursEnd = workingHoursEnd;

    let previousSlotSnapshot = null;

    if (slotId) {
      const slot = entry.slots.id(slotId);
      if (!slot) return res.status(404).json({ message: "Slot not found" });
      previousSlotSnapshot = { ...slot.toObject() };
      slot.day = day;
      slot.shiftId = shiftId;
      slot.periodId = periodId;
      slot.periodLabel = period.label;
      slot.startTime = period.startTime;
      slot.endTime = period.endTime;
      slot.subject = subject ?? slot.subject;
      slot.room = room ?? slot.room;
      slot.departmentId = departmentId ?? slot.departmentId;
      slot.batchId = batchId ?? slot.batchId;
      slot.sectionId = sectionId ?? slot.sectionId;
      slot.classId = classId ?? slot.classId;
    } else {
      const existing = entry.slots.find((s) => s.day === day && s.shiftId?.toString() === shiftId && s.periodId?.toString() === periodId);
      if (existing) {
        return res.status(409).json({ message: `${teacher.userId?.name || "This teacher"} already has a class at ${day} ${period.label}.` });
      }
      entry.slots.push({
        day, shiftId, periodId,
        periodLabel: period.label,
        startTime: period.startTime,
        endTime: period.endTime,
        subject, room, departmentId, batchId, sectionId, classId,
      });
    }

    await teacher.save();

    async function clearTeacherFromClassSlot({ oldClassId, oldDeptId, oldBatchId, oldSectionId, oldDay, oldShiftId, oldPeriodId }) {
      if (!oldClassId) return;
      const oldTimetable = await ClassTimetable.findOne({
        branchId: teacher.branchId,
        departmentId: oldDeptId,
        batchId: oldBatchId,
        sectionId: oldSectionId,
        classId: oldClassId,
      });
      if (!oldTimetable) return;
      const oldEntry = oldTimetable.timetableHistory.find(
        (h) => String(h.semesterId) === String(semesterId) && h.isActive
      );
      if (!oldEntry) return;
      const oldSlot = oldEntry.slots.find(
        (s) => s.day === oldDay && String(s.shiftId) === String(oldShiftId) && String(s.periodId) === String(oldPeriodId)
      );
      if (oldSlot && String(oldSlot.teacherId) === String(teacher._id)) {
        oldSlot.teacherId = null;
        await oldTimetable.save();
      }
    }

    if (previousSlotSnapshot && String(previousSlotSnapshot.classId || "") !== String(classId || "")) {
      await clearTeacherFromClassSlot({
        oldClassId: previousSlotSnapshot.classId,
        oldDeptId: previousSlotSnapshot.departmentId,
        oldBatchId: previousSlotSnapshot.batchId,
        oldSectionId: previousSlotSnapshot.sectionId,
        oldDay: previousSlotSnapshot.day,
        oldShiftId: previousSlotSnapshot.shiftId,
        oldPeriodId: previousSlotSnapshot.periodId,
      });
    }

    if (classId && sectionId && batchId && departmentId) {
      const department = branch.departments.id(departmentId);
      const resolvedCourseId = department?.courseId?._id || department?.courseId || null;
      let resolvedSubjectId = null;
      let resolvedSubjectCode = null;

      const batchDoc = department?.batches.id(batchId);
      const sectionDoc = batchDoc?.sections.id(sectionId);
      const classDoc = sectionDoc?.classes.id(classId);
      const resolvedYearNumber = classDoc?.yearNumber || 1;

      let classTimetable = await ClassTimetable.findOne({
        branchId: teacher.branchId, departmentId, batchId, sectionId, classId,
      });

      if (subject && resolvedCourseId) {
        const courseDoc = await Course.findById(resolvedCourseId).lean();
        const found = resolveSubject(courseDoc, subject, resolvedYearNumber);
        resolvedSubjectId = found.id;
        resolvedSubjectCode = found.code;
      }
      if (!classTimetable) {
        if (!resolvedCourseId) {
          console.warn(`Skipping class-side timetable sync: no courseId found for department ${departmentId}`);
        } else {
          classTimetable = new ClassTimetable({
            collegeId: teacher.collegeId,
            branchId: teacher.branchId,
            departmentId, batchId, sectionId, classId,
            courseId: resolvedCourseId,
            yearNumber: resolvedYearNumber,
            timetableHistory: [],
            creatorId: userId,
          });
        }
      }

      if (classTimetable) {
        let classEntry = classTimetable.timetableHistory.find(
          (h) => String(h.semesterId) === String(semesterId)
        );
        if (!classEntry) {
          classTimetable.timetableHistory.push({ semesterId, slots: [], isActive: true });
          classEntry = classTimetable.timetableHistory[classTimetable.timetableHistory.length - 1];
        }
        let classSlot = classEntry.slots.find(
          (s) => s.day === day && String(s.shiftId) === String(shiftId) && String(s.periodId) === String(periodId)
        );
        if (!classSlot) {
          classEntry.slots.push({
            day, shiftId, periodId,
            periodLabel: period.label,
            startTime: period.startTime,
            endTime: period.endTime,
            subject: subject || null,
            subjectId: resolvedSubjectId,
            subjectCode: resolvedSubjectCode,
            teacherId: teacher._id,
            isLab: false,
            labRoom: null,
          });
        } else {
          classSlot.teacherId = teacher._id;
          if (subject) {
            classSlot.subject = subject;
            classSlot.subjectId = resolvedSubjectId;
            classSlot.subjectCode = resolvedSubjectCode;
          }
        }
        await classTimetable.save();

        const classDocForLink = branch.departments.id(departmentId)
          ?.batches.id(batchId)
          ?.sections.id(sectionId)
          ?.classes.id(classId);
        if (classDocForLink && String(classDocForLink.timetableId || "") !== String(classTimetable._id)) {
          classDocForLink.timetableId = classTimetable._id;
          college.userId = userId;
          await college.save();
        }
      }
    }

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated ${teacher.userId?.name}'s timetable for ${day} ${period.label}.`,
    });

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone status");
    return res.status(200).json(shapeTeacher(populated));
  } catch (error) {
    console.error("UPSERT TIMETABLE SLOT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/teachers/:teacherId/timetable/:semesterId/slot/:slotId
export const deleteTimetableSlot = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const entry = teacher.timetableHistory.find((e) => String(e.semesterId) === String(req.params.semesterId));
    if (!entry) return res.status(404).json({ message: "Semester timetable not found" });

    const slot = entry.slots.id(req.params.slotId);
    if (!slot) return res.status(404).json({ message: "Slot not found" });

    const { day, periodLabel, classId, departmentId, batchId, sectionId, shiftId, periodId } = slot;

    if (classId) {
      const ClassTimetable = (await import("../models/classTimetableModel.js")).default;
      const classTimetable = await ClassTimetable.findOne({
        branchId: teacher.branchId, departmentId, batchId, sectionId, classId,
      });
      if (classTimetable) {
        const classEntry = classTimetable.timetableHistory.find(
          (h) => String(h.semesterId) === String(req.params.semesterId) && h.isActive
        );
        const classSlot = classEntry?.slots.find(
          (s) => s.day === day && String(s.shiftId) === String(shiftId) && String(s.periodId) === String(periodId)
        );
        if (classSlot && String(classSlot.teacherId) === String(teacher._id)) {
          classSlot.teacherId = null;
          await classTimetable.save();
        }
      }
    }

    slot.deleteOne();
    await teacher.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} removed ${teacher.userId?.name}'s ${day} ${periodLabel} class from their timetable.`,
    });

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone status");
    return res.status(200).json(shapeTeacher(populated));
  } catch (error) {
    console.error("DELETE TIMETABLE SLOT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PUT /api/teachers/:teacherId/timetable/:semesterId/bulk
export const bulkSetTimetable = async (req, res) => {
  try {
    const { workingHoursStart, workingHoursEnd, slots } = req.body;
    const { semesterId } = req.params;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!Array.isArray(slots)) return res.status(400).json({ message: "slots must be an array" });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const college = await College.findById(teacher.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });
    const branch = college.branches.id(teacher.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    const seen = new Set();
    for (const s of slots) {
      const key = `${s.day}__${s.shiftId}__${s.periodId}`;
      if (seen.has(key)) {
        return res.status(400).json({ message: `Duplicate slot for ${s.day} in the submitted timetable.` });
      }
      seen.add(key);
    }

    const resolvedSlots = [];
    for (const s of slots) {
      const shift = branch.shifts.id(s.shiftId);
      if (!shift) return res.status(404).json({ message: `Shift not found for one of the submitted slots.` });
      const period = shift.periods.id(s.periodId);
      if (!period) return res.status(404).json({ message: `Period not found for one of the submitted slots.` });

      if (s.classId || s.sectionId) {
        const conflictQuery = {
          branchId: teacher.branchId,
          _id: { $ne: teacher._id },
          timetableHistory: {
            $elemMatch: {
              semesterId,
              slots: {
                $elemMatch: {
                  day: s.day,
                  shiftId: s.shiftId,
                  periodId: s.periodId,
                  ...(s.classId ? { classId: s.classId } : {}),
                  ...(!s.classId && s.sectionId ? { sectionId: s.sectionId } : {}),
                },
              },
            },
          },
        };
        const conflictingTeacher = await Teacher.findOne(conflictQuery).populate("userId", "name");
        if (conflictingTeacher) {
          return res.status(409).json({
            message: `${conflictingTeacher.userId?.name || "Another teacher"} is already assigned to this class at ${s.day} ${period.label}.`,
          });
        }
      }

      if (s.classId || s.subject) {
        const clash = await crossCollegeClash(teacher, { day: s.day, startTime: period.startTime, endTime: period.endTime });
        if (clash) return res.status(409).json({ message: `${teacher.userId?.name || "This teacher"}: ${clash}` });
      }

      resolvedSlots.push({
        day: s.day,
        shiftId: s.shiftId,
        periodId: s.periodId,
        periodLabel: period.label,
        startTime: period.startTime,
        endTime: period.endTime,
        subject: s.subject || null,
        room: s.room || null,
        departmentId: s.departmentId || null,
        batchId: s.batchId || null,
        sectionId: s.sectionId || null,
        classId: s.classId || null,
      });
    }

    const entryIndex = teacher.timetableHistory.findIndex((e) => String(e.semesterId) === String(semesterId));
    if (entryIndex >= 0) {
      teacher.timetableHistory[entryIndex].slots = resolvedSlots;
      if (workingHoursStart !== undefined) teacher.timetableHistory[entryIndex].workingHoursStart = workingHoursStart;
      if (workingHoursEnd !== undefined) teacher.timetableHistory[entryIndex].workingHoursEnd = workingHoursEnd;
    } else {
      teacher.timetableHistory.forEach((e) => { e.isActive = false; });
      teacher.timetableHistory.push({
        semesterId,
        workingHoursStart: workingHoursStart || null,
        workingHoursEnd: workingHoursEnd || null,
        slots: resolvedSlots,
        isActive: true,
      });
    }

    await teacher.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated ${teacher.userId?.name}'s full timetable for this semester.`,
    });

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone status");
    return res.status(200).json(shapeTeacher(populated));
  } catch (error) {
    console.error("BULK SET TIMETABLE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teachers/:teacherId/emergency-contact
export const updateEmergencyContact = async (req, res) => {
  try {
    const { name, relationship, contactNumber, address } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    if (name !== undefined && !name.trim()) {
      return res.status(400).json({ message: "Name cannot be empty" });
    }
    if (contactNumber !== undefined && contactNumber && !/^[6-9]\d{9}$/.test(contactNumber.trim())) {
      return res.status(400).json({ message: "Enter a valid 10-digit Indian mobile number" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    teacher.emergencyContact = {
      name: name?.trim() || teacher.emergencyContact?.name || "",
      relationship: relationship?.trim() ?? teacher.emergencyContact?.relationship,
      contactNumber: contactNumber?.trim() ?? teacher.emergencyContact?.contactNumber,
      address: address?.trim() ?? teacher.emergencyContact?.address,
    };

    await teacher.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated ${teacher.userId?.name}'s emergency contact.`,
    });

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone status");
    return res.status(200).json(shapeTeacher(populated));
  } catch (error) {
    console.error("UPDATE EMERGENCY CONTACT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/teachers/:teacherId
export const deleteTeacher = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const teacherName = teacher.userId?.name || "Unknown";

    const college = await College.findById(teacher.collegeId);
    if (college) {
      const branch = college.branches.id(teacher.branchId);
      if (branch) {
        branch.teacherIds = branch.teacherIds.filter((tId) => tId.toString() !== teacher._id.toString());
        college.userId = userId;
        await college.save();
      }
    }

    const accountId = teacher.userId?._id || teacher.userId;
    await Teacher.findByIdAndDelete(req.params.teacherId);
    if (accountId) {
      const stillTeaches = await Teacher.countDocuments({ userId: accountId });
      if (stillTeaches === 0) {
        const account = await User.findById(accountId);
        if (account) {
          const otherRoles = getRoles(account).filter((r) => r !== "teacher");
          if (otherRoles.length === 0) {
            await User.findByIdAndDelete(accountId);
          } else {
            if (account.role === "teacher") account.role = otherRoles[0];
            account.roles = otherRoles.filter((r) => r !== account.role);
            await account.save();
          }
        }
      }
    }

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} deleted teacher ${teacherName}.`,
    });

    return res.status(200).json({ message: "Teacher deleted" });
  } catch (error) {
    console.error("DELETE TEACHER ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teachers/:teacherId/personal
export const updateTeacherPersonal = async (req, res) => {
  try {
    const { personal } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!personal || typeof personal !== "object") {
      return res.status(400).json({ message: "personal is required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    // Update only the personal.* fields that were sent. teacher.save() re-validates the WHOLE teacher document,
    // so one bad/missing value anywhere else (e.g. older imported records) made this fail with "Something went wrong".
    const knownPersonal = new Set(Object.keys(Teacher.schema.path("personal").schema.paths));
    const $set = {};
    for (const [key, raw] of Object.entries(personal)) {
      if (!knownPersonal.has(key)) continue;
      let value = raw === "" ? null : raw;
      if (key === "dob" && value !== null) {
        const d = new Date(value);
        value = Number.isNaN(d.getTime()) ? null : d;
      }
      $set[`personal.${key}`] = value;
    }
    if (Object.keys($set).length > 0) {
      await Teacher.updateOne({ _id: teacher._id }, { $set }, { runValidators: true });
    }

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated ${teacher.userId?.name}'s personal details.`,
    });

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone status");
    return res.status(200).json(shapeTeacher(populated));
  } catch (error) {
    console.error("UPDATE TEACHER PERSONAL ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teachers/:teacherId/employment
export const updateTeacherEmployment = async (req, res) => {
  try {
    const { employment } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!employment || typeof employment !== "object") {
      return res.status(400).json({ message: "employment is required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const { pastEmployments, ...rest } = employment;
    teacher.employment = {
      ...(teacher.employment?.toObject?.() || teacher.employment || {}),
      ...rest,
      ...(pastEmployments !== undefined ? { pastEmployments } : {}),
    };
    await teacher.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated ${teacher.userId?.name}'s employment details.`,
    });

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone status");
    return res.status(200).json(shapeTeacher(populated));
  } catch (error) {
    console.error("UPDATE TEACHER EMPLOYMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teachers/:teacherId/bank-details
export const updateTeacherBankDetails = async (req, res) => {
  try {
    const { bankDetails } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!bankDetails || typeof bankDetails !== "object") {
      return res.status(400).json({ message: "bankDetails is required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    teacher.bankDetails = { ...(teacher.bankDetails?.toObject?.() || teacher.bankDetails || {}), ...bankDetails };
    await teacher.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated ${teacher.userId?.name}'s bank details.`,
    });

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone status");
    return res.status(200).json(shapeTeacher(populated));
  } catch (error) {
    console.error("UPDATE TEACHER BANK DETAILS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teachers/:teacherId/verification
export const updateTeacherVerification = async (req, res) => {
  try {
    const { verification } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!verification || typeof verification !== "object") {
      return res.status(400).json({ message: "verification is required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const allowedKeys = ["aadhar", "pan", "drivingLicense", "voterId", "uan", "address", "pastEmployment"];
    for (const key of Object.keys(verification)) {
      if (!allowedKeys.includes(key)) continue;
      const current = teacher.verification[key]?.toObject?.() || teacher.verification[key] || {};
      teacher.verification[key] = {
        ...current,
        ...verification[key],
        verifiedOn:
          verification[key].status === "verified" && current.status !== "verified"
            ? new Date()
            : verification[key].verifiedOn ?? current.verifiedOn,
      };
    }
    teacher.markModified("verification");
    await teacher.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated ${teacher.userId?.name}'s verification status.`,
    });

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone status");
    return res.status(200).json(shapeTeacher(populated));
  } catch (error) {
    console.error("UPDATE TEACHER VERIFICATION ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teachers/:teacherId/documents
export const addTeacherDocument = async (req, res) => {
  try {
    const { name, category, type, size, filePath, side } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!name || !name.trim()) return res.status(400).json({ message: "Document name is required" });
    if (!category) return res.status(400).json({ message: "Category is required" });
    if (!filePath) return res.status(400).json({ message: "filePath is required" });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const existing = teacher.documents.find(
      (d) => d.category === category && d.name?.toLowerCase() === name.trim().toLowerCase() && (side ? d.side === side : true)
    );
    if (existing?.verified) {
      return res.status(403).json({ message: "This document is verified and cannot be edited." });
    }

    const isReupload = !!existing;
    if (existing) {
      existing.filePath = filePath;
      existing.type = type || "other";
      existing.size = size || "—";
      existing.uploadedOn = new Date();
      existing.verified = false;
    } else {
      teacher.documents.push({
        name: name.trim(), category, type: type || "other", size: size || "—",
        filePath, side: side || undefined, uploadedOn: new Date(), verified: false,
      });
    }
    await teacher.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${isReupload ? "re-uploaded" : "added"} a document ("${name.trim()}"${side ? ` — ${side}` : ""}) for ${teacher.userId?.name}.`,
    });

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone status");
    return res.status(isReupload ? 200 : 201).json(shapeTeacher(populated));
  } catch (error) {
    console.error("ADD TEACHER DOCUMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teachers/:teacherId/documents/:docId
export const updateTeacherDocument = async (req, res) => {
  try {
    const { name, category, verified } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = teacher.documents.id(req.params.docId);
    if (!doc) return res.status(404).json({ message: "Document not found" });

    if (name !== undefined) doc.name = name.trim();
    if (category !== undefined) doc.category = category;
    if (verified !== undefined) doc.verified = Boolean(verified);

    await teacher.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated a document for ${teacher.userId?.name}.`,
    });

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone status");
    return res.status(200).json(shapeTeacher(populated));
  } catch (error) {
    console.error("UPDATE TEACHER DOCUMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/teachers/:teacherId/documents/:docId
export const deleteTeacherDocument = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = teacher.documents.id(req.params.docId);
    if (!doc) return res.status(404).json({ message: "Document not found" });

    if (doc.verified) {
      return res.status(403).json({ message: "This document is verified and cannot be deleted." });
    }

    const docName = doc.name;
    doc.deleteOne();
    await teacher.save();

    await notifyMasters({ actingUser, message: `${actingUser.name} deleted a document ("${docName}") for ${teacher.userId?.name}.` });

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone status");
    return res.status(200).json(shapeTeacher(populated));
  } catch (error) {
    console.error("DELETE TEACHER DOCUMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teachers/subjects?collegeId=xxx
export const getCollegeSubjects = async (req, res) => {
  try {
    const { collegeId } = req.query;
    if (!collegeId) return res.status(400).json({ message: "collegeId is required" });

    const subjects = await Teacher.distinct("subjectsTaught", { collegeId });
    return res.status(200).json(subjects.filter(Boolean).sort());
  } catch (error) {
    console.error("GET COLLEGE SUBJECTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teachers/by-user/:userId
export const getTeacherByUserId = async (req, res) => {
  try {
    const teacher = await resolveTeacher(req.params.userId, req, ["userId", "name email phone status"]);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });
    return res.status(200).json(shapeTeacher(teacher));
  } catch (error) {
    console.error("GET TEACHER BY USER ID ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teachers/my-placements
export const getMyPlacements = async (req, res) => {
  try {
    const userId = req.authUser?.userId;
    if (!userId) return res.status(401).json({ message: "Not authenticated" });
    return res.status(200).json(await describePlacements(userId));
  } catch (error) {
    console.error("GET MY PLACEMENTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teachers/:teacherId/self
export const updateTeacherSelf = async (req, res) => {
  try {
    const { name, email, phone } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    if (name !== undefined && !name.trim()) {
      return res.status(400).json({ message: "Name cannot be empty" });
    }

    let normalizedEmail, normalizedPhone;
    if (email !== undefined) {
      normalizedEmail = email.trim().toLowerCase();
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(normalizedEmail)) {
        return res.status(400).json({ message: "Enter a valid email address" });
      }
    }
    if (phone !== undefined) {
      normalizedPhone = phone.trim();
      if (!/^[6-9]\d{9}$/.test(normalizedPhone)) {
        return res.status(400).json({ message: "Enter a valid 10-digit Indian mobile number" });
      }
    }

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name email phone");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    if (normalizedEmail !== undefined || normalizedPhone !== undefined) {
      const orClauses = [];
      if (normalizedEmail !== undefined && normalizedEmail !== teacher.userId?.email) {
        orClauses.push({ email: normalizedEmail });
      }
      if (normalizedPhone !== undefined && normalizedPhone !== teacher.userId?.phone) {
        orClauses.push({ phone: normalizedPhone });
      }
      if (orClauses.length > 0) {
        const dup = await User.findOne({
          _id: { $ne: teacher.userId?._id || teacher.userId },
          $or: orClauses,
        });
        if (dup) {
          return res.status(409).json({ message: "A user with that email or phone number already exists" });
        }
      }
    }

    const userUpdates = {};
    if (name !== undefined) userUpdates.name = name.trim();
    if (normalizedEmail !== undefined) userUpdates.email = normalizedEmail;
    if (normalizedPhone !== undefined) userUpdates.phone = normalizedPhone;
    if (Object.keys(userUpdates).length > 0 && teacher.userId) {
      await User.findByIdAndUpdate(teacher.userId._id || teacher.userId, userUpdates);
    }

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone status");
    return res.status(200).json(shapeTeacher(populated));
  } catch (error) {
    console.error("UPDATE TEACHER SELF ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teachers/:teacherId/profile-photo
export const uploadTeacherProfilePhoto = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!req.file) return res.status(400).json({ message: "No photo uploaded" });

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const relativePath = `/uploads/teachers/${teacher._id}/${req.file.filename}`;
    teacher.personal = {
      ...(teacher.personal?.toObject?.() || teacher.personal || {}),
      staffProfile: relativePath,
    };
    await teacher.save();

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone status");
    return res.status(200).json(shapeTeacher(populated));
  } catch (error) {
    console.error("UPLOAD TEACHER PROFILE PHOTO ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teachers/:teacherId/documents/upload
export const uploadTeacherDocumentFile = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!req.file) return res.status(400).json({ message: "No file uploaded" });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const relativePath = `/uploads/teachers/${req.params.teacherId}/documents/${req.file.filename}`;

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} uploaded a KYC document for ${teacher.userId?.name || "a teacher"}.`,
    });

    return res.status(200).json({ filePath: relativePath });
  } catch (error) {
    console.error("UPLOAD TEACHER DOCUMENT FILE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teachers/:teacherId/documents/:docId/request-reupload
export const requestTeacherDocumentReupload = async (req, res) => {
  try {
    const { remarks } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = teacher.documents.id(req.params.docId);
    if (!doc) return res.status(404).json({ message: "Document not found" });

    doc.verified = false;
    doc.reuploadRequested = true;
    doc.reuploadReason = remarks?.trim() || null;
    doc.reuploadRequestedAt = new Date();
    await teacher.save();

    const remarkSuffix = remarks?.trim() ? ` Reason: ${remarks.trim()}` : "";

    await notifyUser({
      userId: teacher.userId?._id || teacher.userId,
      message: `${actingUser.name} requested you re-upload "${doc.name}" (${doc.category}).${remarkSuffix}`,
    });

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} requested re-upload of "${doc.name}" (${doc.category}) from ${teacher.userId?.name}.${remarkSuffix}`,
    });

    const populated = await Teacher.findById(teacher._id).populate("userId", "name email phone status");
    return res.status(200).json(shapeTeacher(populated));
  } catch (error) {
    console.error("REQUEST TEACHER DOCUMENT REUPLOAD ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teachers/compliance-summary?collegeId=&branchId=
export const getTeacherComplianceSummary = async (req, res) => {
  try {
    const { collegeId, branchId } = req.query;

    const filter = {};
    if (collegeId) filter.collegeId = collegeId;
    if (branchId) filter.branchId = branchId;

    const teachers = await Teacher.find(filter).populate("userId", "name email phone password");

    const notRegistered = [];
    const kycIncomplete = [];

    for (const t of teachers) {
      if (!t.userId?.password) {
        notRegistered.push({
          _id: t._id,
          name: t.userId?.name || "—",
          roll: t.employeeId,
          phone: t.userId?.phone || "—",
        });
      }
      const missing = getMissingTeacherKyc(t);
      if (missing.length > 0) {
        kycIncomplete.push({
          _id: t._id,
          name: t.userId?.name || "—",
          roll: t.employeeId,
          phone: t.userId?.phone || "—",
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
    console.error("GET TEACHER COMPLIANCE SUMMARY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teachers/my-assessments
export const getMyAssessments = async (req, res) => {
  try {
    const teacher = await resolveTeacher(req.authUser?.userId, req);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const activeEntry = (teacher.timetableHistory || []).find((e) => e.isActive);
    const college = await College.findById(teacher.collegeId);
    const branch = college?.branches?.id(teacher.branchId);
    if (!activeEntry || !branch) return res.status(200).json({ rows: [] });

    const combos = new Map();
    for (const s of activeEntry.slots || []) {
      if (!s.subject || !s.classId) continue;
      const key = `${norm(s.subject)}__${s.classId}`;
      if (!combos.has(key)) combos.set(key, s);
    }

    const rows = [];
    for (const slot of combos.values()) {
      const dept = branch.departments.id(slot.departmentId);
      const batch = dept?.batches?.id(slot.batchId);
      const section = batch?.sections?.id(slot.sectionId);
      const cls = section?.classes?.id(slot.classId);
      if (!dept || !cls) continue;

      const course = await Course.findById(dept.courseId);
      const semDoc = course?.years?.[cls.yearNumber - 1]?.semesters?.[cls.semesterNumber - 1];
      const subject = (semDoc?.subjects || []).find((sub) => norm(sub.name) === norm(slot.subject));
      if (!subject) continue;

      const students = await Student.find({
        batchId: slot.batchId,
        sectionId: slot.sectionId,
        departmentId: slot.departmentId,
        currentYearNumber: cls.yearNumber,
        currentSemesterNumber: cls.semesterNumber,
      }).select("_id");

      const progresses = await StudentSubjectProgress.find({
        studentId: { $in: students.map((s) => s._id) },
        subjectId: subject._id,
      });

      const assessments = await Assessment.find({ subjectId: subject._id, status: "Published" });

      for (const a of assessments) {
        const courseIdForDept = dept.courseId?._id ?? dept.courseId;
        const overrides = await AssessmentOverride.find({ assessmentId: a._id });
        const ov = pickOverride(overrides, {
          collegeId: teacher.collegeId,
          departmentId: slot.departmentId,
          batchId: slot.batchId,
          courseId: courseIdForDept,
          batchLabel: batch?.label,
        });

        const totalMarks = ov?.getTotalMarks?.() ?? a.getTotalMarks?.() ?? null;
        let passPct = ov?.passPercentage ?? a.passPercentage ?? 80;
        if (ov?.passMarks != null && totalMarks) passPct = Math.round((ov.passMarks / totalMarks) * 100);
        else if (ov == null && a.passMarks != null && totalMarks) passPct = Math.round((a.passMarks / totalMarks) * 100);

        let attemptCount = 0, pendingReview = 0;
        const scores = [];
        const studentBest = new Map();
        const attempted = new Set();

        for (const p of progresses) {
          const list = a.type === "Final"
            ? p.finalAssessment?.attempts || []
            : (p.units.find((u) => String(u.unitId) === String(a.unitId))?.attempts || []);

          for (const at of list) {
            if (String(at.assessmentId) !== String(a._id)) continue;
            if (at.status === "InProgress") continue;
            attemptCount++;
            attempted.add(String(p.studentId));
            if (at.status === "PendingApproval") { pendingReview++; continue; }
            if (at.scorePercentage != null) {
              scores.push(at.scorePercentage);
              const prev = studentBest.get(String(p.studentId)) ?? -1;
              studentBest.set(String(p.studentId), Math.max(prev, at.scorePercentage));
            }
          }
        }

        const belowThreshold = [...attempted].filter((sid) => (studentBest.get(sid) ?? -1) < passPct).length;

        const questionCount = ov?.marksBreakdown?.length
        ? ov.marksBreakdown.reduce((sum, t) => sum + (t.count || 0), 0)
        : ov?.questionCount != null
        ? ov.questionCount
        : a.marksBreakdown?.length
        ? a.marksBreakdown.reduce((sum, t) => sum + (t.count || 0), 0)
        : a.questions.length;

        rows.push({
          id: `${a._id}-${slot.classId}`,
          unitName: a.type === "Final" ? "Final Assessment" : subject.units.id(a.unitId)?.name || "Unit",
          subjectName: subject.name,
          subjectCode: subject.code || "",
          classLabel: [dept.name, batch?.label, cls.label].filter(Boolean).join(" · "),
          assessmentId: a._id,
          classId: slot.classId,
          type: a.type,
          questionCount,
          durationMinutes: ov?.timeLimitMinutes ?? a.timeLimitMinutes ?? null,
          maxAttempts: ov?.maxAttempts ?? a.maxAttempts ?? null,
          questionType: ov?.questionType || null,
          attempts: attemptCount,
          pendingReview,
          avgScore: scores.length ? Math.round(scores.reduce((x, y) => x + y, 0) / scores.length) : null,
          belowThreshold,
          passPercentage: passPct,
        });
      }
    }

    return res.status(200).json({ rows });
  } catch (error) {
    console.error("GET MY ASSESSMENTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

async function resolveTeacherAssessmentScope(userId, assessmentId, classId, req) {
  const teacher = await resolveTeacher(userId, req);
  if (!teacher) return { status: 404, message: "Teacher not found" };
  const assessment = await Assessment.findById(assessmentId);
  if (!assessment) return { status: 404, message: "Assessment not found" };

  const course = await Course.findById(assessment.courseId);
  const subject = course?.years.flatMap((y) => y.semesters).flatMap((s) => s.subjects)
    .find((s) => String(s._id) === String(assessment.subjectId));
  if (!subject) return { status: 404, message: "Subject not found" };

  const activeEntry = (teacher.timetableHistory || []).find((e) => e.isActive);
  const slot = (activeEntry?.slots || []).find(
    (s) => String(s.classId) === String(classId) && norm(s.subject) === norm(subject.name)
  );
  if (!slot) return { status: 403, message: "You don't teach this subject for this class." };

  const college = await College.findById(teacher.collegeId);
  const dept = college?.branches?.id(teacher.branchId)?.departments?.id(slot.departmentId);
  const cls = dept?.batches?.id(slot.batchId)?.sections?.id(slot.sectionId)?.classes?.id(classId);
  if (!cls) return { status: 404, message: "Class not found" };

  const studentFilter = {
    batchId: slot.batchId, sectionId: slot.sectionId, departmentId: slot.departmentId,
    currentYearNumber: cls.yearNumber, currentSemesterNumber: cls.semesterNumber,
  };
  return { assessment, subject, cls, studentFilter };
}

function attemptsFor(progress, assessment) {
  const list = assessment.type === "Final"
    ? progress?.finalAssessment?.attempts || []
    : progress?.units.find((u) => String(u.unitId) === String(assessment.unitId))?.attempts || [];
  return list.filter((a) => String(a.assessmentId) === String(assessment._id) && a.status !== "InProgress");
}

function attemptScore(a) {
  const total = a.totalMarks ?? 0;
  const earned = a.earnedMarks != null ? a.earnedMarks : (a.answers || []).reduce((s, x) => s + (x.marksAwarded || 0), 0);
  const pct = a.scorePercentage != null ? a.scorePercentage : total > 0 ? Math.round((earned / total) * 100) : 0;
  return { earned, total, pct };
}

function attemptOutcome(a) {
  if (a.exitReason === "integrity") return "malpractice";
  if (a.exitReason === "idle") return "idle";
  if (a.autoSubmitted) return "auto_submitted";
  return "completed";
}

// GET /api/teachers/my-assessments/:assessmentId/classes/:classId/attempts
export const getAssessmentClassAttempts = async (req, res) => {
  try {
    const scope = await resolveTeacherAssessmentScope(req.authUser?.userId, req.params.assessmentId, req.params.classId, req);
    if (scope.status) return res.status(scope.status).json({ message: scope.message });
    const { assessment, subject, cls, studentFilter } = scope;

    const students = await Student.find(studentFilter).populate("userId", "name");
    const progresses = await StudentSubjectProgress.find({
      studentId: { $in: students.map((s) => s._id) },
      subjectId: assessment.subjectId,
    });
    const byStudent = new Map(progresses.map((p) => [String(p.studentId), p]));

    const rows = students.map((s) => {
      const attempts = attemptsFor(byStudent.get(String(s._id)), assessment)
        .sort((a, b) => new Date(b.submittedAt || 0) - new Date(a.submittedAt || 0));
      const latest = attempts[0];
      const scores = attempts.map((a) => attemptScore(a).pct);
      return {
        studentId: s._id,
        name: s.userId?.name || "—",
        roll: s.roll,
        attemptCount: attempts.length,
        pendingReview: attempts.filter((a) => a.status === "PendingApproval").length,
        malpracticeCount: attempts.filter((a) => a.exitReason === "integrity").length,
        bestScore: scores.length ? Math.max(...scores) : null,
        latest: latest ? {
          attemptNumber: latest.attemptNumber,
          status: latest.status,
          outcome: attemptOutcome(latest),
          passed: latest.passed,
          submittedAt: latest.submittedAt,
          ...(() => { const sc = attemptScore(latest); return { earned: sc.earned, total: sc.total, pct: sc.pct }; })(),
        } : null,
      };
    }).sort((a, b) => new Date(b.latest?.submittedAt || 0) - new Date(a.latest?.submittedAt || 0));

    return res.status(200).json({
      assessment: {
        title: assessment.title, type: assessment.type,
        subjectName: subject.name, subjectCode: subject.code || "",
        unitName: assessment.type === "Final" ? "Final Assessment" : subject.units.id(assessment.unitId)?.name || "Unit",
        classLabel: cls.label,
      },
      summary: {
        totalStudents: rows.length,
        attempted: rows.filter((r) => r.attemptCount > 0).length,
        pendingReview: rows.reduce((s, r) => s + r.pendingReview, 0),
        malpractice: rows.reduce((s, r) => s + r.malpracticeCount, 0),
      },
      rows,
    });
  } catch (error) {
    console.error("GET ASSESSMENT CLASS ATTEMPTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teachers/my-assessments/:assessmentId/classes/:classId/students/:studentId
export const getAssessmentStudentHistory = async (req, res) => {
  try {
    const scope = await resolveTeacherAssessmentScope(req.authUser?.userId, req.params.assessmentId, req.params.classId, req);
    if (scope.status) return res.status(scope.status).json({ message: scope.message });
    const { assessment, studentFilter } = scope;

    const student = await Student.findOne({ _id: req.params.studentId, ...studentFilter }).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found in this class" });

    const progress = await StudentSubjectProgress.findOne({ studentId: student._id, subjectId: assessment.subjectId });
    const attempts = attemptsFor(progress, assessment)
      .sort((a, b) => new Date(b.submittedAt || 0) - new Date(a.submittedAt || 0))
      .map((a) => {
        const sc = attemptScore(a);
        return {
          attemptId: a._id,
          attemptNumber: a.attemptNumber,
          status: a.status,
          outcome: attemptOutcome(a),
          submittedAt: a.submittedAt,
          startedAt: a.startedAt,
          earned: sc.earned, total: sc.total, pct: sc.pct,
          passed: a.passed,
          passOverride: a.passOverride ?? null,
          reviewComment: a.reviewComment || null,
          reviewedAt: a.reviewedAt || null,
          passPercentage: a.resolvedConfig?.passPercentage ?? assessment.passPercentage,
          questions: (a.answers || []).map((ans) => {
            const q = assessment.questions.id(ans.questionId);
            const selected = new Set((ans.selectedOptionIds || []).map(String));
            return {
              questionId: ans.questionId,
              prompt: q?.prompt || "(question no longer exists)",
              type: q?.type || null,
              maxMarks: q?.marks ?? null,
              marksAwarded: ans.marksAwarded ?? 0,
              isApproved: ans.isApproved,
              options: (q?.options || []).map((o) => ({
                text: o.text, isCorrect: o.isCorrect, selected: selected.has(String(o._id)),
              })),
              studentAnswer: ans.writtenAnswer,
              modelAnswer: q?.generatedAnswer || null,
              aiNote: ans.reviewNote || null,
              confidence: ans.autoScoreConfidence ?? null,
              aiMarksAwarded: ans.aiMarksAwarded ?? null,
              teacherOverridden: ans.teacherOverridden || false,
            };
          }),
        };
      });

    return res.status(200).json({
      subjectId: assessment.subjectId,
      student: { _id: student._id, name: student.userId?.name || "—", roll: student.roll },
      attempts,
    });
  } catch (error) {
    console.error("GET ASSESSMENT STUDENT HISTORY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teachers/my-subjects
// The logged-in teacher's subjects from the active timetable, each matched to its
// curriculum subject (courseId / subjectId / units). Same matching the web "My Subjects"
// page does client-side, done here so the mobile app doesn't need the whole course tree.
export const getMySubjects = async (req, res) => {
  try {
    const teacher = await resolveTeacher(req.authUser?.userId, req);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const college = await College.findById(teacher.collegeId);
    const branch = college?.branches?.id(teacher.branchId);
    const activeSem = await Semester.findOne({ branchId: teacher.branchId, status: "Active" }).select("_id");
    const history = teacher.timetableHistory || [];
    const activeEntry =
      (activeSem && history.find((e) => String(e.semesterId) === String(activeSem._id))) ||
      history.find((e) => e.isActive);
    if (!activeEntry || !branch) return res.status(200).json({ subjects: [] });

    const courseCache = new Map();
    const loadCourse = async (id) => {
      const key = String(id);
      if (!courseCache.has(key)) courseCache.set(key, await Course.findById(id));
      return courseCache.get(key);
    };

    const seen = new Map();
    for (const slot of activeEntry.slots || []) {
      if (!slot.subject || !slot.classId) continue;
      const key = `${norm(slot.subject)}__${slot.classId}`;
      if (seen.has(key)) continue;

      const dept = branch.departments?.id(slot.departmentId);
      const batch = dept?.batches?.id(slot.batchId);
      const section = batch?.sections?.id(slot.sectionId);
      const cls = section?.classes?.id(slot.classId);

      const course = dept?.courseId ? await loadCourse(dept.courseId?._id ?? dept.courseId) : null;
      const yearDoc = course?.years?.[(cls?.yearNumber || 1) - 1];
      const semDoc = yearDoc?.semesters?.[(cls?.semesterNumber || 1) - 1];
      let subjectDoc = (semDoc?.subjects || []).find((sub) => norm(sub.name) === norm(slot.subject));
      if (!subjectDoc && course) {
        subjectDoc = course.years
          .flatMap((y) => y.semesters)
          .flatMap((sm) => sm.subjects)
          .find((sub) => norm(sub.name) === norm(slot.subject));
      }

      seen.set(key, {
        key,
        code: subjectDoc?.code || "",
        name: slot.subject,
        courseId: course?._id || null,
        courseName: course ? `${course.degreeType} - ${course.name}` : "",
        subjectId: subjectDoc?._id || null,
        classId: slot.classId,
        semesterLabel: `Semester ${((cls?.yearNumber || 1) - 1) * 2 + (cls?.semesterNumber || 1)}`,
        students: cls?.students || 0,
        classLabel: [dept?.name, batch?.label].filter(Boolean).join(", "),
        units: (subjectDoc?.units || []).map((u) => ({ _id: u._id, name: u.name })),
      });
    }

    return res.status(200).json({ subjects: Array.from(seen.values()) });
  } catch (error) {
    console.error("GET MY SUBJECTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};