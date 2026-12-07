import mongoose from "mongoose";
import StudentSubjectProgress from "../models/studentProgressModel.js";
import Assessment from "../models/assessmentModel.js";
import AssessmentOverride from "../models/assessmentOverrideModel.js";
import Student from "../models/studentModel.js";
import Course from "../models/courseModel.js";
import College from "../models/collegeModel.js";
import Teacher from "../models/teacherModel.js";
import ClassTimetable from "../models/classTimetableModel.js";
import User from "../models/userModel.js";
import { actingRole } from "../utils/userRoles.js";
import { notifyAttemptEvent } from "../utils/learningNotify.js";
import { notifyUser } from "../utils/notify.js";
import SecurityAlert from "../models/securityAlertModel.js";
import { scoreWrittenAnswer } from "../utils/scoreWrittenAnswer.js";
import { scoreWrittenAnswersWithLLM } from "../utils/scoreWithLLM.js";
import { generateCertificatePdf } from "../utils/generateCertificate.js";
import { syncFinalPool, drawFinalForStudent } from "../utils/finalAssessment.js";

// The student UI reuses the unit assessment screens for the final test by
// passing the literal "final" where a unitId normally goes.
const FINAL_KEY = "final";
// Finds an attempt (and the container that holds it) for a unit id or "final".
function locateAttempt(progress, unitId, attemptId) {
  if (unitId === FINAL_KEY) {
    const attempt = progress.finalAssessment.attempts.id(attemptId);
    return { attempt, isFinal: true, unitProgress: null };
  }
  const unitProgress = progress.units.find((u) => String(u.unitId) === unitId);
  return { attempt: unitProgress?.attempts.id(attemptId) || null, isFinal: false, unitProgress };
}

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

/* ------------------------------------------------------------------ */
/* Scope-priority override resolution                                  */
/* ------------------------------------------------------------------ */
// Priority (most specific wins):
//   1. collegeId + batchId + departmentId  ("One college's batch")
//   2. batchId + departmentId              ("This batch, every college")
//   3. departmentId only                   ("Whole department, every batch")
// Returns { override: doc | null }.
async function resolveOverride(assessmentId, { collegeId, departmentId, batchId, courseId }) {
  const candidates = await AssessmentOverride.find({ assessmentId });
  if (candidates.length === 0) return null;

  const tier1 = candidates.find(
    (o) => o.collegeId && String(o.collegeId) === String(collegeId) &&
      o.batchId && String(o.batchId) === String(batchId) &&
      o.departmentId && String(o.departmentId) === String(departmentId)
  );
  if (tier1) return tier1;

  const tier2 = candidates.find(
    (o) => !o.collegeId &&
      o.batchId && String(o.batchId) === String(batchId) &&
      o.departmentId && String(o.departmentId) === String(departmentId)
  );
  if (tier2) return tier2;

  const tier3 = candidates.find(
    (o) => !o.collegeId && !o.batchId &&
      o.departmentId && String(o.departmentId) === String(departmentId)
  );
  if (tier3) return tier3;

  // Tier 4: course-wide override — every college, every batch, whole course
  const tier4 = candidates.find(
    (o) => !o.collegeId && !o.departmentId && !o.batchId &&
      o.courseId && String(o.courseId) === String(courseId)
  );
  if (tier4) return tier4;

  return null;
}

// Merges base Assessment config with an override's non-null fields.
// Override wins field-by-field; anything null/undefined on the override
// falls back to the base assessment's value.
function resolveConfig(assessment, override) {
  return {
    questionType: override?.questionType ?? null, // null = no forced type, use each question's own type
    marksBreakdown: override?.marksBreakdown?.length ? override.marksBreakdown : assessment.marksBreakdown,
    passPercentage: override?.passPercentage ?? assessment.passPercentage,
    passMarks: override?.passMarks ?? assessment.passMarks,
    timeLimitMinutes: override?.timeLimitMinutes ?? assessment.timeLimitMinutes,
    maxAttempts: override?.maxAttempts ?? assessment.maxAttempts,
  };
}

/* ------------------------------------------------------------------ */
/* Question drawing                                                    */
/* ------------------------------------------------------------------ */
function shuffle(arr) {
  const a = [...arr];
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a;
}

// Draws questions per marksBreakdown tier from the assessment's question
// bank, grouped by each question's own `marks` value. Throws a descriptive
// error if a tier can't be satisfied (not enough questions at that mark value).
function drawQuestions(assessment, marksBreakdown) {
  const bank = (assessment.questions || []).filter((q) => !q.retired); // never serve retired questions
  if (!marksBreakdown || marksBreakdown.length === 0) {
    // No tiers configured — use the entire bank, shuffled.
    return shuffle(bank);
  }

  const byMarks = new Map(); // marks value -> [questions]
  for (const q of bank) {
    if (!byMarks.has(q.marks)) byMarks.set(q.marks, []);
    byMarks.get(q.marks).push(q);
  }

  const drawn = [];
  for (const tier of marksBreakdown) {
    const pool = byMarks.get(tier.marks) || [];
    if (pool.length < tier.count) {
      const err = new Error(
        `Question bank has only ${pool.length} question(s) worth ${tier.marks} marks, but ${tier.count} are required.`
      );
      err.statusCode = 409;
      throw err;
    }
    drawn.push(...shuffle(pool).slice(0, tier.count));
  }

  return shuffle(drawn); // shuffle tiers together so mark-value isn't a visible pattern
}

// Written/OpenBook now get a real keyword-overlap provisional score
// instead of a flat 0. FillInTheBlank keeps its exact/case-insensitive
// match logic unchanged.
function provisionalScoreWritten(question, writtenAnswer) {
  const answer = (writtenAnswer || "").trim();

  if (question.type === "FillInTheBlank") {
    const expected = (question.correctAnswerText || "").trim();
    const a = question.caseSensitive ? answer : answer.toLowerCase();
    const b = question.caseSensitive ? expected : expected.toLowerCase();
    const isCorrect = expected.length > 0 && a === b;
    return { isCorrect, marksAwarded: isCorrect ? question.marks : 0 };
  }

  // Written / OpenBook: keyword/coverage-based provisional score against
  // question.generatedAnswer. Still always PendingApproval — this just
  // gives the teacher a pre-filled suggested mark instead of a blank one.
  const scored = scoreWrittenAnswer(question, answer);
  return {
    isCorrect: scored.isLikelyCorrect,
    marksAwarded: scored.marksAwarded,
    confidence: scored.confidence,
    coverage: scored.coverage,
    autoApproved: scored.autoApproved,
  };
}

const AUTO_SCORED_TYPES = ["MCQ", "MultiSelect", "TrueFalse"];
const WRITTEN_TYPES = ["FillInTheBlank", "Written", "OpenBook"];

// Builds graded answer rows for a freshly-submitted attempt, auto-scoring
// what can be auto-scored and provisionally scoring the rest.
async function gradeSubmission(drawnQuestions, submittedAnswers) {
  let totalMarks = 0;
  let earnedMarks = 0;
  let hasPendingApproval = false;
  const gradedAnswers = [];

  const autoRows = [];
  const writtenLikeQuestions = [];

  for (const question of drawnQuestions) {
    totalMarks += question.marks;
    const submitted = submittedAnswers.find((a) => a.questionId === question._id.toString());

    if (AUTO_SCORED_TYPES.includes(question.type)) {
      const correctOptionIds = question.options.filter((o) => o.isCorrect).map((o) => o._id.toString());
      const selectedOptionIds = submitted?.selectedOptionIds || [];
      const isCorrect =
        selectedOptionIds.length === correctOptionIds.length &&
        correctOptionIds.every((id) => selectedOptionIds.includes(id));
      const marksAwarded = isCorrect ? question.marks : 0;
      earnedMarks += marksAwarded;

      autoRows.push({
        questionId: question._id, selectedOptionIds, writtenAnswer: null,
        isCorrect, marksAwarded, autoScored: true, isApproved: null, topic: question.topic,
      });
    } else if (question.type === "FillInTheBlank") {
      const writtenAnswer = submitted?.writtenAnswer || "";
      const expected = (question.correctAnswerText || "").trim();
      const a = question.caseSensitive ? writtenAnswer.trim() : writtenAnswer.trim().toLowerCase();
      const b = question.caseSensitive ? expected : expected.toLowerCase();
      const isCorrect = expected.length > 0 && a === b;
      const marksAwarded = isCorrect ? question.marks : 0;
      earnedMarks += marksAwarded;

      autoRows.push({
        questionId: question._id, selectedOptionIds: [], writtenAnswer,
        isCorrect, marksAwarded, autoScored: true, isApproved: true, topic: question.topic,
      });
    } else {
      // Written / OpenBook — defer to LLM batch call below
      writtenLikeQuestions.push({ question, submitted });
    }
  }

  let llmResults = [];
  if (writtenLikeQuestions.length > 0) {
    hasPendingApproval = true;
    llmResults = await scoreWrittenAnswersWithLLM(
      writtenLikeQuestions.map(({ question, submitted }) => ({
        questionId: question._id.toString(),
        prompt: question.prompt,
        marks: question.marks,
        modelAnswer: question.generatedAnswer,
        studentAnswer: submitted?.writtenAnswer || "",
      }))
    );
  }

  for (const { question, submitted } of writtenLikeQuestions) {
    const writtenAnswer = submitted?.writtenAnswer || "";
    const llm = llmResults.find((r) => r.questionId === question._id.toString());
    const marksAwarded = llm?.marksAwarded ?? 0; // provisional — teacher still finalizes
    // NOT added to earnedMarks yet — stays null/provisional like before

    autoRows.push({
      questionId: question._id,
      selectedOptionIds: [],
      writtenAnswer,
      isCorrect: llm?.marksAwarded != null ? llm.marksAwarded >= question.marks * 0.5 : null,
      marksAwarded,
      autoScored: true,
      isApproved: false,
      topic: question.topic,
      autoScoreConfidence: llm?.confidence ?? null,
      reviewNote: llm?.reasoning ? `AI suggestion: ${llm.reasoning}` : null,
    });
  }

  // preserve original question order in output
  const gradedAnswersOrdered = drawnQuestions.map((q) => autoRows.find((r) => String(r.questionId) === String(q._id)));

  return { totalMarks, earnedMarks, gradedAnswers: gradedAnswersOrdered, hasPendingApproval };
}

