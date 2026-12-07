import StudentRemark from "../models/studentRemarkModel.js";
import Student from "../models/studentModel.js";
import Teacher from "../models/teacherModel.js";
import User from "../models/userModel.js";
import College from "../models/collegeModel.js";
import ClassTimetable from "../models/classTimetableModel.js";
import Semester from "../models/semesterModel.js";
import { directorUserIds, notifyUsers } from "../utils/studentNotify.js";

const SENTIMENTS = ["Positive", "Neutral", "Needs Attention"];
const CATEGORIES = ["Academic", "Attendance", "Behaviour", "Participation", "Achievement", "General"];

/* ------------------------------------------------------------------ */
/*  helpers                                                            */
/* ------------------------------------------------------------------ */

// The caller must own this Teacher record (a master may hold one per college)
async function loadMyTeacher(req, res, teacherId) {
  const teacher = await Teacher.findById(teacherId);
  if (!teacher) {
    res.status(404).json({ message: "Teacher not found" });
    return null;
  }
  if (String(teacher.userId) !== String(req.authUser?.userId)) {
    res.status(403).json({ message: "This is not your teacher profile" });
    return null;
  }
  return teacher;
}

// classId -> Set of subject names this teacher teaches there (active-semester timetable)
async function teachingClasses(teacher) {
  const activeSem = await Semester.findOne({ branchId: teacher.branchId, status: "Active" }).select("_id");
  const entry =
    (activeSem && (teacher.timetableHistory || []).find((e) => String(e.semesterId) === String(activeSem._id))) ||
    (teacher.timetableHistory || []).find((e) => e.isActive) ||
    null;
  const map = new Map();
  (entry?.slots || []).forEach((s) => {
    if (!s.classId || !s.subject) return;
    const k = String(s.classId);
    if (!map.has(k)) map.set(k, new Set());
    map.get(k).add(s.subject);
  });
  return map;
}

// Classes where this teacher is the CLASS TEACHER (same rule as the leave flow)
async function classTeacherClassIds(teacher) {
  const timetables = await ClassTimetable.find({ "timetableHistory.classTeacherId": teacher._id }).select(
    "branchId classId timetableHistory.semesterId timetableHistory.classTeacherId timetableHistory.isActive"
  );
  const branchIds = [...new Set(timetables.map((t) => String(t.branchId)))];
  const sems = await Semester.find({ branchId: { $in: branchIds }, status: "Active" }).select("_id branchId");
  const semByBranch = {};
  sems.forEach((s) => { semByBranch[String(s.branchId)] = String(s._id); });

  const ids = new Set();
  timetables.forEach((t) => {
    const sid = semByBranch[String(t.branchId)];
    const entry =
      (sid && t.timetableHistory.find((h) => String(h.semesterId) === sid)) ||
      t.timetableHistory.find((h) => h.isActive) ||
      null;
    if (entry && String(entry.classTeacherId) === String(teacher._id)) ids.add(String(t.classId));
  });
  return ids;
}

// classId -> { department, section } for readable class labels
async function classLabels(teacher) {
  const college = await College.findById(teacher.collegeId).select("branches");
  const branch = college?.branches?.id(teacher.branchId);
  const map = {};
  (branch?.departments || []).forEach((d) =>
    (d.batches || []).forEach((b) =>
      (b.sections || []).forEach((s) =>
        (s.classes || []).forEach((c) => {
          map[String(c._id)] = { department: d.name, batch: b.label, section: s.label, room: c.label };
        })
      )
    )
  );
  return map;
}

async function masterUserIds() {
  const masters = await User.find({ $or: [{ role: "master" }, { roles: "master" }] }).select("_id");
  return masters.map((m) => String(m._id));
}

function shape(r, student) {
  return {
    _id: r._id,
    studentId: r.studentId,
    studentName: student?.userId?.name || "Student",
    roll: student?.roll || "",
    yearNumber: r.yearNumber,
    relation: r.relation,
    subject: r.subject,
    sentiment: r.sentiment,
    category: r.category,
    message: r.message,
    teacherName: r.teacherName,
    createdAt: r.createdAt,
  };
}

