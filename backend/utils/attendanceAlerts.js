import User from "../models/userModel.js";
import Teacher from "../models/teacherModel.js";
import Student from "../models/studentModel.js";
import ClassTimetable from "../models/classTimetableModel.js";
import Semester from "../models/semesterModel.js";
import Notification from "../models/notificationModel.js";
import { notifyUser } from "./notify.js";

// In-app (bell) notifications for attendance and timetable events:
//   - a teacher is marked absent          -> masters
//   - student(s) marked absent            -> masters + the class teacher(s)
//   - a period is changed / added / swapped, or a timetable is saved
//                                         -> masters (+ the affected teacher)
// Everything here is fire-and-forget: a failure is logged and never breaks the
// attendance/timetable action that triggered it.

const DEDUPE_MINUTES = 10;

// Skip an identical notification that was already sent to this user a moment
// ago (attendance is often saved twice in a row).
async function notifyOnce(userId, payload) {
  if (!userId) return;
  try {
    const since = new Date(Date.now() - DEDUPE_MINUTES * 60 * 1000);
    const dup = await Notification.exists({
      userId,
      type: payload.type,
      message: payload.message,
      createdAt: { $gte: since },
    });
    if (dup) return;
  } catch (err) {
    console.error("notifyOnce dedupe check failed:", err.message);
  }
  await notifyUser(userId, payload);
}

const same = (a, b) => a != null && b != null && String(a) === String(b);

export async function notifyMastersInApp(payload, { exceptUserId } = {}) {
  try {
    const masters = await User.find({ $or: [{ role: "master" }, { roles: "master" }] }).select("_id");
    await Promise.all(
      masters.filter((m) => !same(m._id, exceptUserId)).map((m) => notifyOnce(m._id, payload))
    );
  } catch (err) {
    console.error("notifyMastersInApp failed:", err.message);
  }
}

// teacherIds are Teacher document ids (not user ids).
export async function notifyTeachersInApp(teacherIds, payload, { exceptUserId } = {}) {
  try {
    const ids = [...new Set((teacherIds || []).filter(Boolean).map(String))];
    if (!ids.length) return;
    const teachers = await Teacher.find({ _id: { $in: ids } }).select("userId");
    await Promise.all(
      teachers.filter((t) => !same(t.userId, exceptUserId)).map((t) => notifyOnce(t.userId, payload))
    );
  } catch (err) {
    console.error("notifyTeachersInApp failed:", err.message);
  }
}

export async function teacherDisplayName(teacher) {
  if (teacher?.userId?.name) return teacher.userId.name;
  try {
    const id = teacher?.userId?._id || teacher?.userId;
    const u = id ? await User.findById(id).select("name") : null;
    return u?.name || "A teacher";
  } catch {
    return "A teacher";
  }
}

// Same lookup the student-leave flow uses to find a student's class teacher.
export async function classTeacherOf(student) {
  try {
    if (!student?.currentClassId) return null;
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
    return entry?.classTeacherId || null;
  } catch {
    return null;
  }
}

// A teacher was marked absent (for a period or the whole day).
export async function notifyTeacherAbsent({ teacher, when, actingUserId }) {
  const name = await teacherDisplayName(teacher);
  await notifyMastersInApp(
    {
      type: "teacher_absent",
      title: "Teacher absent",
      message: `${name} is absent ${when}.`,
      refType: "attendance",
      refId: teacher?._id || null,
    },
    { exceptUserId: actingUserId }
  );
}

// One or more students were marked absent. Masters and each student's class
// teacher get a single message naming the students.
export async function notifyStudentsAbsent({ studentIds, period, subjectName, date, wholeDay = false, actingUserId }) {
  try {
    const ids = [...new Set((studentIds || []).filter(Boolean).map(String))];
    if (!ids.length) return;
    const students = await Student.find({ _id: { $in: ids } }).populate("userId", "name");
    if (!students.length) return;

    const names = students.map((s) => s.userId?.name || "A student");
    const shown = names.slice(0, 6).join(", ") + (names.length > 6 ? ` and ${names.length - 6} more` : "");
    const dayText = date ? new Date(date).toDateString() : "today";
    const scope = wholeDay ? "for the whole day" : [period, subjectName].filter(Boolean).join(" · ");
    const message = `${shown} ${names.length === 1 ? "is" : "are"} absent${
      scope ? (wholeDay ? ` ${scope}` : ` in ${scope}`) : ""
    } on ${dayText}.`;
    const payload = {
      type: "student_absent",
      title: names.length === 1 ? "Student absent" : `${names.length} students absent`,
      message,
      refType: "attendance",
      refId: students[0]._id,
    };

    await notifyMastersInApp(payload, { exceptUserId: actingUserId });
    const classTeachers = await Promise.all(students.map(classTeacherOf));
    await notifyTeachersInApp(classTeachers, payload, { exceptUserId: actingUserId });
  } catch (err) {
    console.error("notifyStudentsAbsent failed:", err.message);
  }
}

// A period was changed, added, swapped for a substitute, or a timetable saved.
export async function notifyPeriodChange({ title = "Period changed", message, teacherIds = [], actingUserId }) {
  const payload = { type: "period_change", title, message, refType: "period", refId: null };
  await notifyMastersInApp(payload, { exceptUserId: actingUserId });
  await notifyTeachersInApp(teacherIds, payload, { exceptUserId: actingUserId });
}