function computePassed(earnedMarks, totalMarks, config) {
  if (config.passMarks != null) return earnedMarks >= config.passMarks;
  if (config.passPercentage != null && totalMarks > 0) {
    return Math.round((earnedMarks / totalMarks) * 100) >= config.passPercentage;
  }
  return false;
}

const normName = (s) => (s || "").toString().trim().toLowerCase().replace(/\s+/g, " ");

// True if at least one timetable slot of the student's class has this subject
// AND a teacher assigned to it (active semester entry only).
async function isSubjectAssignedToTeacher(student, subjectId, subjectName) {
  const college = await College.findById(student.collegeId);
  const section = college?.branches?.id(student.branchId)
    ?.departments?.id(student.departmentId)
    ?.batches?.id(student.batchId)
    ?.sections?.id(student.sectionId);
  if (!section) return false;

  const classIds = section.classes
    .filter(
      (c) =>
        c.yearNumber === student.currentYearNumber &&
        c.semesterNumber === student.currentSemesterNumber &&
        c.status === "Active"
    )
    .map((c) => c._id);
  if (classIds.length === 0) return false;

  const timetables = await ClassTimetable.find({
    branchId: student.branchId,
    departmentId: student.departmentId,
    batchId: student.batchId,
    sectionId: student.sectionId,
    classId: { $in: classIds },
  });

  return timetables.some((tt) =>
    tt.timetableHistory.some(
      (h) =>
        h.isActive &&
        h.slots.some(
          (s) =>
            s.teacherId &&
            ((s.subjectId && String(s.subjectId) === String(subjectId)) ||
              (s.subject && normName(s.subject) === normName(subjectName)))
        )
    )
  );
}

// User ids of the teachers who take this subject for the student's class.
export async function getSubjectTeacherUserIds(student, subjectId, subjectName) {
  const college = await College.findById(student.collegeId);
  const section = college?.branches?.id(student.branchId)
    ?.departments?.id(student.departmentId)
    ?.batches?.id(student.batchId)
    ?.sections?.id(student.sectionId);
  if (!section) return [];

  const classIds = section.classes
    .filter((c) => c.yearNumber === student.currentYearNumber && c.semesterNumber === student.currentSemesterNumber && c.status === "Active")
    .map((c) => c._id);
  if (classIds.length === 0) return [];

  const timetables = await ClassTimetable.find({
    branchId: student.branchId, departmentId: student.departmentId,
    batchId: student.batchId, sectionId: student.sectionId,
    classId: { $in: classIds },
  });

  const teacherIds = new Set();
  timetables.forEach((tt) =>
    tt.timetableHistory.forEach((h) => {
      if (!h.isActive) return;
      h.slots.forEach((s) => {
        if (
          s.teacherId &&
          ((s.subjectId && String(s.subjectId) === String(subjectId)) ||
            (s.subject && normName(s.subject) === normName(subjectName)))
        ) teacherIds.add(String(s.teacherId));
      });
    })
  );
  if (teacherIds.size === 0) return [];

  const teachers = await Teacher.find({ _id: { $in: [...teacherIds] } }).select("userId");
  return teachers.map((t) => String(t.userId));
}

// event: "completed" | "timeup" | "malpractice" | "idle"
async function notifyTeachersOfAttempt({ student, studentName, subjectId, unitId, attemptNumber, event }) {
  try {
    const course = await Course.findOne({ "years.semesters.subjects._id": subjectId });
    const subject = course?.years.flatMap((y) => y.semesters).flatMap((s) => s.subjects)
      .find((s) => String(s._id) === String(subjectId));
    const unitName = unitId === FINAL_KEY ? "final" : subject?.units?.id(unitId)?.name || "a unit";

    const userIds = await getSubjectTeacherUserIds(student, subjectId, subject?.name);
    if (userIds.length === 0) return;

    const what = {
      completed: "completed",
      timeup: "was auto-submitted (time limit reached) on",
      malpractice: "was removed from (repeated integrity violations) during",
      idle: "was auto-submitted (inactivity) from",
    }[event] || "completed";

    const message = `${studentName} (Roll ${student.roll}) ${what} the ${subject?.name || "subject"} — ${unitName} assessment (attempt #${attemptNumber}).${event === "completed" || event === "timeup" ? " Written answers may need your review." : " Please review."}`;

    await SecurityAlert.insertMany(
      userIds.map((uid) => ({
        role: "teacher", userId: uid, name: studentName, message, notifiedRoles: [uid],
      }))
    );
    // insertMany skips the save hook that mirrors alerts to the Notification feed + push, so send that here.
    await Promise.all(
      userIds.map((uid) =>
        notifyUser(uid, { type: "assessment_update", title: "Assessment attempt", message, refType: "assessment", refId: student._id })
      )
    );
  } catch (err) {
    console.error("NOTIFY TEACHERS ERROR:", err); // never fail the student's submit because of this
  }
}

// Shared builder: resolves everything needed and returns the raw PDF buffer,
// or { error: { status, message } } if it can't be built (not found / not passed).
// Used by both the full-certificate route and the thumbnail route so the
// lookup logic (student/progress/attempt/assessment/course/college/signatory)
// lives in exactly one place.
async function buildUnitCertificateBuffer({ studentId, subjectId, unitId, attemptId }) {
  const student = await Student.findById(studentId).populate("userId", "name");
  if (!student) return { error: { status: 404, message: "Student not found" } };

  const progress = await StudentSubjectProgress.findOne({ studentId, subjectId });
  if (!progress) return { error: { status: 404, message: "No progress record for this student/subject" } };

  const loc = locateAttempt(progress, unitId, attemptId);
  if (!loc.isFinal && !loc.unitProgress) return { error: { status: 404, message: "Unit not found in progress record" } };

  const attempt = loc.attempt;
if (!attempt) return { error: { status: 404, message: "Attempt not found" } };
if (attempt.status === "PendingApproval") {
  return { error: { status: 403, message: "This attempt is awaiting teacher review." } };
}

  const assessment = await Assessment.findById(attempt.assessmentId);
  if (!assessment) return { error: { status: 404, message: "Assessment not found" } };

  const totalMarks = attempt.totalMarks ?? 0;
  const earnedMarks =
    attempt.earnedMarks != null
      ? attempt.earnedMarks
      : attempt.answers.reduce((sum, a) => sum + (a.marksAwarded || 0), 0);
  const scorePercentage =
    attempt.scorePercentage != null
      ? attempt.scorePercentage
      : totalMarks > 0
      ? Math.round((earnedMarks / totalMarks) * 100) : 0;

  const passThreshold = attempt.resolvedConfig?.passMarks != null
    ? Math.round((attempt.resolvedConfig.passMarks / totalMarks) * 100)
    : attempt.resolvedConfig?.passPercentage ?? 80;

  const hasPassed = attempt.passed === true || scorePercentage >= passThreshold;
  if (!hasPassed) {
    return { error: { status: 403, message: "This attempt has not met the pass mark yet. A certificate is only available for passing attempts." } };
  }

  const course = await Course.findById(assessment.courseId);
  let subjectDoc = null;
  let unitDoc = null;
  if (course) {
    const year = course.years.find((y) => y.label === `Year ${assessment.yearNumber}`) || course.years[assessment.yearNumber - 1];
    const semester = year?.semesters?.[assessment.semesterNumber - 1]; 
    subjectDoc = semester?.subjects?.id(subjectId) || null;
    unitDoc = unitId && unitId !== FINAL_KEY ? subjectDoc?.units?.id(unitId) : null;
  }

  const college = student.collegeId ? await College.findById(student.collegeId).select("name") : null;
  const signatory = assessment.userId ? await User.findById(assessment.userId).select("name") : null;

  const pdfBuffer = await generateCertificatePdf({
    studentName: student.userId?.name || "Student",
    roll: student.roll || "—",
    collegeName: college?.name || "R06 Aerotech",
    courseName: course ? `${course.degreeType} - ${course.name}` : "—",
    subjectCode: subjectDoc?.code || null,
    subjectName: subjectDoc?.name || assessment.title,
    unitName: unitDoc?.name || null,
    yearNumber: assessment.yearNumber,
    semesterNumber: assessment.semesterNumber,
    batchLabel: student.batchId ? undefined : null,
    scorePercentage,
    attemptNumber: attempt.attemptNumber,
    dateIssued: attempt.submittedAt || new Date(),
    signatoryName: signatory?.name || null,
    signatoryTitle: "Course Instructor",
  });

  return { pdfBuffer, roll: student.roll };
}

/* ------------------------------------------------------------------ */
/* Existing read endpoints (unchanged)                                 */
/* ------------------------------------------------------------------ */