// GET /api/student-remarks/my-students/:teacherId
// ACTIVE students the teacher can write about: the classes they are class teacher of
// plus every class they teach a subject in (active-semester timetable).
export const getMyRemarkStudents = async (req, res) => {
  try {
    const teacher = await loadMyTeacher(req, res, req.params.teacherId);
    if (!teacher) return;

    const [teaching, ctIds, labels] = await Promise.all([
      teachingClasses(teacher),
      classTeacherClassIds(teacher),
      classLabels(teacher),
    ]);
    const classIds = [...new Set([...teaching.keys(), ...ctIds])];
    if (!classIds.length) return res.status(200).json({ students: [] });

    const students = await Student.find({
      collegeId: teacher.collegeId,
      status: "Active",
      currentClassId: { $in: classIds },
    })
      .select("roll userId currentClassId currentYearNumber")
      .populate("userId", "name")
      .sort({ roll: 1 })
      .lean();

    return res.status(200).json({
      students: students.map((s) => {
        const cid = String(s.currentClassId);
        const lab = labels[cid] || {};
        return {
          _id: s._id,
          name: s.userId?.name || "Unnamed",
          roll: s.roll,
          yearNumber: s.currentYearNumber,
          classId: cid,
          classLabel: [lab.department, lab.section].filter(Boolean).join(" · ") || "Class",
          isClassTeacher: ctIds.has(cid),
          subjects: [...(teaching.get(cid) || [])],
        };
      }),
    });
  } catch (error) {
    console.error("GET REMARK STUDENTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/student-remarks/teacher/:teacherId — remarks this teacher wrote, newest first
export const getTeacherRemarks = async (req, res) => {
  try {
    const teacher = await loadMyTeacher(req, res, req.params.teacherId);
    if (!teacher) return;

    const remarks = await StudentRemark.find({ teacherId: teacher._id }).sort({ createdAt: -1 }).limit(300).lean();
    const students = await Student.find({ _id: { $in: remarks.map((r) => r.studentId) } })
      .select("roll userId")
      .populate("userId", "name")
      .lean();
    const byId = new Map(students.map((s) => [String(s._id), s]));
    return res.status(200).json(remarks.map((r) => shape(r, byId.get(String(r.studentId)))));
  } catch (error) {
    console.error("GET TEACHER REMARKS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/student-remarks/student/:studentId — a student's own remarks, or any student's for staff
export const getStudentRemarks = async (req, res) => {
  try {
    const me = req.authUser || {};
    const student = await Student.findById(req.params.studentId).select("userId roll").populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });
    if (me.role === "student" && String(student.userId?._id) !== String(me.userId)) {
      return res.status(403).json({ message: "You can only view your own remarks" });
    }
    const remarks = await StudentRemark.find({ studentId: student._id }).sort({ createdAt: -1 }).lean();
    return res.status(200).json(remarks.map((r) => shape(r, student)));
  } catch (error) {
    console.error("GET STUDENT REMARKS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/student-remarks
// Body: { teacherId, studentId, sentiment, category, subject, message }
// Notifies the student, the college director(s) and the master(s).
export const createStudentRemark = async (req, res) => {
  try {
    const { teacherId, studentId, sentiment, category, subject } = req.body;
    const message = String(req.body.message || "").trim();

    if (!teacherId || !studentId) return res.status(400).json({ message: "teacherId and studentId are required" });
    if (!message) return res.status(400).json({ message: "Please write the remark" });
    if (message.length > 1000) return res.status(400).json({ message: "Remark is too long (max 1000 characters)" });

    const teacher = await loadMyTeacher(req, res, teacherId);
    if (!teacher) return;

    const student = await Student.findById(studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });
    if (student.status !== "Active") return res.status(409).json({ message: "Remarks can only be written for active students" });
    if (String(student.collegeId) !== String(teacher.collegeId)) {
      return res.status(403).json({ message: "This student is not in your college" });
    }

    // The teacher must be this student's class teacher, or teach their class
    const cid = String(student.currentClassId);
    const [teaching, ctIds] = await Promise.all([teachingClasses(teacher), classTeacherClassIds(teacher)]);
    const isClassTeacher = ctIds.has(cid);
    const subjects = [...(teaching.get(cid) || [])];
    if (!isClassTeacher && !subjects.length) {
      return res.status(403).json({ message: "You can only write remarks for your class students or students you teach" });
    }

    const actingUser = await User.findById(req.authUser.userId);
    const cleanSubject = subject && subjects.includes(subject) ? subject : null;
    const remark = await StudentRemark.create({
      studentId: student._id,
      studentUserId: student.userId?._id || null,
      collegeId: student.collegeId,
      branchId: student.branchId,
      classId: student.currentClassId,
      yearNumber: student.currentYearNumber,
      teacherId: teacher._id,
      teacherUserId: req.authUser.userId,
      teacherName: actingUser?.name || "Teacher",
      relation: isClassTeacher ? "Class Teacher" : "Subject Teacher",
      subject: cleanSubject,
      sentiment: SENTIMENTS.includes(sentiment) ? sentiment : "Neutral",
      category: CATEGORIES.includes(category) ? category : "General",
      message,
    });

    // ---- notifications: student + director(s) + master(s) -------------
    const who = student.userId?.name || "a student";
    const roleLabel = remark.relation + (cleanSubject ? ` – ${cleanSubject}` : "");

    await notifyUsers({
      actingUser,
      userIds: [student.userId?._id],
      message: `New ${remark.sentiment.toLowerCase()} remark from ${actingUser?.name} (${roleLabel}) on ${remark.category.toLowerCase()}: ${message}`,
    });
    const staff = [...(await directorUserIds(student.collegeId)), ...(await masterUserIds())].filter(
      (id) => id !== String(req.authUser.userId)
    );
    await notifyUsers({
      actingUser,
      userIds: staff,
      message: `${actingUser?.name} (${roleLabel}) added a ${remark.sentiment.toLowerCase()} remark for ${who} (Roll ${student.roll}) on ${remark.category.toLowerCase()}: ${message}`,
    });

    return res.status(201).json(shape(remark, student));
  } catch (error) {
    console.error("CREATE STUDENT REMARK ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/student-remarks/:remarkId — the author, or a master
export const deleteStudentRemark = async (req, res) => {
  try {
    const remark = await StudentRemark.findById(req.params.remarkId);
    if (!remark) return res.status(404).json({ message: "Remark not found" });
    const isAuthor = String(remark.teacherUserId) === String(req.authUser?.userId);
    if (!isAuthor && req.authUser?.role !== "master") {
      return res.status(403).json({ message: "Only the author can delete this remark" });
    }
    await remark.deleteOne();
    return res.status(200).json({ ok: true });
  } catch (error) {
    console.error("DELETE STUDENT REMARK ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};