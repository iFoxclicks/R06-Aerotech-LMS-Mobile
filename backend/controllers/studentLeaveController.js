import StudentLeave from "../models/studentLeaveModel.js";
import Student from "../models/studentModel.js";
import ClassTimetable from "../models/classTimetableModel.js";
import Semester from "../models/semesterModel.js";
import Teacher from "../models/teacherModel.js";
import User from "../models/userModel.js";
import SecurityAlert from "../models/securityAlertModel.js";
import StudentAttendance from "../models/studentAttendanceModel.js";
import { notifyUser } from "../utils/notify.js";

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
  await SecurityAlert.create({
    role: actingUser.role,
    userId: actingUser._id,
    name: actingUser.name,
    message,
    notifiedRoles,
  });
}

// "YYYY-MM-DD" -> Date at UTC midnight (matches studentAttendanceController's startOfDay)
function toUtcDay(input) {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(input));
  if (m) return new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3])));
  const d = new Date(input);
  return new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
}

function daysBetweenInclusive(from, to) {
  return Math.round((to.getTime() - from.getTime()) / 86400000) + 1;
}

async function shapeLeave(doc) {
  const populated = await doc.populate([
    { path: "studentId", select: "roll userId", populate: { path: "userId", select: "name" } },
    { path: "classTeacherId", select: "employeeId userId", populate: { path: "userId", select: "name" } },
  ]);
  return {
    _id: populated._id,
    studentId: populated.studentId?._id || populated.studentId,
    studentName: populated.studentId?.userId?.name || null,
    roll: populated.studentId?.roll || null,
    classId: populated.classId,
    yearNumber: populated.yearNumber,
    leaveType: populated.leaveType,
    fromDate: populated.fromDate,
    toDate: populated.toDate,
    isHalfDay: populated.isHalfDay,
    totalDays: populated.totalDays,
    reason: populated.reason,
    attachmentUrl: populated.attachmentUrl,
    attachmentName: populated.attachmentName,
    status: populated.status,
    classTeacherId: populated.classTeacherId?._id || null,
    classTeacherName: populated.classTeacherId?.userId?.name || null,
    decidedByName: populated.decidedByName,
    decidedAt: populated.decidedAt,
    decisionNote: populated.decisionNote,
    createdAt: populated.createdAt,
  };
}

// Resolve the class teacher for the student's current class + active semester.
async function resolveClassTeacher(student) {
  const timetable = await ClassTimetable.findOne({
    branchId: student.branchId,
    departmentId: student.departmentId,
    batchId: student.batchId,
    sectionId: student.sectionId,
    classId: student.currentClassId,
  });
  if (!timetable) return { classTeacherId: null, semesterId: null };

  const activeSem = await Semester.findOne({ branchId: student.branchId, status: "Active" }).select("_id");
  const entry =
    (activeSem && timetable.timetableHistory.find((h) => String(h.semesterId) === String(activeSem._id))) ||
    timetable.timetableHistory.find((h) => h.isActive) ||
    null;

  return {
    classTeacherId: entry?.classTeacherId || null,
    semesterId: activeSem?._id || entry?.semesterId || null,
  };
}

