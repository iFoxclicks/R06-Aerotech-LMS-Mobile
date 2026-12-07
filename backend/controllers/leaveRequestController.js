// Unified leave API used by the mobile app (/api/leave-requests).
//
// Currently implements the STUDENT -> TEACHER chain on top of the existing
// StudentLeave model, so requests made on mobile and web land in the same
// collection, show up in the same inboxes and, on approval, write the same
// StudentAttendance days. Teacher -> director and director -> master leave
// still live in /api/teacher-leave and are not served here yet.
import StudentLeave from "../models/studentLeaveModel.js";
import Student from "../models/studentModel.js";
import Teacher from "../models/teacherModel.js";
import User from "../models/userModel.js";
import ClassTimetable from "../models/classTimetableModel.js";
import Semester from "../models/semesterModel.js";
import {
  toUtcDay,
  daysBetweenInclusive,
  decideStudentLeave,
} from "./studentLeaveController.js";
import SecurityAlert from "../models/securityAlertModel.js";
import { notifyUser } from "../utils/notify.js";

const MOBILE_TYPES = {
  "Casual Leave": "Casual",
  "Sick Leave": "Sick",
  "On Duty": "On Duty",
  "Compensatory Off": "Compensatory Off",
  Other: "Other",
  Casual: "Casual",
  Sick: "Sick",
};

const cap = (s) => (s ? s.charAt(0).toUpperCase() + s.slice(1).toLowerCase() : s);

async function loadUser(req, res) {
  const userId = req.authUser?.userId;
  const user = userId ? await User.findById(userId) : null;
  if (!user) {
    res.status(401).json({ message: "Not authenticated" });
    return null;
  }
  return user;
}

// The class's current timetable entry (active semester, else the flagged-active one).
async function currentTimetableEntry(student) {
  const timetable = await ClassTimetable.findOne({
    branchId: student.branchId,
    departmentId: student.departmentId,
    batchId: student.batchId,
    sectionId: student.sectionId,
    classId: student.currentClassId,
  });
  if (!timetable) return null;
  const activeSem = await Semester.findOne({ branchId: student.branchId, status: "Active" }).select("_id");
  return (
    (activeSem && timetable.timetableHistory.find((h) => String(h.semesterId) === String(activeSem._id))) ||
    timetable.timetableHistory.find((h) => h.isActive) ||
    null
  );
}

// Teachers who actually teach this student: the class teacher + everyone on
// the class timetable. Returns [{ teacherDocId, userId, name, employeeId, subjects }]
async function teachersForStudent(student) {
  const entry = await currentTimetableEntry(student);
  if (!entry) return [];

  const subjectsByTeacher = new Map();
  for (const slot of entry.slots || []) {
    if (!slot.teacherId) continue;
    const key = String(slot.teacherId);
    if (!subjectsByTeacher.has(key)) subjectsByTeacher.set(key, new Set());
    if (slot.subject) subjectsByTeacher.get(key).add(slot.subject);
  }
  if (entry.classTeacherId && !subjectsByTeacher.has(String(entry.classTeacherId))) {
    subjectsByTeacher.set(String(entry.classTeacherId), new Set());
  }
  if (!subjectsByTeacher.size) return [];

  const docs = await Teacher.find({ _id: { $in: [...subjectsByTeacher.keys()] } }).populate("userId", "name email");
  const classTeacherKey = entry.classTeacherId ? String(entry.classTeacherId) : null;
  return docs
    .filter((t) => t.userId)
    .map((t) => ({
      teacherDocId: String(t._id),
      userId: String(t.userId._id),
      name: t.userId.name,
      employeeId: t.employeeId,
      subjects: [...(subjectsByTeacher.get(String(t._id)) || [])],
      isClassTeacher: String(t._id) === classTeacherKey,
    }))
    .sort((a, b) => Number(b.isClassTeacher) - Number(a.isClassTeacher) || String(a.name).localeCompare(String(b.name)));
}

