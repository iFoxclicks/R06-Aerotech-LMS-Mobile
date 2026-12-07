import User from "../models/userModel.js";
import Student from "../models/studentModel.js";
import Teacher from "../models/teacherModel.js";
import { classTeacherOf } from "./attendanceAlerts.js";

// SecurityAlert.notifiedRoles must hold real USER IDS (that is what the bell feed, getMyAlerts and
// the push mirror match on) - not role names like "Master" or "Other Master Admins".

export async function masterUserIds(excludeIds = []) {
  const skip = new Set(excludeIds.filter(Boolean).map(String));
  const masters = await User.find({ $or: [{ role: "master" }, { roles: "master" }] }).select("_id");
  return masters.map((m) => String(m._id)).filter((id) => !skip.has(id));
}

// Who is told when an account gets locked after repeated failed logins:
//   student  -> masters + the student's class teacher
//   teacher / director -> masters
//   master   -> the other masters
export async function lockoutRecipientIds(user) {
  try {
    const ids = new Set(await masterUserIds([user._id]));
    if (user.role === "student") {
      const student = await Student.findOne({ userId: user._id }).select("currentClassId branchId departmentId batchId sectionId");
      const classTeacherId = await classTeacherOf(student);
      if (classTeacherId) {
        const teacher = await Teacher.findById(classTeacherId).select("userId");
        if (teacher?.userId) ids.add(String(teacher.userId));
      }
    }
    return [...ids];
  } catch (err) {
    console.error("lockoutRecipientIds failed:", err.message);
    return [];
  }
}