import Assessment from "../models/assessmentModel.js";
import Course from "../models/courseModel.js";
import User from "../models/userModel.js";
import SecurityAlert from "../models/securityAlertModel.js";
import { notifyAssessmentPublished } from "../utils/learningNotify.js";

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

// Confirms the subjectId/unitId actually exist inside the Course's
// embedded Year -> Semester -> Subject -> Unit tree, and returns the
// matched subdocuments for convenience.
function locateSubjectAndUnit(course, yearNumber, semesterNumber, subjectId, unitId) {
  const year = course.years.find((y) => y.label === `Year ${yearNumber}`) || course.years[yearNumber - 1];
  if (!year) return {};
  const semester = year.semesters[semesterNumber - 1];
  if (!semester) return { year };
  const subject = semester.subjects.id(subjectId);
  if (!subject) return { year, semester };
  if (!unitId) return { year, semester, subject };
  const unit = subject.units.id(unitId);
  return { year, semester, subject, unit };
}

// POST /api/assessments
// Body: { type, courseId, yearNumber, semesterNumber, subjectId, unitId,
//         title, passPercentage, maxAttempts, timeLimitMinutes, userId }
// Creates an empty (Draft) assessment shell. Questions are added separately.
export const createAssessment = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const { type, courseId, yearNumber, semesterNumber, subjectId, unitId, title, passPercentage, passMarks, marksBreakdown, maxAttempts, timeLimitMinutes } = req.body;

    if (!["Unit", "Final"].includes(type)) return res.status(400).json({ message: "type must be 'Unit' or 'Final'" });
    if (!title?.trim()) return res.status(400).json({ message: "title is required" });
    if (type === "Unit" && !unitId) return res.status(400).json({ message: "unitId is required for a Unit assessment" });
    if (type === "Final") return res.status(400).json({ message: "Final assessments are created via POST /api/assessments/final/setup" });

    const course = await Course.findById(courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    const { subject, unit } = locateSubjectAndUnit(course, yearNumber, semesterNumber, subjectId, unitId);
    if (!subject) return res.status(404).json({ message: "Subject not found" });
    if (type === "Unit" && !unit) return res.status(404).json({ message: "Unit not found" });

    if (type === "Unit") {
      const existing = await Assessment.findOne({ subjectId, unitId, type: "Unit" });
      if (existing) return res.status(409).json({ message: "A Unit assessment already exists for this unit" });
    } else {
      const existing = await Assessment.findOne({ subjectId, type: "Final" });
      if (existing) return res.status(409).json({ message: "A Final assessment already exists for this subject" });
    }

    const assessment = await Assessment.create({
      type,
      courseId,
      yearNumber,
      semesterNumber,
      subjectId,
      unitId: type === "Unit" ? unitId : null,
      title: title.trim(),
      passPercentage: passPercentage ?? 80,
      passMarks: passMarks ?? null,
      marksBreakdown: Array.isArray(marksBreakdown) ? marksBreakdown : [],
      maxAttempts: maxAttempts ?? null,
      timeLimitMinutes: timeLimitMinutes ?? null,
      userId,
    });
    return res.status(201).json(assessment);
  } catch (error) {
    console.error("CREATE ASSESSMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/assessments?subjectId=&unitId=&type=
export const getAssessments = async (req, res) => {
  try {
    const filter = {};
    if (req.query.subjectId) filter.subjectId = req.query.subjectId;
    if (req.query.unitId) filter.unitId = req.query.unitId;
    if (req.query.type) filter.type = req.query.type;

    const assessments = await Assessment.find(filter).sort({ createdAt: -1 });
    return res.status(200).json(assessments);
  } catch (error) {
    console.error("GET ASSESSMENTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/assessments/:assessmentId
export const getAssessmentById = async (req, res) => {
  try {
    const assessment = await Assessment.findById(req.params.assessmentId);
    if (!assessment) return res.status(404).json({ message: "Assessment not found" });
    return res.status(200).json(assessment);
  } catch (error) {
    console.error("GET ASSESSMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/assessments/:assessmentId
// Body: { title, passPercentage, maxAttempts, timeLimitMinutes, status, questionSourcing, userId }
export const updateAssessment = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const assessment = await Assessment.findById(req.params.assessmentId);
    if (!assessment) return res.status(404).json({ message: "Assessment not found" });

    const { title, passPercentage, passMarks, marksBreakdown, maxAttempts, timeLimitMinutes, status, questionSourcing } = req.body;

    if (title !== undefined) assessment.title = title.trim();
if (passPercentage !== undefined) assessment.passPercentage = passPercentage;
if (passMarks !== undefined) assessment.passMarks = passMarks;
if (marksBreakdown !== undefined) assessment.marksBreakdown = Array.isArray(marksBreakdown) ? marksBreakdown : [];
if (maxAttempts !== undefined) assessment.maxAttempts = maxAttempts;
if (timeLimitMinutes !== undefined) assessment.timeLimitMinutes = timeLimitMinutes;
if (questionSourcing !== undefined) assessment.questionSourcing = questionSourcing;

    if (status !== undefined) {
      if (!["Draft", "Published"].includes(status)) return res.status(400).json({ message: "Invalid status" });
      if (status === "Published" && assessment.questions.length === 0) {
        return res.status(400).json({ message: "Cannot publish an assessment with no questions" });
      }
      var justPublished = status === "Published" && assessment.status !== "Published";
      assessment.status = status;
    }

    await assessment.save();
    if (justPublished) notifyAssessmentPublished({ title: assessment.title, type: assessment.type, actingUserId: req.authUser?.userId });
    return res.status(200).json(assessment);
  } catch (error) {
    console.error("UPDATE ASSESSMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/assessments/:assessmentId
export const deleteAssessment = async (req, res) => {
  try {
    const assessment = await Assessment.findById(req.params.assessmentId);
    if (!assessment) return res.status(404).json({ message: "Assessment not found" });
    if (assessment.status === "Published") {
      return res.status(409).json({ message: "Cannot delete a published assessment; unpublish it first" });
    }
    await Assessment.findByIdAndDelete(req.params.assessmentId);
    return res.status(200).json({ message: "Assessment deleted" });
  } catch (error) {
    console.error("DELETE ASSESSMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/assessments/:assessmentId/questions
// Body: { type, prompt, options: [{text, isCorrect}], marks, topic, explanation, userId }
export const addQuestion = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const assessment = await Assessment.findById(req.params.assessmentId);
    if (!assessment) return res.status(404).json({ message: "Assessment not found" });

    const { type, prompt, options, marks, topic, explanation } = req.body;
    if (!prompt?.trim()) return res.status(400).json({ message: "prompt is required" });
    if (!Array.isArray(options) || options.length < 2) return res.status(400).json({ message: "At least 2 options are required" });
    if (!options.some((o) => o.isCorrect)) return res.status(400).json({ message: "At least one option must be marked correct" });

    assessment.questions.push({
      type: type || "MCQ",
      prompt: prompt.trim(),
      options,
      marks: marks ?? 1,
      topic,
      explanation,
      userId,
    });

    await assessment.save();
    return res.status(201).json(assessment);
  } catch (error) {
    console.error("ADD QUESTION ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/assessments/:assessmentId/questions/:questionId
export const updateQuestion = async (req, res) => {
  try {
    const assessment = await Assessment.findById(req.params.assessmentId);
    if (!assessment) return res.status(404).json({ message: "Assessment not found" });

    const question = assessment.questions.id(req.params.questionId);
    if (!question) return res.status(404).json({ message: "Question not found" });

    const { type, prompt, options, marks, topic, explanation } = req.body;
    if (type !== undefined) question.type = type;
    if (prompt !== undefined) question.prompt = prompt.trim();
    if (options !== undefined) {
      if (!Array.isArray(options) || options.length < 2) return res.status(400).json({ message: "At least 2 options are required" });
      question.options = options;
    }
    if (marks !== undefined) question.marks = marks;
    if (topic !== undefined) question.topic = topic;
    if (explanation !== undefined) question.explanation = explanation;

    await assessment.save();
    return res.status(200).json(assessment);
  } catch (error) {
    console.error("UPDATE QUESTION ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/assessments/:assessmentId/questions/:questionId
export const deleteQuestion = async (req, res) => {
  try {
    const assessment = await Assessment.findById(req.params.assessmentId);
    if (!assessment) return res.status(404).json({ message: "Assessment not found" });

    const question = assessment.questions.id(req.params.questionId);
    if (!question) return res.status(404).json({ message: "Question not found" });

    question.deleteOne();
    await assessment.save();
    return res.status(200).json(assessment);
  } catch (error) {
    console.error("DELETE QUESTION ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/assessments/:assessmentId/questions/bulk-replace
// Body: { questions: [{marks, prompt}], userId }
// DESTRUCTIVE — wipes assessment.questions entirely and replaces with the
// new set. Frontend must gate this behind a confirm dialog
// ("This will replace all N existing questions — continue?") since this
// is the actual write step after the teacher has reviewed the
// extract-preview output. Every extracted question becomes type "Written"
// (no options/correct-answer data exists in the source file), so any
// attempt drawing from these lands in the PendingApproval grading flow.
export const bulkReplaceQuestions = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const assessment = await Assessment.findById(req.params.assessmentId);
    if (!assessment) return res.status(404).json({ message: "Assessment not found" });

    const { questions } = req.body;
    if (!Array.isArray(questions) || questions.length === 0) {
      return res.status(400).json({ message: "questions must be a non-empty array" });
    }

    const previousCount = assessment.questions.length;

    // const newQuestions = questions.map((q) => {
    //   if (!q.prompt?.trim()) throw Object.assign(new Error("Every question needs a prompt"), { statusCode: 400 });
    //   if (q.marks == null || q.marks < 0) throw Object.assign(new Error("Every question needs a valid marks value"), { statusCode: 400 });
    //   return {
    //     type: "Written",
    //     prompt: q.prompt.trim(),
    //     options: [],
    //     marks: q.marks,
    //     userId,
    //   };
    // });

    // controllers/assessmentController.js — bulkReplaceQuestions, replace the newQuestions mapping

const newQuestions = questions.map((q) => {
  if (!q.prompt?.trim()) throw Object.assign(new Error("Every question needs a prompt"), { statusCode: 400 });
  if (q.marks == null || q.marks < 0) throw Object.assign(new Error("Every question needs a valid marks value"), { statusCode: 400 });

  if (q.type === "MCQ") {
    if (!Array.isArray(q.options) || q.options.length < 2) {
      throw Object.assign(new Error(`MCQ question "${q.prompt.slice(0, 40)}..." needs at least 2 options`), { statusCode: 400 });
    }
    if (!q.options.some((o) => o.isCorrect)) {
      throw Object.assign(new Error(`MCQ question "${q.prompt.slice(0, 40)}..." has no correct option marked`), { statusCode: 400 });
    }
    return {
      type: "MCQ",
      prompt: q.prompt.trim(),
      options: q.options.map((o) => ({ text: o.text.trim(), isCorrect: !!o.isCorrect })),
      marks: q.marks,
      userId,
    };
  }

  return {
    type: "Written",
    prompt: q.prompt.trim(),
    options: [],
    marks: q.marks,
    userId,
  };
});

    assessment.questions = newQuestions;
    await assessment.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} regenerated the question bank for assessment "${assessment.title}" — replaced ${previousCount} question(s) with ${newQuestions.length}.`,
    });

    return res.status(200).json(assessment);
  } catch (error) {
    if (error.statusCode === 400) return res.status(400).json({ message: error.message });
    console.error("BULK REPLACE QUESTIONS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};