// Shape a StudentLeave the way the mobile cards read it.
async function shapeForMobile(doc) {
  const populated = await doc.populate([
    { path: "studentId", select: "roll userId", populate: { path: "userId", select: "name" } },
    { path: "classTeacherId", select: "userId", populate: { path: "userId", select: "name" } },
  ]);
  return {
    _id: populated._id,
    applicantId: {
      _id: populated.studentId?.userId?._id || null,
      name: populated.studentId?.userId?.name || "Unknown",
    },
    applicantRole: "student",
    roll: populated.studentId?.roll || null,
    approverName: populated.classTeacherId?.userId?.name || null,
    leaveType: populated.leaveType,
    fromDate: populated.fromDate,
    toDate: populated.toDate,
    isHalfDay: populated.isHalfDay,
    totalDays: populated.totalDays,
    reason: populated.reason,
    status: String(populated.status).toLowerCase(),
    decidedByName: populated.decidedByName,
    decidedAt: populated.decidedAt,
    decisionNote: populated.decisionNote,
    createdAt: populated.createdAt,
  };
}

const NOT_SUPPORTED = (role) =>
  `Leave requests for ${role}s are not available in the app yet. Please use the web portal.`;

// GET /api/leave-requests/my-teachers   (students)
export const getMyTeachers = async (req, res) => {
  try {
    const user = await loadUser(req, res);
    if (!user) return;
    if (user.role !== "student") return res.status(403).json({ message: "Only students can use this" });

    const student = await Student.findOne({ userId: user._id });
    if (!student) return res.status(404).json({ message: "Student profile not found" });

    const teachers = await teachersForStudent(student);
    return res.status(200).json({
      teachers: teachers.map(({ userId, name, employeeId, subjects, isClassTeacher }) => ({
        userId,
        name,
        employeeId,
        subjects,
        isClassTeacher,
      })),
    });
  } catch (error) {
    console.error("MY TEACHERS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/leave-requests/my-directors   (teachers) — not served here yet
export const getMyDirectors = async (req, res) => {
  return res.status(200).json({ directors: [] });
};

// POST /api/leave-requests
export const applyLeave = async (req, res) => {
  try {
    const user = await loadUser(req, res);
    if (!user) return;
    if (user.role !== "student") return res.status(422).json({ message: NOT_SUPPORTED(user.role) });

    const { leaveType, fromDate, toDate, isHalfDay, reason, teacherUserId } = req.body;

    const type = MOBILE_TYPES[leaveType];
    if (!type) return res.status(400).json({ message: "Unknown leave type" });
    if (!fromDate || !toDate) return res.status(400).json({ message: "fromDate and toDate are required" });
    if (!reason?.trim()) return res.status(400).json({ message: "reason is required" });
    if (!teacherUserId) return res.status(400).json({ message: "Please select which teacher should approve this" });

    const from = toUtcDay(fromDate);
    const to = toUtcDay(toDate);
    if (to < from) return res.status(400).json({ message: "toDate cannot be before fromDate" });
    const halfDay = Boolean(isHalfDay);
    if (halfDay && from.getTime() !== to.getTime()) {
      return res.status(400).json({ message: "Half day is only allowed for a single-day leave" });
    }

    const student = await Student.findOne({ userId: user._id });
    if (!student) return res.status(404).json({ message: "Student profile not found" });

    const teachers = await teachersForStudent(student);
    if (!teachers.length) {
      return res.status(422).json({
        message: "No teachers are linked to your class yet. Please contact your college office.",
      });
    }
    const chosen = teachers.find((t) => t.userId === String(teacherUserId));
    if (!chosen) return res.status(400).json({ message: "That teacher does not teach your class" });

    const overlap = await StudentLeave.findOne({
      studentId: student._id,
      status: { $in: ["Pending", "Approved"] },
      fromDate: { $lte: to },
      toDate: { $gte: from },
    });
    if (overlap) {
      return res.status(409).json({ message: "You already have a leave request covering some of these dates" });
    }

    const activeSem = await Semester.findOne({ branchId: student.branchId, status: "Active" }).select("_id");
    const totalDays = halfDay ? 0.5 : daysBetweenInclusive(from, to);
    const rangeLabel =
      from.getTime() === to.getTime() ? from.toDateString() : `${from.toDateString()} – ${to.toDateString()}`;
    const message = `${user.name} (Roll ${student.roll}) requested ${type} leave for ${rangeLabel}${
      halfDay ? " (half day)" : ""
    }.`;

    const leave = await StudentLeave.create({
      studentId: student._id,
      collegeId: student.collegeId,
      branchId: student.branchId,
      departmentId: student.departmentId,
      batchId: student.batchId,
      sectionId: student.sectionId,
      classId: student.currentClassId,
      yearNumber: student.currentYearNumber,
      semesterId: activeSem?._id || null,
      leaveType: type,
      fromDate: from,
      toDate: to,
      isHalfDay: halfDay,
      totalDays,
      reason: reason.trim(),
      // The student's chosen teacher is the approver; the existing decide
      // rule (classTeacherId must belong to the acting teacher) then applies.
      classTeacherId: chosen.teacherDocId,
      teacherNotification: { message, read: false, createdAt: new Date() },
    });

    try {
      const masters = await User.find({ $or: [{ role: "master" }, { roles: "master" }] }).select("_id");
      await SecurityAlert.create({
        role: user.role,
        userId: user._id,
        name: user.name,
        message,
        notifiedRoles: masters.map((m) => m._id.toString()),
      });
    } catch (e) {
      console.error("LEAVE REQUEST master notify failed:", e.message);
    }

    await notifyUser(chosen.userId, {
      type: "leave_requested",
      title: "New student leave request",
      message,
      refType: "leave",
      refId: leave._id,
    });
    await notifyUser(user._id, {
      type: "leave_submitted",
      title: "Leave request sent",
      message: `Your ${type} leave request for ${rangeLabel} was sent to ${chosen.name}.`,
      refType: "leave",
      refId: leave._id,
    });
    return res.status(201).json(await shapeForMobile(leave));
  } catch (error) {
    console.error("APPLY LEAVE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/leave-requests/mine
export const getMine = async (req, res) => {
  try {
    const user = await loadUser(req, res);
    if (!user) return;
    if (user.role !== "student") return res.status(200).json({ requests: [] });

    const student = await Student.findOne({ userId: user._id }).select("_id");
    if (!student) return res.status(200).json({ requests: [] });

    const leaves = await StudentLeave.find({ studentId: student._id }).sort({ createdAt: -1 });
    return res.status(200).json({ requests: await Promise.all(leaves.map(shapeForMobile)) });
  } catch (error) {
    console.error("MY LEAVES ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/leave-requests/for-approval?status=pending   (teachers)
export const getForApproval = async (req, res) => {
  try {
    const user = await loadUser(req, res);
    if (!user) return;
    if (user.role !== "teacher") return res.status(200).json({ requests: [] });

    const teacherDocs = await Teacher.find({ userId: user._id }).select("_id");
    if (!teacherDocs.length) return res.status(200).json({ requests: [] });

    const filter = { classTeacherId: { $in: teacherDocs.map((t) => t._id) } };
    if (req.query.status) filter.status = cap(String(req.query.status));

    const leaves = await StudentLeave.find(filter).sort({ createdAt: -1 });
    return res.status(200).json({ requests: await Promise.all(leaves.map(shapeForMobile)) });
  } catch (error) {
    console.error("FOR APPROVAL ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/leave-requests/:id/decide   body: { decision: 'approved'|'rejected', note }
// Delegates to the web controller so authorization, status checks and the
// StudentAttendance write on approval stay identical on both clients.
export const decideLeave = async (req, res) => {
  const decision = cap(String(req.body?.decision || ""));
  req.params.leaveId = req.params.id;
  req.body = { ...req.body, decision };
  return decideStudentLeave(req, res);
};
