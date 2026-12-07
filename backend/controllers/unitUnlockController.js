import mongoose from "mongoose";
import UnitUnlock from "../models/unitUnlockModel.js";
import StudentSubjectProgress from "../models/studentProgressModel.js";
import Student from "../models/studentModel.js";
import Course from "../models/courseModel.js";
import User from "../models/userModel.js";
import SecurityAlert from "../models/securityAlertModel.js";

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

function locateSubjectAndUnit(course, yearNumber, semesterNumber, subjectId, unitId) {
  const year = course.years.find((y) => y.label === `Year ${yearNumber}`) || course.years[yearNumber - 1];
  if (!year) return {};
  const semester = year.semesters[semesterNumber - 1];
  if (!semester) return { year };
  const subject = semester.subjects.id(subjectId);
  if (!subject) return { year, semester };
  const unitIndex = subject.units.findIndex((u) => u._id.toString() === unitId);
  const unit = unitIndex >= 0 ? subject.units[unitIndex] : null;
  return { year, semester, subject, unit, unitOrder: unitIndex >= 0 ? unitIndex + 1 : null };
}

// Ensures a StudentSubjectProgress doc exists for a student+subject, seeded
// with one entry per unit in course order. unitOrder 1 is unlocked
// immediately once the teacher starts it; later units stay locked until
// the previous one is completed.
async function ensureProgressDoc(student, course, yearNumber, semesterNumber, subject) {
  let progress = await StudentSubjectProgress.findOne({ studentId: student._id, subjectId: subject._id });
  if (progress) return progress;

  progress = await StudentSubjectProgress.create({
    studentId: student._id,
    courseId: course._id,
    yearNumber,
    semesterNumber,
    subjectId: subject._id,
    units: subject.units.map((u, idx) => ({
      unitId: u._id,
      unitOrder: idx + 1,
      unlocked: false,
      completed: false,
    })),
  });
  return progress;
}