// GET /api/student-progress/:studentId/subjects/:subjectId
export const getSubjectProgress = async (req, res) => {
  try {
    const progress = await StudentSubjectProgress.findOne({
      studentId: req.params.studentId,
      subjectId: req.params.subjectId,
    });
    if (!progress) return res.status(404).json({ message: "No progress record found for this subject yet" });
    return res.status(200).json(progress);
  } catch (error) {
    console.error("GET SUBJECT PROGRESS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/student-progress/:studentId
export const getStudentProgressAll = async (req, res) => {
  try {
    const progress = await StudentSubjectProgress.find({ studentId: req.params.studentId }).sort({ createdAt: -1 });
    return res.status(200).json(progress);
  } catch (error) {
    console.error("GET STUDENT PROGRESS ALL ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/student-progress?subjectId=&unitId=  (teacher/director/master monitoring view)
export const getProgressForMonitoring = async (req, res) => {
  try {
    const { subjectId, unitId } = req.query;
    if (!subjectId) return res.status(400).json({ message: "subjectId is required" });

    const records = await StudentSubjectProgress.find({ subjectId }).populate({
      path: "studentId",
      select: "roll userId",
      populate: { path: "userId", select: "name" },
    });

    const shaped = records.map((r) => {
      const unit = unitId ? r.units.find((u) => u.unitId.toString() === unitId) : null;
      return {
        studentId: r.studentId?._id,
        studentName: r.studentId?.userId?.name,
        roll: r.studentId?.roll,
        completionPercentage: r.completionPercentage,
        ...(unitId
          ? {
              unit: unit
                ? {
                    unlocked: unit.unlocked,
                    completed: unit.completed,
                    bestScorePercentage: unit.bestScorePercentage,
                    attemptCount: unit.attempts.length,
                  }
                : null,
            }
          : { units: r.units.map((u) => ({ unitOrder: u.unitOrder, completed: u.completed, bestScorePercentage: u.bestScorePercentage, attemptCount: u.attempts.length })) }),
      };
    });

    return res.status(200).json(shaped);
  } catch (error) {
    console.error("GET PROGRESS FOR MONITORING ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/student-progress/:studentId/subjects/:subjectId/weak-topics
export const getWeakTopics = async (req, res) => {
  try {
    const progress = await StudentSubjectProgress.findOne({
      studentId: req.params.studentId,
      subjectId: req.params.subjectId,
    });
    if (!progress) return res.status(404).json({ message: "No progress record found for this subject yet" });

    const tally = {};
    const allAttempts = [...progress.units.flatMap((u) => u.attempts), ...progress.finalAssessment.attempts];

    for (const attempt of allAttempts) {
      for (const answer of attempt.answers) {
        const topic = answer.topic || "Untagged";
        tally[topic] = tally[topic] || { wrong: 0, total: 0 };
        tally[topic].total += 1;
        if (answer.isCorrect === false) tally[topic].wrong += 1;
      }
    }

    const weakTopics = Object.entries(tally)
      .map(([topic, { wrong, total }]) => ({ topic, wrong, total, errorRate: Math.round((wrong / total) * 100) }))
      .sort((a, b) => b.errorRate - a.errorRate);

    return res.status(200).json(weakTopics);
  } catch (error) {
    console.error("GET WEAK TOPICS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* ------------------------------------------------------------------ */
/* Attempt lifecycle: check → start → submit                          */
/* ------------------------------------------------------------------ */

// GET /api/student-progress/:studentId/subjects/:subjectId/units/:unitId/assessment-check
// Query: collegeId, departmentId, batchId  (scope for override resolution)
// Returns whether the "Attempt Assessment" button should be enabled at all.
// Per spec: gated purely on unit.questionBank having at least one file —
// NOT on Assessment.questions existing. Frontend still needs the resolved
// assessmentId to start an attempt, so it's returned when available.
export const checkAssessmentAvailability = async (req, res) => {
  try {
    const { subjectId, unitId } = req.params;
    const { collegeId, departmentId, batchId, courseId } = req.query;

    const course = await Course.findOne({ "years.semesters.subjects._id": subjectId });
    if (!course) return res.status(404).json({ message: "Subject not found" });

    const subject = course.years.flatMap((y) => y.semesters).flatMap((s) => s.subjects).find((s) => s._id.toString() === subjectId);
    if (!subject) return res.status(404).json({ message: "Subject not found" });

    const unit = subject.units.id(unitId);
    if (!unit) return res.status(404).json({ message: "Unit not found" });

    const student = await Student.findById(req.params.studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const teacherAssigned = await isSubjectAssignedToTeacher(student, subjectId, subject.name);
    if (!teacherAssigned) {
      return res.status(200).json({
        available: false,
        code: "NO_TEACHER",
        reason:
          "No teacher is assigned to this subject for your class yet. Please ask your class teacher or admin to assign a teacher for this subject in the class timetable.",
      });
    }

    const hasQuestionBank = (unit.questionBank || []).length > 0;
    if (!hasQuestionBank) {
      return res.status(200).json({ available: false, reason: "No question bank added for this unit yet. Ask your instructor to add one." });
    }

    const assessment = await Assessment.findOne({ subjectId, unitId, type: "Unit", status: "Published" });
    if (!assessment) {
      return res.status(200).json({ available: false, reason: "No assessment has been configured for this unit yet. Ask an admin to set one up." });
    }

    const override = await resolveOverride(assessment._id, { collegeId, departmentId, batchId, courseId });
    const config = resolveConfig(assessment, override);

    if (!config.marksBreakdown?.length && assessment.questions.length === 0) {
      return res.status(200).json({ available: false, reason: "This assessment has no questions configured yet. Ask an admin to add questions." });
    }

    return res.status(200).json({
      available: true,
      assessmentId: assessment._id,
      timeLimitMinutes: config.timeLimitMinutes,
      passPercentage: config.passPercentage,
      maxAttempts: config.maxAttempts,
    });
  } catch (error) {
    console.error("CHECK ASSESSMENT AVAILABILITY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/student-progress/:studentId/subjects/:subjectId/units/:unitId/attempts/start
// Body: { assessmentId, collegeId, departmentId, batchId, userId }
// Resolves scope override, draws/shuffles the paper, creates an InProgress
// attempt row (so the server has a startedAt/deadlineAt to enforce later),
// and returns ONLY the question prompts/options (no isCorrect / correctAnswerText)
// to the student.
export const startUnitAttempt = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const { studentId, subjectId, unitId } = req.params;
    const { assessmentId, collegeId, departmentId, batchId, courseId } = req.body;
    if (!assessmentId) return res.status(400).json({ message: "assessmentId is required" });

    const student = await Student.findById(studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const assessment = await Assessment.findById(assessmentId);
    if (!assessment) return res.status(404).json({ message: "Assessment not found" });
    if (assessment.status !== "Published") return res.status(409).json({ message: "This assessment is not published yet" });
    if (assessment.type !== "Unit" || String(assessment.unitId) !== unitId) {
      return res.status(400).json({ message: "assessmentId does not match this unit" });
    }
    const courseForSubject = await Course.findOne({ "years.semesters.subjects._id": subjectId });
    const subjectForCheck = courseForSubject?.years
      .flatMap((y) => y.semesters)
      .flatMap((s) => s.subjects)
      .find((s) => s._id.toString() === subjectId);
    if (!(await isSubjectAssignedToTeacher(student, subjectId, subjectForCheck?.name))) {
      return res.status(403).json({ message: "No teacher is assigned to this subject for your class yet." });
    }

    const progress = await StudentSubjectProgress.findOne({ studentId, subjectId });
    if (!progress) return res.status(404).json({ message: "No progress record for this student/subject" });

    const unitProgress = progress.units.find((u) => String(u.unitId) === unitId);
    if (!unitProgress) return res.status(404).json({ message: "Unit not found in progress record" });
    if (!unitProgress.unlocked) return res.status(403).json({ message: "This unit is locked" });
    if (unitProgress.completed) return res.status(409).json({ message: "This unit is already completed" });

    const override = await resolveOverride(assessment._id, { collegeId, departmentId, batchId, courseId });
    const config = resolveConfig(assessment, override);

    if (config.maxAttempts && unitProgress.attempts.length >= config.maxAttempts) {
      return res.status(403).json({ message: "Maximum attempts reached for this unit" });
    }

    // Never fall back to "whole question bank" — that produced 264-mark attempts.
    if (!config.marksBreakdown?.length) {
      return res.status(409).json({ message: "This assessment has no paper configured yet. Please contact your teacher." });
    }

    let drawnQuestions;
    try {
      drawnQuestions = drawQuestions(assessment, config.marksBreakdown);
    } catch (err) {
      return res.status(err.statusCode || 409).json({ message: err.message });
    }
    if (drawnQuestions.length === 0) {
      return res.status(409).json({ message: "No questions available to build this assessment attempt." });
    }

    const startedAt = new Date();
    const deadlineAt = config.timeLimitMinutes ? new Date(startedAt.getTime() + config.timeLimitMinutes * 60000) : null;

    unitProgress.attempts.push({
      attemptNumber: unitProgress.attempts.length + 1,
      assessmentId: assessment._id,
      overrideId: override?._id || null,
      questionIds: drawnQuestions.map((q) => q._id),
      resolvedConfig: {
        marksBreakdown: config.marksBreakdown,
        passPercentage: config.passPercentage,
        passMarks: config.passMarks,
        timeLimitMinutes: config.timeLimitMinutes,
        maxAttempts: config.maxAttempts,
        questionType: config.questionType,
      },
      startedAt,
      deadlineAt,
      submittedAt: null,
      answers: [],
      status: "InProgress",
    });

    await progress.save();

    // Student-safe question payload — never send isCorrect / correctAnswerText.
    const paper = drawnQuestions.map((q) => ({
      questionId: q._id,
      type: q.type,
      prompt: q.prompt,
      marks: q.marks,
      options: q.options.map((o) => ({ optionId: o._id, text: o.text })),
    }));

    const attempt = unitProgress.attempts[unitProgress.attempts.length - 1];

    return res.status(201).json({
      attemptId: attempt._id,
      attemptNumber: attempt.attemptNumber,
      startedAt,
      deadlineAt,
      timeLimitMinutes: config.timeLimitMinutes,
      paper,
    });
  } catch (error) {
    console.error("START UNIT ATTEMPT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/student-progress/:studentId/subjects/:subjectId/units/:unitId/attempts/:attemptId/submit
// Body: { answers: [{questionId, selectedOptionIds?, writtenAnswer?}], userId, autoSubmitted? }
// Grades against the FROZEN questionIds snapshot from start, enforces the
// server-side deadline, and finalizes or routes to PendingApproval.
export const submitUnitAttempt = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const { studentId, subjectId, unitId, attemptId } = req.params;
    const { answers, autoSubmitted } = req.body;
    if (!Array.isArray(answers)) return res.status(400).json({ message: "answers must be an array" });

    const student = await Student.findById(studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const MAX_RETRIES = 3;
    let lastError;

    for (let attemptCount = 0; attemptCount < MAX_RETRIES; attemptCount++) {
      try {
        const progress = await StudentSubjectProgress.findOne({ studentId, subjectId });
        if (!progress) return res.status(404).json({ message: "No progress record for this student/subject" });

        const unitProgress = progress.units.find((u) => String(u.unitId) === unitId);
        if (!unitProgress) return res.status(404).json({ message: "Unit not found in progress record" });

        const attempt = unitProgress.attempts.id(attemptId);
        if (!attempt) return res.status(404).json({ message: "Attempt not found" });

        // Already submitted by a concurrent/duplicate call — treat as success, not an error.
        if (attempt.status !== "InProgress") {
          return res.status(200).json({
            status: attempt.status,
            scorePercentage: attempt.scorePercentage,
            passed: attempt.passed,
            pendingApproval: attempt.status === "PendingApproval",
            attemptNumber: attempt.attemptNumber,
            unitCompleted: unitProgress.completed,
            // progress,
          });
        }

        const now = new Date();
        const isLate = attempt.deadlineAt && now > attempt.deadlineAt;
        if (isLate && !autoSubmitted) {
          return res.status(409).json({ message: "The time limit for this attempt has expired. It will be auto-submitted with your last saved answers." });
        }

        const assessment = await Assessment.findById(attempt.assessmentId);
        if (!assessment) return res.status(404).json({ message: "Assessment not found" });

        const drawnQuestions = attempt.questionIds
          .map((qid) => assessment.questions.id(qid))
          .filter(Boolean);

        if (drawnQuestions.length !== attempt.questionIds.length) {
          return res.status(409).json({ message: "One or more questions from this attempt no longer exist. Contact an admin." });
        }

        const { totalMarks, earnedMarks, gradedAnswers, hasPendingApproval } = await gradeSubmission(drawnQuestions, answers);
        console.log("gradeSubmission output — gradedAnswers:", JSON.stringify(gradedAnswers, null, 2));
console.log("gradeSubmission output — hasPendingApproval:", hasPendingApproval, "totalMarks:", totalMarks);

if (!Array.isArray(gradedAnswers) || gradedAnswers.some((a) => !a)) {
  console.error("SUBMIT UNIT ATTEMPT — gradedAnswers is malformed, aborting save:", gradedAnswers);
  return res.status(500).json({ message: "Internal grading error — answers were not scored correctly. Please contact support." });
}
const passed = hasPendingApproval ? null : computePassed(earnedMarks, totalMarks, attempt.resolvedConfig);

// Provisional score/pass computed from the AI's marksAwarded, for
// attempts still awaiting teacher review. Mirrors the calculation
// ResultScreen already shows the student — used here to unlock the
// next unit and issue a certificate immediately on a provisional
// pass, per product decision. Teacher approval can later confirm
// or revoke this (see gradeUnitAttempt).
const provisionalEarned = gradedAnswers.reduce((sum, a) => sum + (a.marksAwarded || 0), 0);
const provisionalPercentage = totalMarks > 0 ? Math.round((provisionalEarned / totalMarks) * 100) : 0;
const provisionalPassed = hasPendingApproval
  ? computePassed(provisionalEarned, totalMarks, attempt.resolvedConfig)
  : null;

attempt.submittedAt = now;
attempt.answers = gradedAnswers;
attempt.totalMarks = totalMarks;
attempt.earnedMarks = hasPendingApproval ? null : earnedMarks;
attempt.scorePercentage = hasPendingApproval ? null : (totalMarks > 0 ? Math.round((earnedMarks / totalMarks) * 100) : 0);
attempt.passed = passed;
attempt.autoSubmitted = Boolean(autoSubmitted || isLate);
attempt.status = hasPendingApproval ? "PendingApproval" : "AutoGraded";

const effectivelyPassed = hasPendingApproval ? provisionalPassed : passed;
const effectiveScore = hasPendingApproval ? provisionalPercentage : attempt.scorePercentage;

// if (effectivelyPassed) {
//   unitProgress.bestScorePercentage = Math.max(unitProgress.bestScorePercentage, effectiveScore);

if (effectivelyPassed) {
  if (!hasPendingApproval) {
    unitProgress.bestScorePercentage = Math.max(unitProgress.bestScorePercentage, effectiveScore);
  }

  // Only flip `completed` for a final AutoGraded pass — a
  // provisional pass unlocks the next unit and certificate
  // (below) but doesn't yet mark this unit as fully complete,
  // since a teacher could still lower the score on review.
  if (!hasPendingApproval) {
    unitProgress.completed = true;
    unitProgress.completedAt = now;
  }

  const isLastUnit = unitProgress.unitOrder === progress.units.length;
  if (isLastUnit) {
    progress.finalAssessment.unlocked = true;
  } else {
    const nextUnit = progress.units.find((u) => u.unitOrder === unitProgress.unitOrder + 1);
    if (nextUnit && !nextUnit.unlocked) nextUnit.unlocked = true;
  }
}

        console.log("SUBMIT — progress._id:", progress._id.toString(), "studentId:", studentId, "subjectId:", subjectId, "attempt pushed:", attempt._id?.toString());
        await progress.save();
        console.log("SUBMIT — saved OK, attempts count on this unit:", unitProgress.attempts.length);

        if (!(autoSubmitted && !isLate)) {   // forced exits are notified by the idle-exit endpoint
          const studentUser = await User.findById(student.userId).select("name");
          await notifyTeachersOfAttempt({
            student,
            studentName: studentUser?.name || "A student",
            subjectId, unitId,
            attemptNumber: attempt.attemptNumber,
            event: isLate ? "timeup" : "completed",
          });
        }

        notifyAttemptEvent({ studentId, attempt, isFinal: false, stage: "submitted", actingUserId: req.authUser?.userId });

        return res.status(200).json({
          status: attempt.status,
          scorePercentage: attempt.scorePercentage,
          passed: attempt.passed,
          pendingApproval: hasPendingApproval,
          attemptNumber: attempt.attemptNumber,
          unitCompleted: unitProgress.completed,
          // progress,
        });
      } catch (err) {
        if (err.name === "VersionError") {
          lastError = err;
          continue; // re-fetch fresh doc and retry
        }
        throw err;
      }
    }

    console.error("SUBMIT UNIT ATTEMPT ERROR (exhausted retries):", lastError);
    return res.status(409).json({ message: "This attempt was updated concurrently. Please refresh and try again." });
  } catch (error) {
    console.error("SUBMIT UNIT ATTEMPT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* ------------------------------------------------------------------ */
/* Final assessment — same shape                                       */
/* ------------------------------------------------------------------ */

// GET /api/student-progress/:studentId/subjects/:subjectId/final-assessment/assessment-check
export const checkFinalAssessmentAvailability = async (req, res) => {
  try {
    const { subjectId, studentId } = req.params;
    const { collegeId, departmentId, batchId, courseId } = req.query;

    const assessment = await Assessment.findOne({ subjectId, type: "Final", status: "Published" });
    if (!assessment) {
      return res.status(200).json({ available: false, reason: "No final assessment has been configured yet. Ask an admin to set one up." });
    }

    const progressDoc = await StudentSubjectProgress.findOne({ studentId, subjectId });
    if (!progressDoc?.finalAssessment?.unlocked) {
      return res.status(200).json({ available: false, reason: "Complete and pass every unit assessment to unlock the final assessment." });
    }
    if (progressDoc.finalAssessment.completed) {
      return res.status(200).json({ available: false, reason: "You have already passed the final assessment." });
    }

    const override = await resolveOverride(assessment._id, { collegeId, departmentId, batchId, courseId });
    const config = resolveConfig(assessment, override);

    if (assessment.questions.length === 0) {
      return res.status(200).json({ available: false, reason: "This final assessment has no questions configured yet." });
    }

    return res.status(200).json({
      available: true,
      assessmentId: assessment._id,
      timeLimitMinutes: config.timeLimitMinutes,
      passPercentage: config.passPercentage,
      maxAttempts: config.maxAttempts,
    });
  } catch (error) {
    console.error("CHECK FINAL ASSESSMENT AVAILABILITY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/student-progress/:studentId/subjects/:subjectId/final-assessment/attempts/start
export const startFinalAttempt = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const { studentId, subjectId } = req.params;
    const { assessmentId, collegeId, departmentId, batchId, courseId } = req.body;
    if (!assessmentId) return res.status(400).json({ message: "assessmentId is required" });

    const student = await Student.findById(studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const assessment = await Assessment.findById(assessmentId);
    if (!assessment) return res.status(404).json({ message: "Assessment not found" });
    if (assessment.status !== "Published") return res.status(409).json({ message: "This assessment is not published yet" });
    if (assessment.type !== "Final" || String(assessment.subjectId) !== subjectId) {
      return res.status(400).json({ message: "assessmentId does not match this subject's final assessment" });
    }

    const progress = await StudentSubjectProgress.findOne({ studentId, subjectId });
    if (!progress) return res.status(404).json({ message: "No progress record for this student/subject" });
    if (!progress.finalAssessment.unlocked) return res.status(403).json({ message: "Final assessment is locked until all units are completed" });
    if (progress.finalAssessment.completed) return res.status(409).json({ message: "Final assessment is already completed" });

    const override = await resolveOverride(assessment._id, { collegeId, departmentId, batchId, courseId });
    const config = resolveConfig(assessment, override);

    if (config.maxAttempts && progress.finalAssessment.attempts.length >= config.maxAttempts) {
      return res.status(403).json({ message: "Maximum attempts reached for the final assessment" });
    }

    let drawnQuestions;
    try {
      // Pull in any unit questions added/changed since the final was configured,
      // then draw a fresh random paper that covers every unit.
      const sync = await syncFinalPool(assessment);
      if (sync.changed) await assessment.save();
      drawnQuestions = drawFinalForStudent(assessment, config.marksBreakdown);
    } catch (err) {
      return res.status(err.statusCode || 409).json({ message: err.message });
    }
    if (drawnQuestions.length === 0) {
      return res.status(409).json({ message: "No questions available to build this assessment attempt." });
    }

    const startedAt = new Date();
    const deadlineAt = config.timeLimitMinutes ? new Date(startedAt.getTime() + config.timeLimitMinutes * 60000) : null;

    progress.finalAssessment.attempts.push({
      attemptNumber: progress.finalAssessment.attempts.length + 1,
      assessmentId: assessment._id,
      overrideId: override?._id || null,
      questionIds: drawnQuestions.map((q) => q._id),
      resolvedConfig: {
        marksBreakdown: config.marksBreakdown,
        passPercentage: config.passPercentage,
        passMarks: config.passMarks,
        timeLimitMinutes: config.timeLimitMinutes,
        maxAttempts: config.maxAttempts,
        questionType: config.questionType,
      },
      startedAt,
      deadlineAt,
      submittedAt: null,
      answers: [],
      status: "InProgress",
    });

    await progress.save();

    const paper = drawnQuestions.map((q) => ({
      questionId: q._id,
      type: q.type,
      prompt: q.prompt,
      marks: q.marks,
      options: q.options.map((o) => ({ optionId: o._id, text: o.text })),
    }));

    const attempt = progress.finalAssessment.attempts[progress.finalAssessment.attempts.length - 1];

    return res.status(201).json({
      attemptId: attempt._id,
      attemptNumber: attempt.attemptNumber,
      startedAt,
      deadlineAt,
      timeLimitMinutes: config.timeLimitMinutes,
      paper,
    });
  } catch (error) {
    console.error("START FINAL ATTEMPT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/student-progress/:studentId/subjects/:subjectId/final-assessment/attempts/:attemptId/submit
export const submitFinalAttempt = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const { studentId, subjectId, attemptId } = req.params;
    const { answers, autoSubmitted } = req.body;
    if (!Array.isArray(answers)) return res.status(400).json({ message: "answers must be an array" });

    const student = await Student.findById(studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const progress = await StudentSubjectProgress.findOne({ studentId, subjectId });
    if (!progress) return res.status(404).json({ message: "No progress record for this student/subject" });

    const attempt = progress.finalAssessment.attempts.id(attemptId);
    if (!attempt) return res.status(404).json({ message: "Attempt not found" });
    if (attempt.status !== "InProgress") return res.status(409).json({ message: "This attempt has already been submitted" });

    const now = new Date();
    const isLate = attempt.deadlineAt && now > attempt.deadlineAt;
    if (isLate && !autoSubmitted) {
      return res.status(409).json({ message: "The time limit for this attempt has expired. It will be auto-submitted with your last saved answers." });
    }

    const assessment = await Assessment.findById(attempt.assessmentId);
    if (!assessment) return res.status(404).json({ message: "Assessment not found" });

    const drawnQuestions = attempt.questionIds
      .map((qid) => assessment.questions.id(qid))
      .filter(Boolean);

    if (drawnQuestions.length !== attempt.questionIds.length) {
      return res.status(409).json({ message: "One or more questions from this attempt no longer exist. Contact an admin." });
    }

    const { totalMarks, earnedMarks, gradedAnswers, hasPendingApproval } = await gradeSubmission(drawnQuestions, answers);
    const passed = hasPendingApproval ? null : computePassed(earnedMarks, totalMarks, attempt.resolvedConfig);

    attempt.submittedAt = now;
    attempt.answers = gradedAnswers;
    attempt.totalMarks = totalMarks;
    attempt.earnedMarks = hasPendingApproval ? null : earnedMarks;
    attempt.scorePercentage = hasPendingApproval ? null : (totalMarks > 0 ? Math.round((earnedMarks / totalMarks) * 100) : 0);
    attempt.passed = passed;
    attempt.autoSubmitted = Boolean(autoSubmitted || isLate);
    attempt.status = hasPendingApproval ? "PendingApproval" : "AutoGraded";

    if (!hasPendingApproval) {
      progress.finalAssessment.bestScorePercentage = Math.max(progress.finalAssessment.bestScorePercentage, attempt.scorePercentage);
      if (passed) {
        progress.finalAssessment.completed = true;
        progress.finalAssessment.completedAt = now;
      }
    }

    await progress.save();

    notifyAttemptEvent({ studentId, attempt, isFinal: true, stage: "submitted", actingUserId: req.authUser?.userId });

    return res.status(200).json({
      status: attempt.status,
      scorePercentage: attempt.scorePercentage,
      passed: attempt.passed,
      pendingApproval: hasPendingApproval,
      attemptNumber: attempt.attemptNumber,
      finalCompleted: progress.finalAssessment.completed,
      // progress,
    });
  } catch (error) {
    console.error("SUBMIT FINAL ATTEMPT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* ------------------------------------------------------------------ */
/* Teacher/director/master grading of PendingApproval attempts          */
/* ------------------------------------------------------------------ */

// PATCH /api/student-progress/:studentId/subjects/:subjectId/units/:unitId/attempts/:attemptId/grade
// Body: { answers: [{questionId, marksAwarded, isCorrect?, reviewNote?}], userId }
// Teacher reviews each Written/OpenBook answer, sets final marksAwarded,
// which finalizes the attempt (recomputes totals, passed, unlocks next unit).
export const gradeUnitAttempt = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const { studentId, subjectId, unitId, attemptId } = req.params;
    const { answers: gradedInputs } = req.body;
    if (!Array.isArray(gradedInputs)) return res.status(400).json({ message: "answers must be an array" });

    const progress = await StudentSubjectProgress.findOne({ studentId, subjectId });
    if (!progress) return res.status(404).json({ message: "No progress record for this student/subject" });

    const unitProgress = progress.units.find((u) => String(u.unitId) === unitId);
    if (!unitProgress) return res.status(404).json({ message: "Unit not found in progress record" });

    const attempt = unitProgress.attempts.id(attemptId);
    if (!attempt) return res.status(404).json({ message: "Attempt not found" });
    if (attempt.status !== "PendingApproval") {
      return res.status(409).json({ message: "This attempt is not awaiting approval" });
    }

    for (const input of gradedInputs) {
      const answer = attempt.answers.find((a) => String(a.questionId) === String(input.questionId));
      if (!answer) continue;
      answer.marksAwarded = input.marksAwarded;
      if (input.isCorrect !== undefined) answer.isCorrect = input.isCorrect;
      if (input.reviewNote !== undefined) answer.reviewNote = input.reviewNote;
      answer.isApproved = true;
    }

    const stillPending = attempt.answers.some((a) => a.isApproved === false);
    if (stillPending) {
      return res.status(400).json({ message: "All Written/OpenBook answers must be approved before finalizing this attempt." });
    }

    const earnedMarks = attempt.answers.reduce((sum, a) => sum + (a.marksAwarded || 0), 0);
    const passed = computePassed(earnedMarks, attempt.totalMarks, attempt.resolvedConfig);

    attempt.earnedMarks = earnedMarks;
    attempt.scorePercentage = attempt.totalMarks > 0 ? Math.round((earnedMarks / attempt.totalMarks) * 100) : 0;
    attempt.passed = passed;
    attempt.status = "Approved";
    attempt.reviewedBy = userId;
    attempt.reviewedAt = new Date();

    unitProgress.bestScorePercentage = Math.max(unitProgress.bestScorePercentage, attempt.scorePercentage);

    if (passed) {
      unitProgress.completed = true;
      unitProgress.completedAt = new Date();

      const isLastUnit = unitProgress.unitOrder === progress.units.length;
      if (isLastUnit) {
        progress.finalAssessment.unlocked = true;
      } else {
        const nextUnit = progress.units.find((u) => u.unitOrder === unitProgress.unitOrder + 1);
        if (nextUnit) nextUnit.unlocked = true;
      }
    }

    await progress.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} approved attempt #${attempt.attemptNumber} for student ${studentId} (unit assessment) — scored ${attempt.scorePercentage}%.`,
    });
    notifyAttemptEvent({ studentId, attempt, isFinal: false, stage: "reviewed", actingUserId: actingUser._id });

    return res.status(200).json({
      status: attempt.status,
      scorePercentage: attempt.scorePercentage,
      passed: attempt.passed,
      unitCompleted: unitProgress.completed,
      progress,
    });
  } catch (error) {
    console.error("GRADE UNIT ATTEMPT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/student-progress/:studentId/subjects/:subjectId/final-assessment/attempts/:attemptId/grade
export const gradeFinalAttempt = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const { studentId, subjectId, attemptId } = req.params;
    const { answers: gradedInputs } = req.body;
    if (!Array.isArray(gradedInputs)) return res.status(400).json({ message: "answers must be an array" });

    const progress = await StudentSubjectProgress.findOne({ studentId, subjectId });
    if (!progress) return res.status(404).json({ message: "No progress record for this student/subject" });

    const attempt = progress.finalAssessment.attempts.id(attemptId);
    if (!attempt) return res.status(404).json({ message: "Attempt not found" });
    if (attempt.status !== "PendingApproval") {
      return res.status(409).json({ message: "This attempt is not awaiting approval" });
    }

    for (const input of gradedInputs) {
      const answer = attempt.answers.find((a) => String(a.questionId) === String(input.questionId));
      if (!answer) continue;
      answer.marksAwarded = input.marksAwarded;
      if (input.isCorrect !== undefined) answer.isCorrect = input.isCorrect;
      if (input.reviewNote !== undefined) answer.reviewNote = input.reviewNote;
      answer.isApproved = true;
    }

    const stillPending = attempt.answers.some((a) => a.isApproved === false);
    if (stillPending) {
      return res.status(400).json({ message: "All Written/OpenBook answers must be approved before finalizing this attempt." });
    }

    const earnedMarks = attempt.answers.reduce((sum, a) => sum + (a.marksAwarded || 0), 0);
    const passed = computePassed(earnedMarks, attempt.totalMarks, attempt.resolvedConfig);

    attempt.earnedMarks = earnedMarks;
    attempt.scorePercentage = attempt.totalMarks > 0 ? Math.round((earnedMarks / attempt.totalMarks) * 100) : 0;
    attempt.passed = passed;
    attempt.status = "Approved";
    attempt.reviewedBy = userId;
    attempt.reviewedAt = new Date();

    progress.finalAssessment.bestScorePercentage = Math.max(progress.finalAssessment.bestScorePercentage, attempt.scorePercentage);
    if (passed) {
      progress.finalAssessment.completed = true;
      progress.finalAssessment.completedAt = new Date();
    }

    await progress.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} approved final assessment attempt #${attempt.attemptNumber} for student ${studentId} — scored ${attempt.scorePercentage}%.`,
    });
    notifyAttemptEvent({ studentId, attempt, isFinal: true, stage: "reviewed", actingUserId: actingUser._id });

    return res.status(200).json({
      status: attempt.status,
      scorePercentage: attempt.scorePercentage,
      passed: attempt.passed,
      finalCompleted: progress.finalAssessment.completed,
      progress,
    });
  } catch (error) {
    console.error("GRADE FINAL ATTEMPT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/student-progress/:studentId/subjects/:subjectId/attempts/:attemptId/review
// Body: { answers: [{ questionId, marksAwarded }], passed?: true|false, comment? }
// Works for unit AND final attempts, in any submitted state (AutoGraded / PendingApproval / Approved).
// Replaces AI/system marks with the teacher's marks, recomputes totals, stores the pass/fail decision.
export const reviewAttempt = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;
    if (!["teacher", "director", "master"].includes(actingRole(req, actingUser))) {
      return res.status(403).json({ message: "You are not allowed to review attempts" });
    }

    const { studentId, subjectId, attemptId } = req.params;
    const { answers: edits = [], passed: passDecision, comment } = req.body;

    if (!Array.isArray(edits)) return res.status(400).json({ message: "answers must be an array" });
    if (passDecision !== undefined && passDecision !== null && typeof passDecision !== "boolean") {
      return res.status(400).json({ message: "passed must be true or false" });
    }

    const student = await Student.findById(studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    // A teacher may only review students of a subject they teach in that class
    if (actingRole(req, actingUser) === "teacher") {
      const course = await Course.findOne({ "years.semesters.subjects._id": subjectId });
      const subject = course?.years.flatMap((y) => y.semesters).flatMap((s) => s.subjects)
        .find((s) => String(s._id) === String(subjectId));
      const teacherUserIds = await getSubjectTeacherUserIds(student, subjectId, subject?.name);
      if (!teacherUserIds.includes(String(userId))) {
        return res.status(403).json({ message: "You do not teach this subject for this student's class" });
      }
    }

    const round2 = (n) => Math.round(n * 100) / 100;
    let lastError;

    for (let tries = 0; tries < 3; tries++) {
      try {
        const progress = await StudentSubjectProgress.findOne({ studentId, subjectId });
        if (!progress) return res.status(404).json({ message: "No progress record for this student/subject" });

        let unitProgress = null, attempt = null, isFinal = false;
        for (const u of progress.units) {
          const found = u.attempts.id(attemptId);
          if (found) { unitProgress = u; attempt = found; break; }
        }
        if (!attempt) {
          attempt = progress.finalAssessment.attempts.id(attemptId);
          isFinal = !!attempt;
        }
        if (!attempt) return res.status(404).json({ message: "Attempt not found" });
        if (attempt.status === "InProgress") {
          return res.status(409).json({ message: "This attempt has not been submitted yet" });
        }

        const assessment = await Assessment.findById(attempt.assessmentId);
        if (!assessment) return res.status(404).json({ message: "Assessment not found" });

        // ---- apply mark overrides ----
        let changedCount = 0;
        for (const edit of edits) {
          const answer = attempt.answers.find((a) => String(a.questionId) === String(edit.questionId));
          if (!answer) return res.status(400).json({ message: "Unknown questionId in answers" });

          const marks = Number(edit.marksAwarded);
          const max = assessment.questions.id(answer.questionId)?.marks;
          if (!Number.isFinite(marks) || marks < 0) {
            return res.status(400).json({ message: "marksAwarded must be a number >= 0" });
          }
          if (max != null && marks > max) {
            return res.status(400).json({ message: `Marks cannot exceed the question's maximum (${max})` });
          }

          const newMarks = round2(marks);
          if (newMarks !== (answer.marksAwarded ?? 0)) {
            if (answer.aiMarksAwarded == null) answer.aiMarksAwarded = answer.marksAwarded ?? 0;
            answer.marksAwarded = newMarks;
            answer.teacherOverridden = true;
            answer.overriddenAt = new Date();
            if (max != null) answer.isCorrect = newMarks >= max;
            changedCount++;
          }
        }
        // Reviewing finalizes the attempt: any still-pending AI answers are accepted as they stand.
        attempt.answers.forEach((a) => { if (a.isApproved === false) a.isApproved = true; });

        // ---- recompute totals ----
        const earned = round2(attempt.answers.reduce((s, a) => s + (a.marksAwarded || 0), 0));
        const total = attempt.totalMarks ?? 0;
        attempt.earnedMarks = earned;
        attempt.scorePercentage = total > 0 ? Math.round((earned / total) * 100) : 0;

        if (passDecision === true || passDecision === false) attempt.passOverride = passDecision;
        else if (passDecision === null) attempt.passOverride = null; // clear manual decision
        attempt.passed = attempt.passOverride !== null && attempt.passOverride !== undefined
          ? attempt.passOverride
          : computePassed(earned, total, attempt.resolvedConfig);

        if (comment !== undefined) attempt.reviewComment = comment?.trim() || null;
        attempt.status = "Approved";
        attempt.reviewedBy = userId;
        attempt.reviewedAt = new Date();

        // ---- roll up into unit / final progress ----
        const FINALIZED = ["AutoGraded", "Approved"];
        const container = isFinal ? progress.finalAssessment : unitProgress;
        const finalized = container.attempts.filter((a) => FINALIZED.includes(a.status));

        container.bestScorePercentage = finalized.length
          ? Math.max(...finalized.map((a) => a.scorePercentage ?? 0))
          : 0;

        const anyPassed = finalized.some((a) => a.passed === true);
        if (anyPassed && !container.completed) {
          container.completed = true;
          container.completedAt = new Date();
          if (!isFinal) {
            // same unlock rule as gradeUnitAttempt
            if (unitProgress.unitOrder === progress.units.length) {
              progress.finalAssessment.unlocked = true;
            } else {
              const next = progress.units.find((u) => u.unitOrder === unitProgress.unitOrder + 1);
              if (next && !next.unlocked) next.unlocked = true;
            }
          }
        } else if (!anyPassed && container.completed) {
          container.completed = false;
          container.completedAt = null;
        }

        await progress.save();

        // ---- notifications ----
        const studentUser = await User.findById(student.userId).select("name");
        const studentName = studentUser?.name || "a student";
        const decisionText = attempt.passed ? "PASSED" : "FAILED";
        const manual = attempt.passOverride !== null && attempt.passOverride !== undefined ? " (manual decision)" : "";

        await notifyMasters({
          actingUser,
          message: `${actingUser.name} reviewed attempt #${attempt.attemptNumber} of ${studentName} (Roll ${student.roll}) — ${changedCount} mark(s) changed, final ${earned}/${total} (${attempt.scorePercentage}%), marked ${decisionText}${manual}.`,
        });
        notifyAttemptEvent({ studentId, attempt, isFinal, stage: "reviewed", actingUserId: actingUser._id });

        try {
          await SecurityAlert.create({
            role: "student", userId: student.userId, name: actingUser.name,
            message: `Your teacher reviewed attempt #${attempt.attemptNumber}: ${earned}/${total} (${attempt.scorePercentage}%) — ${decisionText}.`,
            notifiedRoles: [String(student.userId)],
          });
        } catch (e) { console.error("STUDENT REVIEW NOTIFY ERROR:", e); }

        return res.status(200).json({
          attemptId: attempt._id,
          status: attempt.status,
          earnedMarks: attempt.earnedMarks,
          totalMarks: attempt.totalMarks,
          scorePercentage: attempt.scorePercentage,
          passed: attempt.passed,
          passOverride: attempt.passOverride,
          reviewComment: attempt.reviewComment,
          changedCount,
          unitCompleted: isFinal ? undefined : unitProgress.completed,
          finalCompleted: isFinal ? progress.finalAssessment.completed : undefined,
          answers: attempt.answers.map((a) => ({
            questionId: a.questionId,
            marksAwarded: a.marksAwarded,
            aiMarksAwarded: a.aiMarksAwarded,
            teacherOverridden: a.teacherOverridden,
            isCorrect: a.isCorrect,
          })),
        });
      } catch (err) {
        if (err.name === "VersionError") { lastError = err; continue; }
        throw err;
      }
    }

    console.error("REVIEW ATTEMPT ERROR (exhausted retries):", lastError);
    return res.status(409).json({ message: "This attempt was updated concurrently. Please refresh and try again." });
  } catch (error) {
    console.error("REVIEW ATTEMPT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/student-progress/pending-approvals?subjectId=
// Teacher/director/master worklist of attempts awaiting grading.
export const getPendingApprovals = async (req, res) => {
  try {
    const { subjectId } = req.query;
    const filter = subjectId ? { subjectId } : {};

    const records = await StudentSubjectProgress.find(filter).populate({
      path: "studentId",
      select: "roll userId",
      populate: { path: "userId", select: "name" },
    });

    const pending = [];
    for (const r of records) {
      for (const u of r.units) {
        for (const a of u.attempts) {
          if (a.status === "PendingApproval") {
            pending.push({
              studentId: r.studentId?._id,
              studentName: r.studentId?.userId?.name,
              roll: r.studentId?.roll,
              subjectId: r.subjectId,
              unitId: u.unitId,
              attemptId: a._id,
              attemptNumber: a.attemptNumber,
              submittedAt: a.submittedAt,
              type: "Unit",
            });
          }
        }
      }
      for (const a of r.finalAssessment.attempts) {
        if (a.status === "PendingApproval") {
          pending.push({
            studentId: r.studentId?._id,
            studentName: r.studentId?.userId?.name,
            roll: r.studentId?.roll,
            subjectId: r.subjectId,
            attemptId: a._id,
            attemptNumber: a.attemptNumber,
            submittedAt: a.submittedAt,
            type: "Final",
          });
        }
      }
    }

    return res.status(200).json(pending);
  } catch (error) {
    console.error("GET PENDING APPROVALS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/student-progress/:studentId/subjects/:subjectId/units/:unitId/attempts/:attemptId/violation
// Body: { violationType, warningCount, userId }
// Logs a single integrity violation (tab switch, blur, copy/paste attempt,
// fullscreen exit, etc.) without ending the attempt — used to build the
// 3-strike warning count. Distinct from the final exit log below.
export const logAssessmentViolation = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const { studentId, attemptId } = req.params;
    const { violationType, warningCount } = req.body;

    const student = await Student.findById(studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} (Roll ${student.roll}) triggered an assessment integrity warning (${warningCount}/3) — ${violationType} — during attempt #${attemptId}.`,
    });

    return res.status(200).json({ message: "Logged" });
  } catch (error) {
    console.error("LOG ASSESSMENT VIOLATION ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/student-progress/:studentId/subjects/:subjectId/units/:unitId/attempts/:attemptId/idle-exit
// Body: { userId, reason }
// Fired when an attempt is force-submitted — either prolonged inactivity
// OR exceeding the 3-warning integrity limit (tab switches, copy/paste, etc).
export const logAssessmentIdleExit = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    // const { studentId, attemptId } = req.params;
    const { studentId, subjectId, unitId, attemptId } = req.params;
    const { reason } = req.body;

    const student = await Student.findById(studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const reasonText =
      reason === "integrity"
        ? "exceeded the 3-warning integrity limit (repeated tab switches / window blur / copy-paste attempts)"
        : "was inactive for an extended period (no mouse or keyboard activity)";

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} (Roll ${student.roll}) was auto-submitted from a unit assessment attempt (#${attemptId}) because they ${reasonText}. Review recommended.`,
    });

    await notifyTeachersOfAttempt({
      student,
      studentName: actingUser.name,
      subjectId, unitId,
      attemptNumber: "",
      event: reason === "integrity" ? "malpractice" : "idle",
    });

    const exit = reason === "integrity" ? "integrity" : "idle";
    const filter = { studentId: new mongoose.Types.ObjectId(studentId), subjectId: new mongoose.Types.ObjectId(subjectId) };
    if (unitId === FINAL_KEY) {
      await StudentSubjectProgress.updateOne(
        filter,
        { $set: { "finalAssessment.attempts.$[a].exitReason": exit } },
        { arrayFilters: [{ "a._id": new mongoose.Types.ObjectId(attemptId) }] }
      );
    } else {
      await StudentSubjectProgress.updateOne(
        filter,
        { $set: { "units.$[u].attempts.$[a].exitReason": exit } },
        { arrayFilters: [{ "u.unitId": new mongoose.Types.ObjectId(unitId) }, { "a._id": new mongoose.Types.ObjectId(attemptId) }] }
      );
    }

    return res.status(200).json({ message: "Logged" });
  } catch (error) {
    console.error("LOG ASSESSMENT IDLE EXIT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/student-progress/:studentId/subjects/:subjectId/units/:unitId/attempts/:attemptId
// Returns one attempt's full question-by-question breakdown: the prompt,
// the student's answer, the AI's provisional score/confidence/reasoning
// (for Written/OpenBook), and the model answer used to grade it. Visible
// to the student themselves (clearly labeled as provisional/AI-suggested
// until a teacher approves) as well as teacher/director/master reviewers.
export const getUnitAttemptDetail = async (req, res) => {
  try {
    const { studentId, subjectId, unitId, attemptId } = req.params;

    const progress = await StudentSubjectProgress.findOne({ studentId, subjectId });
    if (!progress) return res.status(404).json({ message: "No progress record for this student/subject" });

    const { attempt, isFinal, unitProgress } = locateAttempt(progress, unitId, attemptId);
    if (!isFinal && !unitProgress) return res.status(404).json({ message: "Unit not found in progress record" });
    if (!attempt) return res.status(404).json({ message: "Attempt not found" });

    const assessment = await Assessment.findById(attempt.assessmentId);
    if (!assessment) return res.status(404).json({ message: "Assessment not found" });

    // const detailedAnswers = attempt.answers.map((a) => {
    //   const question = assessment.questions.id(a.questionId);
    //   return {
    //     questionId: a.questionId,
    //     prompt: question?.prompt || "(question no longer exists)",
    //     type: question?.type || null,
    //     maxMarks: question?.marks ?? null,
    //     options: question?.options?.map((o) => ({ optionId: o._id, text: o.text })) || [],
    //     selectedOptionIds: a.selectedOptionIds,
    //     studentAnswer: a.writtenAnswer,
    //     marksAwarded: a.marksAwarded,
    //     isCorrect: a.isCorrect,
    //     isApproved: a.isApproved,
    //     autoScoreConfidence: a.autoScoreConfidence ?? null,
    //     reviewNote: a.reviewNote,
    //     modelAnswer: question?.generatedAnswer || null,
    //   };
    // });

    // return res.status(200).json({
    //   attemptId: attempt._id,
    //   attemptNumber: attempt.attemptNumber,
    //   status: attempt.status,
    //   scorePercentage: attempt.scorePercentage,
    //   totalMarks: attempt.totalMarks,
    //   earnedMarks: attempt.earnedMarks,
    //   passed: attempt.passed,
    //   passPercentage: attempt.resolvedConfig?.passPercentage ?? null,
    //   submittedAt: attempt.submittedAt,
    //   autoSubmitted: attempt.autoSubmitted,
    //   answers: detailedAnswers,
    // });

    const hideScores = attempt.status === "PendingApproval" && req.authUser?.role === "student";

const detailedAnswers = attempt.answers.map((a) => {
  const question = assessment.questions.id(a.questionId);
  const masked = hideScores && a.isApproved === false;
  return {
    questionId: a.questionId,
    prompt: question?.prompt || "(question no longer exists)",
    type: question?.type || null,
    maxMarks: question?.marks ?? null,
    // options: question?.options?.map((o) => ({ optionId: o._id, text: o.text })) || [],
    // inside detailedAnswers map — replace the `options:` line
options: question?.options?.map((o) => ({
  optionId: o._id,
  text: o.text,
  isCorrect: hideScores ? undefined : o.isCorrect,
})) || [],
    selectedOptionIds: a.selectedOptionIds,
    studentAnswer: a.writtenAnswer,
    marksAwarded: masked ? null : a.marksAwarded,
    isCorrect: masked ? null : a.isCorrect,
    isApproved: a.isApproved,
    autoScoreConfidence: masked ? null : (a.autoScoreConfidence ?? null),
    reviewNote: masked ? null : a.reviewNote,
    // modelAnswer: masked ? null : (question?.generatedAnswer || null),
    correctAnswerText: masked || hideScores ? null : (question?.type === "FillInTheBlank" ? question?.correctAnswerText || null : null),
  };
});

return res.status(200).json({
  attemptId: attempt._id,
  attemptNumber: attempt.attemptNumber,
  status: attempt.status,
  scorePercentage: hideScores ? null : attempt.scorePercentage,
  totalMarks: attempt.totalMarks,
  earnedMarks: hideScores ? null : attempt.earnedMarks,
  passed: hideScores ? null : attempt.passed,
  passOverride: hideScores ? null : attempt.passOverride ?? null,
  reviewComment: hideScores ? null : attempt.reviewComment || null,
  reviewedAt: attempt.reviewedAt || null,
  passPercentage: attempt.resolvedConfig?.passPercentage ?? null,
  submittedAt: attempt.submittedAt,
  autoSubmitted: attempt.autoSubmitted,
  answers: detailedAnswers,
});
  } catch (error) {
    console.error("GET UNIT ATTEMPT DETAIL ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/student-progress/:studentId/subjects/:subjectId/units/:unitId/attempts/:attemptId/certificate
export const getUnitCertificate = async (req, res) => {
  try {
    const { studentId, subjectId, unitId, attemptId } = req.params;
    const result = await buildUnitCertificateBuffer({ studentId, subjectId, unitId, attemptId });
    if (result.error) return res.status(result.error.status).json({ message: result.error.message });

    res.setHeader("Content-Type", "application/pdf");
    res.setHeader("Content-Disposition", `inline; filename="certificate-${result.roll || studentId}.pdf"`);
    return res.status(200).send(result.pdfBuffer);
  } catch (error) {
    console.error("GET UNIT CERTIFICATE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/student-progress/:studentId/subjects/:subjectId/units/:unitId/attempts/:attemptId/certificate/thumbnail
export const getUnitCertificateThumbnail = async (req, res) => {
  try {
    const { studentId, subjectId, unitId, attemptId } = req.params;
    const result = await buildUnitCertificateBuffer({ studentId, subjectId, unitId, attemptId });
    if (result.error) return res.status(result.error.status).json({ message: result.error.message });

    const { generateCertificateThumbnailPng } = await import("../utils/certificateThumbnail.js");
    const pngBuffer = await generateCertificateThumbnailPng(result.pdfBuffer);

    res.setHeader("Content-Type", "image/png");
    res.setHeader("Cache-Control", "private, max-age=3600");
    return res.status(200).send(pngBuffer);
  } catch (error) {
    console.error("GET UNIT CERTIFICATE THUMBNAIL ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/student-progress/:studentId/certificates
export const getStudentCertificates = async (req, res) => {
  try {
    const { studentId } = req.params;

    const allProgress = await StudentSubjectProgress.find({ studentId });
    const results = [];

    for (const progress of allProgress) {
      const course = await Course.findById(progress.courseId);

      for (const unitProgress of progress.units) {
        const passedAttempt = [...unitProgress.attempts]
          .reverse()
          // .find((a) => {
          //   if (a.passed === true) return true;
          //   if (a.status === "PendingApproval") {
          //     const earned = a.answers.reduce((sum, ans) => sum + (ans.marksAwarded || 0), 0);
          //     const pct = a.totalMarks > 0 ? Math.round((earned / a.totalMarks) * 100) : 0;
          //     const threshold = a.resolvedConfig?.passPercentage ?? 80;
          //     return pct >= threshold;
          //   }
          //   return false;
          // });
          .find((a) => a.passed === true);

        if (!passedAttempt) continue;

        let subjectDoc = null, unitDoc = null;
        if (course) {
          const year = course.years.find((y) => y.label === `Year ${progress.yearNumber}`) || course.years[progress.yearNumber - 1];
          const semester = year?.semesters?.[progress.semesterNumber - 1]; // semesterNumber is already within-year (1 or 2)
          subjectDoc = semester?.subjects?.id(progress.subjectId) || null;
          unitDoc = subjectDoc?.units?.id(unitProgress.unitId) || null;
        }

        // const earned = passedAttempt.status === "PendingApproval"
        //   ? passedAttempt.answers.reduce((sum, a) => sum + (a.marksAwarded || 0), 0)
        //   : passedAttempt.earnedMarks;
        const earned = passedAttempt.earnedMarks;
        const scorePct = passedAttempt.totalMarks > 0 ? Math.round((earned / passedAttempt.totalMarks) * 100) : 0;

        results.push({
          category: "Appreciation Certificate",
          subjectId: progress.subjectId,
          unitId: unitProgress.unitId,
          attemptId: passedAttempt._id,
          subjectName: subjectDoc?.name || "Subject",
          subjectCode: subjectDoc?.code || null,
          unitName: unitDoc?.name || "Unit",
          scorePercentage: scorePct,
          issuedAt: passedAttempt.submittedAt,
          finalized: passedAttempt.status !== "PendingApproval",
        });
      }

      // Final assessment certificates — same shape, no unitId.
      const finalAttempt = [...progress.finalAssessment.attempts].reverse().find((a) => a.passed === true);
      if (finalAttempt && course) {
        const year = course.years.find((y) => y.label === `Year ${progress.yearNumber}`) || course.years[progress.yearNumber - 1];
        const semester = year?.semesters?.[progress.semesterNumber - 1]; // semesterNumber is already within-year (1 or 2)
        const subjectDoc = semester?.subjects?.id(progress.subjectId);

        results.push({
          category: "Course Completion",
          subjectId: progress.subjectId,
          unitId: null,
          attemptId: finalAttempt._id,
          subjectName: subjectDoc?.name || "Subject",
          subjectCode: subjectDoc?.code || null,
          unitName: null,
          scorePercentage: finalAttempt.scorePercentage,
          issuedAt: finalAttempt.submittedAt,
          finalized: true,
        });
      }
    }

    return res.status(200).json(results);
  } catch (error) {
    console.error("GET STUDENT CERTIFICATES ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/student-progress/:studentId/assessment-overview
// Every unlocked subject's units for the student's current semester, each
// with its attempt history summary. Units with zero attempts are still
// included (shown as "not attempted"). Used by the student Assessments
// landing page.
export const getStudentAssessmentOverview = async (req, res) => {
  try {
    const { studentId } = req.params;

    const student = await Student.findById(studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const College = (await import("../models/collegeModel.js")).default;
    const college = await College.findById(student.collegeId);
    const branch = college?.branches?.id(student.branchId);
    const department = branch?.departments?.id(student.departmentId);
    if (!department?.courseId) return res.status(200).json({ subjects: [] });

    const course = await Course.findById(department.courseId);
    if (!course) return res.status(200).json({ subjects: [] });

    const year = course.years.find((y) => y.label === `Year ${student.currentYearNumber}`)
      || course.years[student.currentYearNumber - 1];
    const semester = year?.semesters?.[student.currentSemesterNumber - 1];
    if (!semester) return res.status(200).json({ subjects: [] });

    const UnitUnlock = (await import("../models/unitUnlockModel.js")).default;
    const unlocks = await UnitUnlock.find({ batchId: student.batchId, status: "Active" });
    const unlockedSubjectIds = new Set(unlocks.map((u) => String(u.subjectId)));

    const progresses = await StudentSubjectProgress.find({
      studentId: student._id,
      subjectId: { $in: semester.subjects.map((s) => s._id) },
    });
    const progressBySubject = new Map(progresses.map((p) => [String(p.subjectId), p]));

    const subjects = [];
    for (const subject of semester.subjects) {
      if (!unlockedSubjectIds.has(String(subject._id))) continue;

      const progress = progressBySubject.get(String(subject._id));

      // const units = subject.units.map((u, idx) => {
      //   const unitOrder = idx + 1;
      //   const unitProgress = progress?.units.find((up) => up.unitOrder === unitOrder);
      //   const attempts = unitProgress?.attempts || [];
      //   const lastAttempt = attempts[attempts.length - 1] || null;

      //   return {

      const units = subject.units.map((u, idx) => {
        const unitOrder = idx + 1;
        const unitProgress = progress?.units.find((up) => up.unitOrder === unitOrder);
        const attempts = unitProgress?.attempts || [];
        const lastAttempt = attempts[attempts.length - 1] || null;

        // Build a full per-attempt summary (newest first) with the WHY.
        const attemptSummaries = attempts
          .filter((a) => a.status !== "InProgress" || a.submittedAt)
          .map((a) => {
            const totalMarks = a.totalMarks ?? 0;
            const earned =
              a.earnedMarks != null
                ? a.earnedMarks
                : (a.answers || []).reduce((s, x) => s + (x.marksAwarded || 0), 0);
            const pct =
              a.scorePercentage != null
                ? a.scorePercentage
                : totalMarks > 0 ? Math.round((earned / totalMarks) * 100) : 0;

            const cfg = a.resolvedConfig || {};
            const passMarks = cfg.passMarks ?? null;
            const passPercentage =
              passMarks != null && totalMarks > 0
                ? Math.round((passMarks / totalMarks) * 100)
                : cfg.passPercentage ?? 80;
            const requiredMarks = passMarks ?? Math.ceil((totalMarks * passPercentage) / 100);

            const isPending = a.status === "PendingApproval";
            // const provisionalPassed = pct >= passPercentage;
            const outcome = isPending ? "pending" : a.passed ? "passed" : "failed";

            // Why did it end?
            let endReason = "submitted";
            if (a.status === "InProgress") endReason = "abandoned";
            else if (a.autoSubmitted) endReason = "auto_submitted";

            // Weak topics for this attempt
            const topicTally = {};
            for (const ans of a.answers || []) {
              if (!ans.topic) continue; // untagged questions don't belong to a "topic"
              const t = ans.topic;
              topicTally[t] = topicTally[t] || { wrong: 0, total: 0 };
              topicTally[t].total += 1;
              const lost = ans.isCorrect === false || (ans.marksAwarded ?? 0) === 0;
              if (lost) topicTally[t].wrong += 1;
            }
            const weakTopics = Object.entries(topicTally)
              .filter(([, v]) => v.wrong > 0)
              .map(([topic, v]) => ({ topic, wrong: v.wrong, total: v.total }))
              .sort((x, y) => y.wrong / y.total - x.wrong / x.total)
              .slice(0, 3);

            return {
              attemptId: a._id,
              attemptNumber: a.attemptNumber,
              status: a.status,
              outcome,
              scorePercentage: isPending ? null : pct,
  earnedMarks: isPending ? null : earned,
              totalMarks,
              passPercentage,
              requiredMarks,
              shortByMarks: isPending ? null : Math.max(0, requiredMarks - earned),
              // provisionalPassed: isPending ? provisionalPassed : null,
              provisionalPassed: null,
              endReason,
              submittedAt: a.submittedAt,
              // weakTopics,
              weakTopics: isPending ? [] : weakTopics,
            };
          })
          .reverse(); // newest first

        // Overall improvement areas across ALL attempts of this unit
        const overallTally = {};
        for (const a of attempts) {
          if (a.status === "PendingApproval" || a.status === "InProgress") continue;
          // skip attempts where nothing was answered (abandoned / auto-exited) — they'd mark everything "missed"
          const answeredAny = (a.answers || []).some(
            (x) => (x.selectedOptionIds || []).length > 0 || (x.writtenAnswer || "").trim() !== ""
          );
          if (!answeredAny) continue;
          for (const ans of a.answers || []) {
            if (!ans.topic) continue;
            const t = ans.topic;
            overallTally[t] = overallTally[t] || { wrong: 0, total: 0 };
            overallTally[t].total += 1;
            if (ans.isCorrect === false || (ans.marksAwarded ?? 0) === 0) overallTally[t].wrong += 1;
          }
        }
        const improvementAreas = Object.entries(overallTally)
          .filter(([, v]) => v.wrong > 0)
          .map(([topic, v]) => ({ topic, errorRate: Math.round((v.wrong / v.total) * 100), wrong: v.wrong, total: v.total }))
          .sort((x, y) => y.errorRate - x.errorRate)
          .slice(0, 4);

          const finalizedScores = attempts
  .filter((a) => a.status !== "InProgress" && a.status !== "PendingApproval" && a.scorePercentage != null)
  .map((a) => a.scorePercentage);

        return {
          unitId: u._id,
          unitOrder,
          name: u.name,
          unlocked: !!unitProgress?.unlocked,
          completed: !!unitProgress?.completed,
          // bestScorePercentage: unitProgress?.bestScorePercentage ?? 0,
          bestScorePercentage: finalizedScores.length ? Math.max(...finalizedScores) : 0,
          attemptCount: attempts.length,
          attempts: attemptSummaries,
          improvementAreas,
          lastAttempt: lastAttempt
            ? {
                attemptId: lastAttempt._id,
                attemptNumber: lastAttempt.attemptNumber,
                status: lastAttempt.status,
                scorePercentage: lastAttempt.scorePercentage,
                passed: lastAttempt.passed,
                submittedAt: lastAttempt.submittedAt,
              }
            : null,
        };
      }).filter((u) => u.unlocked);

      if (units.length > 0) {
        subjects.push({
          subjectId: subject._id,
          code: subject.code,
          name: subject.name,
          units,
        });
      }
    }

    return res.status(200).json({ subjects });
  } catch (error) {
    console.error("GET STUDENT ASSESSMENT OVERVIEW ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/student-progress/my-alerts
// Student: how many teacher-reviewed attempts has the logged-in student not opened yet?
export const getMyUnseenReviews = async (req, res) => {
  try {
    const student = await Student.findOne({ userId: req.authUser?.userId }).select("_id");
    if (!student) return res.status(200).json({ count: 0 });

    const rows = await StudentSubjectProgress.aggregate([
      { $match: { studentId: student._id } },
      { $unwind: "$units" },
      { $unwind: "$units.attempts" },
      { $match: { "units.attempts.status": "Approved", "units.attempts.reviewedAt": { $ne: null }, "units.attempts.resultSeenAt": null } },
      { $count: "count" },
    ]);
    return res.status(200).json({ count: rows[0]?.count || 0 });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// Student: opening a reviewed result marks it as seen (idempotent, only the owner can do this).
export const markAttemptResultSeen = async (req, res) => {
  try {
    const { studentId, subjectId, attemptId } = req.params;
    const student = await Student.findById(studentId).select("userId");
    if (!student) return res.status(404).json({ message: "Student not found" });
    if (String(student.userId) !== String(req.authUser?.userId)) {
      return res.status(403).json({ message: "Not allowed" });
    }

    await StudentSubjectProgress.updateOne(
      { studentId, subjectId },
      { $set: { "units.$[].attempts.$[a].resultSeenAt": new Date() } },
      { arrayFilters: [{ "a._id": new mongoose.Types.ObjectId(attemptId), "a.status": "Approved", "a.resultSeenAt": null }] }
    );
    return res.status(200).json({ ok: true });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

export const getMyAlerts = async (req, res) => {
  try {
    const uid = String(req.authUser?.userId);
    const alerts = await SecurityAlert.find({ notifiedRoles: uid }).sort({ createdAt: -1 }).limit(20);
    return res.status(200).json(alerts);
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};