import mongoose from "mongoose";
import ClassTimetable from "../models/classTimetableModel.js";
import College from "../models/collegeModel.js";
import User from "../models/userModel.js";
import Teacher from "../models/teacherModel.js";
import Semester from "../models/semesterModel.js";
import SecurityAlert from "../models/securityAlertModel.js";
import { notifyPeriodChange } from "../utils/attendanceAlerts.js";
import { crossCollegeClash } from "../utils/teacherPlacements.js";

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

// Resolve the classSchema subdocument inside College, so we can write
// timetableId back onto it after a save.
function locateClassInCollege(college, { branchId, departmentId, batchId, sectionId, classId }) {
  const branch = college.branches.id(branchId);
  if (!branch) return { error: "Branch not found" };
  const department = branch.departments.id(departmentId);
  if (!department) return { error: "Department not found" };
  const batch = department.batches.id(batchId);
  if (!batch) return { error: "Batch not found" };
  const section = sectionId ? batch.sections.id(sectionId) : batch.sections[0];
  if (!section) return { error: "Section not found" };
  const cls = section.classes.id(classId);
  if (!cls) return { error: "Classroom not found" };
  return { branch, department, batch, section, cls };
}

// POST /api/class-timetables
// Body: { collegeId, branchId, departmentId, batchId, sectionId, classId,
//         courseId, yearNumber, semesterId, workingHoursStart, workingHoursEnd,
//         slots: [...], userId }
//
// Upserts the ClassTimetable doc for this classroom (one doc per class,
// enforced by the unique compound index). If a timetable already exists
// for this semesterId, its slots are replaced in place; if this is a new
// semester, the previous active entry is marked inactive and a new one
// pushed — same pattern as teacherModel's semesterTimetableSchema.
export const saveClassTimetable = async (req, res) => {
  try {
    const {
      collegeId, branchId, departmentId, batchId, sectionId, classId,
      courseId, yearNumber, semesterId, shiftId,
      workingHoursStart, workingHoursEnd, slots,
    } = req.body;

    const userId = requireUser(req, res);
    if (!userId) return;

    if (!collegeId || !branchId || !departmentId || !batchId || !sectionId || !classId) {
      return res.status(400).json({ message: "collegeId, branchId, departmentId, batchId, sectionId and classId are all required" });
    }
    if (!courseId) return res.status(400).json({ message: "courseId is required" });
    if (!yearNumber) return res.status(400).json({ message: "yearNumber is required" });
    if (!semesterId) return res.status(400).json({ message: "semesterId is required" });
    const semesterDoc = await Semester.findOne({ _id: semesterId, branchId });
    if (!semesterDoc) {
      return res.status(400).json({ message: "Invalid semester for this branch." });
    }
    if (!Array.isArray(slots)) return res.status(400).json({ message: "slots must be an array" });

    // Frontend sends "" for unset ObjectId refs (teacherId, subjectId) since
    // that's the controlled-input empty value — Mongoose casts null/undefined
    // to ObjectId fine, but not "", so normalize here before it hits the schema.
    const sanitizedSlots = slots.map((s) => ({
      ...s,
      subjectId: s.subjectId || null,
      teacherId: s.teacherId || null,
      labRoom: s.labRoom || null,
    }));

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const located = locateClassInCollege(college, { branchId, departmentId, batchId, sectionId, classId });
    if (located.error) return res.status(404).json({ message: located.error });
    const { branch, cls } = located;

    // A master who teaches in several colleges can't be in two classrooms at the same time.
    // Only people with a Teacher record in another college are checked (everyone else costs one count query).
    const clashCache = new Map();
    for (const s of sanitizedSlots) {
      if (!s.teacherId) continue;
      const period = branch.shifts.id(s.shiftId)?.periods.id(s.periodId);
      if (!period) continue;
      const key = String(s.teacherId);
      if (!clashCache.has(key)) {
        const t = await Teacher.findById(key).select("userId collegeId");
        const siblings = t ? await Teacher.countDocuments({ userId: t.userId, _id: { $ne: t._id } }) : 0;
        clashCache.set(key, siblings > 0 ? t : null);
      }
      const tDoc = clashCache.get(key);
      if (!tDoc) continue;
      const clash = await crossCollegeClash(tDoc, { day: s.day, startTime: period.startTime, endTime: period.endTime });
      if (clash) {
        const who = await User.findById(tDoc.userId).select("name");
        return res.status(409).json({ message: `${who?.name || "This teacher"}: ${clash}` });
      }
    }

    let timetable = await ClassTimetable.findOne({ branchId, departmentId, batchId, sectionId, classId });

    if (!timetable) {
      timetable = new ClassTimetable({
        collegeId, branchId, departmentId, batchId, sectionId, classId,
        courseId, yearNumber,
        timetableHistory: [],
        creatorId: userId,
      });
    } else {
      // Curriculum position can drift year-to-year even though the
      // classroom (document) itself stays the same.
      timetable.courseId = courseId;
      timetable.yearNumber = yearNumber;
    }

    if (!timetable.timetableHistory) timetable.timetableHistory = [];
    const existingEntry = timetable.timetableHistory.find(
      (h) => String(h.semesterId) === String(semesterId)
    );

    const inScope = (s) => !shiftId || String(s.shiftId) === String(shiftId);
    // Capture prior teacher assignments (before overwrite) so we can clear
    // stale teacher-side slots for teachers removed from this class.
    const priorTeacherByKey = new Map();
(existingEntry?.slots || []).filter(inScope).forEach((s) => {
  if (s.teacherId) {
    priorTeacherByKey.set(`${s.day}__${s.shiftId}__${s.periodId}`, String(s.teacherId));
  }
});

    if (existingEntry) {
      existingEntry.workingHoursStart = workingHoursStart ?? existingEntry.workingHoursStart;
      existingEntry.workingHoursEnd = workingHoursEnd ?? existingEntry.workingHoursEnd;
    
      if (!existingEntry.slots) existingEntry.slots = [];
    
      // const keyOf = (s) => `${s.day}__${s.shiftId}__${s.periodId}`;
      // const incomingKeys = new Set(sanitizedSlots.map(keyOf));
      // const untouchedExisting = existingEntry.slots.filter((s) => !incomingKeys.has(keyOf(s)));
      // existingEntry.slots = [...untouchedExisting, ...sanitizedSlots];
      const otherShiftSlots = existingEntry.slots.filter((s) => !inScope(s));
existingEntry.slots = [...otherShiftSlots, ...sanitizedSlots];
    } else {
      const previousActive = timetable.timetableHistory.find((h) => h.isActive);
      timetable.timetableHistory.forEach((h) => { h.isActive = false; });
      timetable.timetableHistory.push({
        semesterId,
        classTeacherId: previousActive?.classTeacherId || null, // carry forward, editable per semester
        workingHoursStart: workingHoursStart ?? null,
        workingHoursEnd: workingHoursEnd ?? null,
        slots: sanitizedSlots,
        isActive: true,
      });
    }

    await timetable.save();

    if (String(cls.timetableId || "") !== String(timetable._id)) {
      cls.timetableId = timetable._id;
      college.userId = userId;
      await college.save();
    }

    // ---- Sync to the teacher side ----
    // For each slot that names a teacherId, write the reciprocal slot into
    // that teacher's timetableHistory for the same day/shift/period. For
    // slots on this class where the teacher previously assigned was
    // removed or changed, clear that teacher's stale slot too.

    const newKeysWithTeacher = new Set();

    for (const s of sanitizedSlots) {
      if (!s.teacherId) continue;
      const key = `${s.day}__${s.shiftId}__${s.periodId}`;
      newKeysWithTeacher.add(key);
      const priorTeacherId = priorTeacherByKey.get(key);

      const shiftDoc = branch.shifts.id(s.shiftId);
      const periodDoc = shiftDoc?.periods.id(s.periodId);

      // Clear a DIFFERENT teacher who previously held this exact slot.
      if (priorTeacherId && priorTeacherId !== String(s.teacherId)) {
        const oldTeacherDoc = await Teacher.findById(priorTeacherId);
        if (oldTeacherDoc) {
          if (!oldTeacherDoc.timetableHistory) oldTeacherDoc.timetableHistory = [];
          const oldEntry = oldTeacherDoc.timetableHistory.find((e) => String(e.semesterId) === String(semesterId));
          const oldSlot = oldEntry?.slots.find(
            (ts) => ts.day === s.day && String(ts.shiftId) === String(s.shiftId) && String(ts.periodId) === String(s.periodId)
          );
          if (oldSlot) {
            oldSlot.deleteOne();
            await oldTeacherDoc.save();
          }
        }
      }

      const teacherDoc = await Teacher.findById(s.teacherId);
      if (!teacherDoc) continue;

      if (!teacherDoc.timetableHistory) teacherDoc.timetableHistory = [];

      let teacherEntry = teacherDoc.timetableHistory.find((e) => String(e.semesterId) === String(semesterId));
if (!teacherEntry) {
  teacherDoc.timetableHistory.push({ semesterId, slots: [], isActive: true });
  teacherEntry = teacherDoc.timetableHistory[teacherDoc.timetableHistory.length - 1];
}
if (!teacherEntry.slots) teacherEntry.slots = [];

      let teacherSlot = teacherEntry.slots.find(
        (ts) => ts.day === s.day && String(ts.shiftId) === String(s.shiftId) && String(ts.periodId) === String(s.periodId)
      );

      if (!teacherSlot) {
        teacherEntry.slots.push({
          day: s.day, shiftId: s.shiftId, periodId: s.periodId,
          periodLabel: periodDoc?.label || "",
          startTime: periodDoc?.startTime || "",
          endTime: periodDoc?.endTime || "",
          subject: s.subject || null,
          departmentId, batchId, sectionId, classId,
        });
      } else {
        teacherSlot.subject = s.subject || teacherSlot.subject;
        teacherSlot.departmentId = departmentId;
        teacherSlot.batchId = batchId;
        teacherSlot.sectionId = sectionId;
        teacherSlot.classId = classId;
      }

      await teacherDoc.save();
    }

    // Clear teachers who HELD a slot in this class before, but that slot no
    // longer has a teacher (or was removed) in this save.
    for (const [key, priorTeacherId] of priorTeacherByKey.entries()) {
      if (newKeysWithTeacher.has(key)) continue;
      const [day, shiftId, periodId] = key.split("__");
      const oldTeacherDoc = await Teacher.findById(priorTeacherId);
      if (!oldTeacherDoc) continue;
      if (!oldTeacherDoc.timetableHistory) oldTeacherDoc.timetableHistory = [];
      const oldEntry = oldTeacherDoc.timetableHistory.find((e) => String(e.semesterId) === String(semesterId));
      const oldSlot = oldEntry?.slots.find(
        (ts) => ts.day === day && String(ts.shiftId) === String(shiftId) && String(ts.periodId) === String(periodId)
      );
      if (oldSlot) {
        oldSlot.deleteOne();
        await oldTeacherDoc.save();
      }
    }

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} set the timetable for classroom "${cls.label}" (Year ${yearNumber}) in branch "${branch.label}", college "${college.name}".`,
    });

    await notifyPeriodChange({
      title: "Timetable updated",
      message: `Timetable for ${cls.label} (Year ${yearNumber}), ${branch.label}, ${college.name} was updated by ${actingUser.name}.`,
      actingUserId: actingUser._id,
    });

    return res.status(200).json(timetable);
  } catch (error) {
    console.error("SAVE CLASS TIMETABLE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};
// GET /api/class-timetables/class/:classId
// Query: ?branchId=&departmentId=&batchId=&sectionId=
// classSchema._id is only unique within its section, so the scoping
// params are required to avoid ambiguity across sections/branches.
export const getClassTimetableByClass = async (req, res) => {
  try {
    const { classId } = req.params;
    const { branchId, departmentId, batchId, sectionId } = req.query;

    if (!branchId || !departmentId || !batchId || !sectionId) {
      return res.status(400).json({ message: "branchId, departmentId, batchId and sectionId query params are required" });
    }

    const timetable = await ClassTimetable.findOne({ branchId, departmentId, batchId, sectionId, classId })
      // .populate("timetableHistory.slots.teacherId", "name")
      // .populate("courseId", "name degreeType");
      .populate({ path: "timetableHistory.slots.teacherId", select: "employeeId userId", populate: { path: "userId", select: "name" } })
.populate({ path: "timetableHistory.classTeacherId", select: "employeeId userId", populate: { path: "userId", select: "name" } })
.populate("courseId", "name degreeType");

    if (!timetable) return res.status(404).json({ message: "No timetable found for this class" });

    return res.status(200).json(timetable);
  } catch (error) {
    console.error("GET CLASS TIMETABLE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/class-timetables/:timetableId
export const getClassTimetableById = async (req, res) => {
  try {
    const timetable = await ClassTimetable.findById(req.params.timetableId)
      // .populate("timetableHistory.slots.teacherId", "name")
      // .populate("courseId", "name degreeType");
      .populate({ path: "timetableHistory.slots.teacherId", select: "employeeId userId", populate: { path: "userId", select: "name" } })
.populate({ path: "timetableHistory.classTeacherId", select: "employeeId userId", populate: { path: "userId", select: "name" } })
.populate("courseId", "name degreeType");
    if (!timetable) return res.status(404).json({ message: "Timetable not found" });
    return res.status(200).json(timetable);
  } catch (error) {
    console.error("GET CLASS TIMETABLE BY ID ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/class-timetables/:timetableId/semesters/:semesterEntryId
// Body: { userId }
// Removes one semesterTimetable entry (not the whole ClassTimetable doc —
// history from other semesters should survive).
export const deleteClassTimetableSemester = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const timetable = await ClassTimetable.findById(req.params.timetableId);
    if (!timetable) return res.status(404).json({ message: "Timetable not found" });

    const entry = timetable.timetableHistory.id(req.params.semesterEntryId);
    if (!entry) return res.status(404).json({ message: "Semester timetable entry not found" });

    entry.deleteOne();
    await timetable.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} deleted a semester timetable entry from classroom timetable ${timetable._id}.`,
    });

    return res.status(200).json(timetable);
  } catch (error) {
    console.error("DELETE CLASS TIMETABLE SEMESTER ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/class-timetables/class-teacher
// Body: { branchId, departmentId, batchId, sectionId, classId, semesterId, classTeacherId, userId }
// classTeacherId = null/"" clears the class teacher for that semester.
export const setClassTeacher = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const {
      collegeId, branchId, departmentId, batchId, sectionId, classId,
      courseId, yearNumber, semesterId, classTeacherId,
    } = req.body;

    if (!branchId || !departmentId || !batchId || !sectionId || !classId || !semesterId) {
      return res.status(400).json({ message: "branchId, departmentId, batchId, sectionId, classId and semesterId are required" });
    }
    const semesterDoc = await Semester.findOne({ _id: semesterId, branchId });
    if (!semesterDoc) {
      return res.status(400).json({ message: "Invalid semester for this branch." });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    let teacherDoc = null;
    if (classTeacherId) {
      teacherDoc = await Teacher.findById(classTeacherId).populate("userId", "name");
      if (!teacherDoc) return res.status(404).json({ message: "Teacher not found" });
      if (String(teacherDoc.branchId) !== String(branchId)) {
        return res.status(400).json({ message: "Teacher does not belong to this branch" });
      }

      // A teacher can be class teacher of only one class per semester
      const thisClassDoc = await ClassTimetable.findOne({ branchId, departmentId, batchId, sectionId, classId }).select("_id");
const clash = await ClassTimetable.findOne({
  ...(thisClassDoc ? { _id: { $ne: thisClassDoc._id } } : {}),
  timetableHistory: { $elemMatch: { semesterId, classTeacherId } },
});
      if (clash) {
        return res.status(409).json({ message: `${teacherDoc.userId?.name || "This teacher"} is already class teacher of another class this semester.` });
      }
    }

    let timetable = await ClassTimetable.findOne({ branchId, departmentId, batchId, sectionId, classId });
    if (!timetable) {
      if (!collegeId || !courseId || !yearNumber) {
        return res.status(400).json({ message: "collegeId, courseId and yearNumber are required to create the class record" });
      }
      timetable = new ClassTimetable({
        collegeId, branchId, departmentId, batchId, sectionId, classId,
        courseId, yearNumber, timetableHistory: [], creatorId: userId,
      });
    }

    let entry = timetable.timetableHistory.find((h) => String(h.semesterId) === String(semesterId));
    if (!entry) {
      timetable.timetableHistory.forEach((h) => { h.isActive = false; });
      timetable.timetableHistory.push({ semesterId, slots: [], isActive: true });
      entry = timetable.timetableHistory[timetable.timetableHistory.length - 1];
    }

    entry.classTeacherId = classTeacherId || null;
    await timetable.save();

    // make sure College.classes[].timetableId points at this doc
    const college = await College.findById(timetable.collegeId);
    if (college) {
      const located = locateClassInCollege(college, { branchId, departmentId, batchId, sectionId, classId });
      if (!located.error && String(located.cls.timetableId || "") !== String(timetable._id)) {
        located.cls.timetableId = timetable._id;
        college.userId = userId;
        await college.save();
      }
    }

    await notifyMasters({
      actingUser,
      message: classTeacherId
      ? `${actingUser.name} assigned ${teacherDoc?.userId?.name || "a teacher"} as class teacher.`
        : `${actingUser.name} removed the class teacher for a class.`,
    });

    const populated = await ClassTimetable.findById(timetable._id)
  .populate({ path: "timetableHistory.classTeacherId", select: "employeeId userId", populate: { path: "userId", select: "name" } });

    return res.status(200).json(populated);
  } catch (error) {
    console.error("SET CLASS TEACHER ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/class-timetables/class/:classId/class-teachers?branchId=&departmentId=&batchId=&sectionId=
// Full semester-by-semester class teacher history for one class.
export const getClassTeacherHistory = async (req, res) => {
  try {
    const { classId } = req.params;
    const { branchId, departmentId, batchId, sectionId } = req.query;
    if (!branchId || !departmentId || !batchId || !sectionId) {
      return res.status(400).json({ message: "branchId, departmentId, batchId and sectionId are required" });
    }

    const timetable = await ClassTimetable.findOne({ branchId, departmentId, batchId, sectionId, classId })
      .populate({ path: "timetableHistory.classTeacherId", select: "employeeId userId", populate: { path: "userId", select: "name" } });

    const history = (timetable?.timetableHistory || []).map((h) => ({
      semesterId: h.semesterId,
      isActive: h.isActive,
      classTeacherId: h.classTeacherId?._id || null,
      classTeacherName: h.classTeacherId?.userId?.name || null,
      employeeId: h.classTeacherId?.employeeId || null,
    }));

    return res.status(200).json({ history });
  } catch (error) {
    console.error("GET CLASS TEACHER HISTORY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};