// -----------------------------------------------------------------------
// POST /api/student-leaves
// Body: { studentId, leaveType, fromDate, toDate, isHalfDay, reason,
//         attachmentUrl, attachmentName, userId }
// Student (or someone acting for them) applies for leave. Past, today and
// future dates are all allowed.
// -----------------------------------------------------------------------
export const requestStudentLeave = async (req, res) => {
  try {
    const actingUserId = requireUser(req, res);
    if (!actingUserId) return;

    const { studentId, leaveType, fromDate, toDate, isHalfDay, reason, attachmentUrl, attachmentName } = req.body;

    if (!studentId) return res.status(400).json({ message: "studentId is required" });
    if (!["Casual", "Sick"].includes(leaveType)) {
      return res.status(400).json({ message: "leaveType must be 'Casual' or 'Sick'" });
    }
    if (!fromDate || !toDate) return res.status(400).json({ message: "fromDate and toDate are required" });
    if (!reason?.trim()) return res.status(400).json({ message: "reason is required" });

    const from = toUtcDay(fromDate);
    const to = toUtcDay(toDate);
    if (to < from) return res.status(400).json({ message: "toDate cannot be before fromDate" });

    const halfDay = Boolean(isHalfDay);
    if (halfDay && from.getTime() !== to.getTime()) {
      return res.status(400).json({ message: "Half day is only allowed for a single-day leave" });
    }

    const actingUser = await loadActingUser(actingUserId, res);
    if (!actingUser) return;

    const student = await Student.findById(studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    // A student can only apply for themselves
    if (actingUser.role === "student" && String(student.userId?._id) !== String(actingUser._id)) {
      return res.status(403).json({ message: "You can only request leave for yourself" });
    }

    // No overlapping Pending/Approved request
    const overlap = await StudentLeave.findOne({
      studentId,
      status: { $in: ["Pending", "Approved"] },
      fromDate: { $lte: to },
      toDate: { $gte: from },
    });
    if (overlap) {
      return res.status(409).json({ message: "You already have a leave request covering some of these dates" });
    }

    const { classTeacherId, semesterId } = await resolveClassTeacher(student);

    const totalDays = halfDay ? 0.5 : daysBetweenInclusive(from, to);
    const rangeLabel =
      from.getTime() === to.getTime()
        ? from.toDateString()
        : `${from.toDateString()} – ${to.toDateString()}`;

    const studentName = student.userId?.name || "A student";
    const message = `${studentName} (Roll ${student.roll}) requested ${leaveType} leave for ${rangeLabel}${halfDay ? " (half day)" : ""}.`;

    const leave = await StudentLeave.create({
      studentId,
      collegeId: student.collegeId,
      branchId: student.branchId,
      departmentId: student.departmentId,
      batchId: student.batchId,
      sectionId: student.sectionId,
      classId: student.currentClassId,
      yearNumber: student.currentYearNumber,
      semesterId,
      leaveType,
      fromDate: from,
      toDate: to,
      isHalfDay: halfDay,
      totalDays,
      reason: reason.trim(),
      attachmentUrl: attachmentUrl || null,
      attachmentName: attachmentName || null,
      classTeacherId,
      teacherNotification: classTeacherId
        ? { message, read: false, createdAt: new Date() }
        : undefined,
    });

    // Notify masters
    await notifyMasters({ actingUser, message });
    if (classTeacherId) {
      const ct = await Teacher.findById(classTeacherId).select("userId");
      await notifyUser(ct?.userId, {
        type: "leave_requested",
        title: "New student leave request",
        message,
        refType: "leave",
        refId: leave._id,
      });
    }

    return res.status(201).json({
      ...(await shapeLeave(leave)),
      notifiedClassTeacher: Boolean(classTeacherId),
    });
  } catch (error) {
    console.error("REQUEST STUDENT LEAVE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// -----------------------------------------------------------------------
// GET /api/student-leaves/student/:studentId
// A student's own leave history, newest first.
// -----------------------------------------------------------------------
export const getStudentLeaves = async (req, res) => {
  try {
    const leaves = await StudentLeave.find({ studentId: req.params.studentId }).sort({ createdAt: -1 });
    return res.status(200).json(await Promise.all(leaves.map(shapeLeave)));
  } catch (error) {
    console.error("GET STUDENT LEAVES ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// -----------------------------------------------------------------------
// GET /api/student-leaves/class-teacher/:teacherId?status=Pending
// Requests routed to a class teacher (their inbox).
// -----------------------------------------------------------------------
export const getLeavesForClassTeacher = async (req, res) => {
  try {
    const filter = { classTeacherId: req.params.teacherId };
    if (req.query.status) filter.status = req.query.status;

    const leaves = await StudentLeave.find(filter).sort({ createdAt: -1 });
    return res.status(200).json(await Promise.all(leaves.map(shapeLeave)));
  } catch (error) {
    console.error("GET CLASS TEACHER LEAVES ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// -----------------------------------------------------------------------
// GET /api/student-leaves?collegeId=&branchId=&departmentId=&batchId=&classId=&status=
// Master/director view across classes.
// -----------------------------------------------------------------------
export const getStudentLeavesFiltered = async (req, res) => {
  try {
    const filter = {};
    ["collegeId", "branchId", "departmentId", "batchId", "sectionId", "classId", "status"].forEach((k) => {
      if (req.query[k]) filter[k] = req.query[k];
    });
    const leaves = await StudentLeave.find(filter).sort({ createdAt: -1 });
    return res.status(200).json(await Promise.all(leaves.map(shapeLeave)));
  } catch (error) {
    console.error("GET STUDENT LEAVES FILTERED ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// -----------------------------------------------------------------------
// PATCH /api/student-leaves/:leaveId/decide
// Body: { decision: "Approved" | "Rejected", note, userId }
// Allowed: the class teacher this request was routed to, or master/director.
// On approval, marks each covered day as leave in StudentAttendance.
// -----------------------------------------------------------------------
export const decideStudentLeave = async (req, res) => {
  try {
    const actingUserId = requireUser(req, res);
    if (!actingUserId) return;

    const { decision, note } = req.body;
    if (!["Approved", "Rejected"].includes(decision)) {
      return res.status(400).json({ message: "decision must be 'Approved' or 'Rejected'" });
    }

    const actingUser = await loadActingUser(actingUserId, res);
    if (!actingUser) return;

    const leave = await StudentLeave.findById(req.params.leaveId);
    if (!leave) return res.status(404).json({ message: "Leave request not found" });
    if (leave.status !== "Pending") {
      return res.status(409).json({ message: `This request is already ${leave.status}` });
    }

    // Authorization
    const isPrivileged = ["master", "director", "admin"].includes(actingUser.role);
    let isAssignedTeacher = false;
    if (actingUser.role === "teacher" && leave.classTeacherId) {
      // A master may hold a Teacher record in several colleges: the class teacher can be any of them.
      const myTeacherDocs = await Teacher.find({ userId: actingUser._id }).select("_id");
      isAssignedTeacher = myTeacherDocs.some((t) => String(t._id) === String(leave.classTeacherId));
    }
    if (!isPrivileged && !isAssignedTeacher) {
      return res.status(403).json({ message: "Only the class teacher or an administrator can decide this request" });
    }

    leave.status = decision;
    leave.decidedBy = actingUser._id;
    leave.decidedByName = actingUser.name;
    leave.decidedAt = new Date();
    leave.decisionNote = note?.trim() || null;
    await leave.save();

    // On approval, reflect it in the student's attendance calendar
    if (decision === "Approved") {
      await applyLeaveToAttendance(leave, actingUser._id);
    }

    const student = await Student.findById(leave.studentId).populate("userId", "name");
    await notifyUser(student?.userId?._id, {
      type: decision === "Approved" ? "leave_approved" : "leave_rejected",
      title: `Leave ${decision.toLowerCase()}`,
      message:
        `Your ${leave.leaveType} leave (${leave.fromDate.toDateString()}${
          leave.fromDate.getTime() !== leave.toDate.getTime() ? ` – ${leave.toDate.toDateString()}` : ""
        }) was ${decision.toLowerCase()} by ${actingUser.name}.` +
        (leave.decisionNote ? ` Note: ${leave.decisionNote}` : ""),
      refType: "leave",
      refId: leave._id,
    });
    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${decision.toLowerCase()} ${student?.userId?.name || "a student"}'s ${leave.leaveType} leave (${leave.fromDate.toDateString()}${
        leave.fromDate.getTime() !== leave.toDate.getTime() ? ` – ${leave.toDate.toDateString()}` : ""
      }).`,
    });

    return res.status(200).json(await shapeLeave(leave));
  } catch (error) {
    console.error("DECIDE STUDENT LEAVE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// -----------------------------------------------------------------------
// PATCH /api/student-leaves/:leaveId/cancel
// Student withdraws a request that is still Pending.
// -----------------------------------------------------------------------
export const cancelStudentLeave = async (req, res) => {
  try {
    const actingUserId = requireUser(req, res);
    if (!actingUserId) return;

    const actingUser = await loadActingUser(actingUserId, res);
    if (!actingUser) return;

    const leave = await StudentLeave.findById(req.params.leaveId);
    if (!leave) return res.status(404).json({ message: "Leave request not found" });

    if (actingUser.role === "student") {
      const student = await Student.findById(leave.studentId).select("userId");
      if (String(student?.userId) !== String(actingUser._id)) {
        return res.status(403).json({ message: "You can only cancel your own requests" });
      }
    }
    if (leave.status !== "Pending") {
      return res.status(409).json({ message: `Only pending requests can be cancelled (this one is ${leave.status})` });
    }

    leave.status = "Cancelled";
    await leave.save();

    const student = await Student.findById(leave.studentId).populate("userId", "name");
    if (leave.classTeacherId) {
      const ct = await Teacher.findById(leave.classTeacherId).select("userId");
      await notifyUser(ct?.userId, {
        type: "leave_cancelled",
        title: "Leave request cancelled",
        message: `${student?.userId?.name || "A student"} cancelled their ${leave.leaveType} leave request.`,
        refType: "leave",
        refId: leave._id,
      });
    }
    await notifyMasters({
      actingUser,
      message: `${student?.userId?.name || "A student"} cancelled their ${leave.leaveType} leave request.`,
    });

    return res.status(200).json(await shapeLeave(leave));
  } catch (error) {
    console.error("CANCEL STUDENT LEAVE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// -----------------------------------------------------------------------
// PATCH /api/student-leaves/teacher-notifications/read
// Body: { teacherId }
// Marks all of a class teacher's leave notifications as read.
// -----------------------------------------------------------------------
export const markTeacherLeaveNotificationsRead = async (req, res) => {
  try {
    const { teacherId } = req.body;
    if (!teacherId) return res.status(400).json({ message: "teacherId is required" });

    const result = await StudentLeave.updateMany(
      { classTeacherId: teacherId, "teacherNotification.read": false },
      { $set: { "teacherNotification.read": true } }
    );
    return res.status(200).json({ updated: result.modifiedCount });
  } catch (error) {
    console.error("MARK TEACHER LEAVE NOTIFICATIONS READ ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// ---- helper: write approved leave days into StudentAttendance ----------
async function applyLeaveToAttendance(leave, actingUserId) {
  const student = await Student.findById(leave.studentId);
  if (!student) return;

  let doc = await StudentAttendance.findOne({ studentId: leave.studentId });
  if (!doc) {
    const College = Student.db.model("College");
    const college = await College.findOne(
      { _id: student.collegeId, "branches._id": student.branchId },
      { "branches.$": 1 }
    );
    const dept = college?.branches?.[0]?.departments?.find(
      (d) => String(d._id) === String(student.departmentId)
    );
    doc = await StudentAttendance.create({
      studentId: student._id,
      collegeId: student.collegeId,
      branchId: student.branchId,
      departmentId: student.departmentId,
      courseId: dept?.courseId || null,
      batchId: student.batchId,
      sectionId: student.sectionId,
      years: [],
    });
  }

  // "Sick" and "Casual" both count as paid leave for the day-level rollup;
  // half-day keeps the "Half Day" status.
  const dayStatus = leave.isHalfDay ? "Half Day" : "Paid Leave";

  const cursor = new Date(leave.fromDate);
  while (cursor <= leave.toDate) {
    const calYear = cursor.getUTCFullYear();
    const calMonth = cursor.getUTCMonth() + 1;

    let yearEntry = doc.years.find((y) => y.year === calYear);
    if (!yearEntry) {
      doc.years.push({ year: calYear, months: [] });
      yearEntry = doc.years[doc.years.length - 1];
    }
    let monthEntry = yearEntry.months.find((m) => m.month === calMonth);
    if (!monthEntry) {
      yearEntry.months.push({ month: calMonth, days: [] });
      monthEntry = yearEntry.months[yearEntry.months.length - 1];
    }

    let dayEntry = monthEntry.days.find((d) => d.date.getTime() === cursor.getTime());
    if (!dayEntry) {
      monthEntry.days.push({
        date: new Date(cursor),
        yearNumber: leave.yearNumber,
        periods: [],
        totalPeriods: 0,
        presentPeriods: 0,
        dayStatus,
      });
      dayEntry = monthEntry.days[monthEntry.days.length - 1];
    }

    dayEntry.dayStatus = dayStatus;
    dayEntry.remarks = `${leave.leaveType} leave (approved)`;
    dayEntry.periods.forEach((p) => {
      p.status = leave.isHalfDay ? p.status : "Paid Leave";
      p.lastEditedBy = actingUserId;
      p.lastEditedAt = new Date();
    });

    cursor.setUTCDate(cursor.getUTCDate() + 1);
  }

  await doc.save();
}

// Shared with leaveRequestController.js (mobile unified leave API)
export { toUtcDay, daysBetweenInclusive, shapeLeave };