// POST /api/unit-unlocks
// Body: { collegeId, branchId, departmentId, batchId, sectionId, courseId,
//         yearNumber, semesterNumber, subjectId, unitId, userId }
// Teacher starts a unit for an entire section. Fans the unlock out to
// every currently-enrolled student in that section (unit 1 unlocks
// outright; later units only unlock for students who already completed
// the previous one).
export const startUnitForSection = async (req, res) => {
  try {
    const actingUserId = requireUser(req, res);
    if (!actingUserId) return;

    const { collegeId, branchId, departmentId, batchId, sectionId, courseId, yearNumber, semesterNumber, subjectId, unitId } = req.body;
    if (!sectionId || !subjectId || !unitId) {
      return res.status(400).json({ message: "sectionId, subjectId and unitId are required" });
    }

    const actingUser = await loadActingUser(actingUserId, res);
    if (!actingUser) return;

    const course = await Course.findById(courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    const { subject, unit, unitOrder } = locateSubjectAndUnit(course, yearNumber, semesterNumber, subjectId, unitId);
    if (!subject) return res.status(404).json({ message: "Subject not found" });
    if (!unit) return res.status(404).json({ message: "Unit not found" });

    let unlock = await UnitUnlock.findOne({ sectionId, subjectId, unitId });
    if (unlock) {
      if (unlock.status === "Active") return res.status(409).json({ message: "This unit is already started for this section" });
      unlock.status = "Active";
      unlock.startedBy = actingUserId;
      unlock.startedAt = new Date();
      await unlock.save();
    } else {
      unlock = await UnitUnlock.create({
        collegeId,
        branchId,
        departmentId,
        batchId,
        sectionId,
        courseId,
        subjectId,
        unitId,
        unitOrder,
        startedBy: actingUserId,
      });
    }

    // Fan out to every student currently in the section.
    const students = await Student.find({ sectionId, status: "Active" });
    let unlockedCount = 0;

    for (const student of students) {
      const progress = await ensureProgressDoc(student, course, yearNumber, semesterNumber, subject);
      const unitProgress = progress.units.find((u) => u.unitId.toString() === unitId);
      if (!unitProgress) continue;

      const prevUnit = unitOrder > 1 ? progress.units.find((u) => u.unitOrder === unitOrder - 1) : null;
      const eligibleBySequence = unitOrder === 1 || prevUnit?.completed;

      if (eligibleBySequence && !unitProgress.unlocked) {
        unitProgress.unlocked = true;
        await progress.save();
        unlockedCount += 1;
      }
    }

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} started "${unit.name}" (Unit ${unitOrder}) of ${subject.name} for a section — unlocked for ${unlockedCount} of ${students.length} student(s).`,
    });

    return res.status(201).json({ unlock, studentsInSection: students.length, unlockedNow: unlockedCount });
  } catch (error) {
    console.error("START UNIT FOR SECTION ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/unit-unlocks?sectionId=&subjectId=
export const getUnitUnlocks = async (req, res) => {
  try {
    const filter = {};
    if (req.query.sectionId) filter.sectionId = req.query.sectionId;
    if (req.query.subjectId) filter.subjectId = req.query.subjectId;
    if (req.query.unitId) filter.unitId = req.query.unitId;

    const unlocks = await UnitUnlock.find(filter).sort({ unitOrder: 1 });
    return res.status(200).json(unlocks);
  } catch (error) {
    console.error("GET UNIT UNLOCKS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/unit-unlocks/:unlockId/close
// Body: { userId } — closes a unit (e.g. teacher wants to stop new access,
// students already unlocked keep their progress, just no NEW student can
// start it while closed).
export const closeUnitUnlock = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const unlock = await UnitUnlock.findById(req.params.unlockId);
    if (!unlock) return res.status(404).json({ message: "Unlock record not found" });

    unlock.status = "Closed";
    await unlock.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} closed a unit unlock (unit ${unlock.unitOrder}) for a section.`,
    });

    return res.status(200).json(unlock);
  } catch (error) {
    console.error("CLOSE UNIT UNLOCK ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};


// GET /api/unit-unlocks/status
// Query: { collegeId, branchId, departmentId, batchId, sectionId, courseId, yearNumber, semesterNumber }
// Returns, for every subject in that semester's curriculum, which units
// are currently unlocked for this section — the master/teacher's dashboard view.
export const getUnlockStatus = async (req, res) => {
  try {
    const { collegeId, branchId, departmentId, batchId, sectionId, courseId, yearNumber, semesterNumber } = req.query;
    if (!courseId || !yearNumber || !semesterNumber || !sectionId) {
      return res.status(400).json({ message: "courseId, yearNumber, semesterNumber and sectionId are required" });
    }
    if (!mongoose.Types.ObjectId.isValid(courseId)) {
      return res.status(400).json({ message: "Invalid courseId" });
    }
    const course = await Course.findById(courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    const year = course.years.find((y) => y.label === `Year ${yearNumber}`) || course.years[yearNumber - 1];
    const semester = year?.semesters?.[semesterNumber - 1];
    if (!semester) return res.status(404).json({ message: "Semester not found in curriculum" });

    const unlocks = await UnitUnlock.find({ sectionId, status: "Active" });
    const unlockedUnitIds = new Set(unlocks.map((u) => String(u.unitId)));

    const subjects = (semester.subjects || []).map((subj) => ({
      subjectId: subj._id,
      code: subj.code,
      name: subj.name,
      units: (subj.units || []).map((u, idx) => ({
        unitId: u._id,
        name: u.name,
        order: idx + 1,
        unlocked: unlockedUnitIds.has(String(u._id)),
      })),
    }));

    return res.status(200).json({ subjects });
  } catch (error) {
    console.error("GET UNLOCK STATUS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// Shared helper: unlock one unit for a section, and ensure every student
// in that section has a StudentSubjectProgress doc reflecting it.
async function unlockUnitForSection({ collegeId, branchId, departmentId, batchId, sectionId, courseId, subjectId, unitId, unitOrder, userId, subject }) {
  await UnitUnlock.findOneAndUpdate(
    { sectionId, subjectId, unitId },
    {
      $setOnInsert: {
        collegeId, branchId, departmentId, batchId, sectionId, courseId, subjectId, unitId, unitOrder,
        startedBy: userId, startedAt: new Date(),
      },
      $set: { status: "Active" },
    },
    { upsert: true, new: true }
  );

  // Ensure every currently-enrolled student in this section has a progress
  // doc for this subject, seeded with ONE entry per unit in the subject
  // (matching ensureProgressDoc's behavior) — not just the unit being
  // unlocked. Otherwise later units never get a row to unlock into.
  const students = await Student.find({ sectionId, status: "Active" }).select("_id currentYearNumber currentSemesterNumber");

  for (const student of students) {
    let progress = await StudentSubjectProgress.findOne({ studentId: student._id, subjectId });
    if (!progress) {
      progress = new StudentSubjectProgress({
        studentId: student._id,
        courseId,
        yearNumber: student.currentYearNumber,
        semesterNumber: student.currentSemesterNumber,
        subjectId,
        units: (subject?.units || []).map((u, idx) => ({
          unitId: u._id,
          unitOrder: idx + 1,
          unlocked: false,
          completed: false,
        })),
      });
    }
    let unitEntry = progress.units.find((u) => String(u.unitId) === String(unitId));
    if (!unitEntry) {
      // Subject had no units resolved (subject param missing) — fall back
      // to pushing just this one so the unlock still isn't silently lost.
      progress.units.push({ unitId, unitOrder, unlocked: true });
    } else {
      unitEntry.unlocked = true;
    }
    await progress.save();
  }
}

// POST /api/unit-unlocks/unlock-subject
// Body: { collegeId, branchId, departmentId, batchId, sectionId, courseId,
//         subjectId, unitId, unitOrder, userId }
// Unlocks ONE unit of ONE subject for the whole section.
export const unlockSubjectUnit = async (req, res) => {
  try {
    const { collegeId, branchId, departmentId, batchId, sectionId, courseId, subjectId, unitId, unitOrder } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!sectionId || !courseId || !subjectId || !unitId || !unitOrder) {
      return res.status(400).json({ message: "sectionId, courseId, subjectId, unitId and unitOrder are required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const course = await Course.findById(courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });
    const subject = course.years.flatMap((y) => y.semesters).flatMap((s) => s.subjects).find((s) => String(s._id) === String(subjectId));

    await unlockUnitForSection({ collegeId, branchId, departmentId, batchId, sectionId, courseId, subjectId, unitId, unitOrder, userId, subject });

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} unlocked Unit ${unitOrder} of "${subject?.name || "a subject"}" for a section.`,
    });

    return res.status(200).json({ message: "Unit unlocked for this subject." });
  } catch (error) {
    console.error("UNLOCK SUBJECT UNIT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/unit-unlocks/unlock-semester
// Body: { collegeId, branchId, departmentId, batchId, sectionId, courseId,
//         yearNumber, semesterNumber, unitOrder, userId }
// Unlocks the SAME unit position (default: Unit 1) across EVERY subject
// in that semester's curriculum, for the whole section.
export const unlockSemesterUnit = async (req, res) => {
  try {
    const { collegeId, branchId, departmentId, batchId, sectionId, courseId, yearNumber, semesterNumber, unitOrder } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!sectionId || !courseId || !yearNumber || !semesterNumber) {
      return res.status(400).json({ message: "sectionId, courseId, yearNumber and semesterNumber are required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const targetOrder = unitOrder || 1;

    const course = await Course.findById(courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });
    const year = course.years.find((y) => y.label === `Year ${yearNumber}`) || course.years[yearNumber - 1];
    const semester = year?.semesters?.[semesterNumber - 1];
    if (!semester) return res.status(404).json({ message: "Semester not found in curriculum" });

    let unlockedCount = 0;
    for (const subj of semester.subjects || []) {
      const unit = (subj.units || [])[targetOrder - 1];
      if (!unit) continue; // this subject doesn't have that many units — skip
      await unlockUnitForSection({
        collegeId, branchId, departmentId, batchId, sectionId,
        courseId, subjectId: subj._id, unitId: unit._id, unitOrder: targetOrder, userId, subject: subj,
      });
      unlockedCount++;
    }

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} unlocked Unit ${targetOrder} for ${unlockedCount} subject(s) (Semester ${semesterNumber}) — whole section.`,
    });

    return res.status(200).json({ message: `Unit ${targetOrder} unlocked for ${unlockedCount} subject(s).` });
  } catch (error) {
    console.error("UNLOCK SEMESTER UNIT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};