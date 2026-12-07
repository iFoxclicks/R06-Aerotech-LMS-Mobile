import fs from "fs/promises";
import fsSync from "fs";
import path from "path";
import Course from "../models/courseModel.js";
import Teacher from "../models/teacherModel.js";
import User from "../models/userModel.js";
import SecurityAlert from "../models/securityAlertModel.js";
import QuestionBankSubmission, { KINDS, LEVELS } from "../models/questionBankSubmissionModel.js";
import { resolveTeacher } from "../utils/teacherPlacements.js";

const DRAFT_TYPES = ["Written", "MCQ", "TrueFalse"];

/* ----------------------------- helpers ----------------------------- */

const absFromUrl = (fileUrl) => path.join(process.cwd(), String(fileUrl || "").replace(/^\/+/, ""));

async function removeFile(fileUrl) {
  if (!fileUrl) return;
  try {
    await fs.unlink(absFromUrl(fileUrl));
  } catch (err) {
    if (err.code !== "ENOENT") console.error("Failed to delete file:", err.message);
  }
}

async function moveFile(src, dest) {
  try {
    await fs.rename(src, dest);
  } catch (err) {
    if (err.code === "EXDEV") {
      await fs.copyFile(src, dest);
      await fs.unlink(src);
    } else {
      throw err;
    }
  }
}

// Hide the storage path from clients; expose a simple flag instead.
function toClient(doc) {
  const o = doc.toObject ? doc.toObject() : { ...doc };
  o.hasFile = Boolean(o.fileUrl);
  delete o.fileUrl;
  return o;
}

async function alertMasters(actingUser, message) {
  try {
    const masters = await User.find({ $or: [{ role: "master" }, { roles: "master" }] }).select("_id");
    await SecurityAlert.create({
      role: actingUser.role,
      userId: actingUser._id,
      name: actingUser.name,
      message,
      notifiedRoles: masters.map((m) => m._id.toString()),
    });
  } catch (e) {
    console.error("alertMasters error:", e.message);
  }
}

// Per-user notification (same pattern as the material approvals: notifiedRoles holds the user id)
async function alertUser(targetUserId, actingUser, message) {
  try {
    await SecurityAlert.create({
      role: actingUser.role,
      userId: actingUser._id,
      name: actingUser.name,
      message,
      notifiedRoles: [String(targetUserId)],
    });
  } catch (e) {
    console.error("alertUser error:", e.message);
  }
}

function findSubject(course, subjectId) {
  return course.years
    .flatMap((y) => y.semesters)
    .flatMap((s) => s.subjects)
    .find((sub) => String(sub._id) === String(subjectId));
}

// A teacher may only submit for subjects they actually teach.
function teacherTeachesSubject(teacher, subjectName) {
  const target = String(subjectName || "").trim().toLowerCase();
  if (!target) return false;
  if ((teacher.subjectsTaught || []).some((s) => String(s).trim().toLowerCase() === target)) return true;
  return (teacher.timetableHistory || []).some((entry) =>
    (entry.slots || []).some((slot) => String(slot.subject || "").trim().toLowerCase() === target)
  );
}

const fileTypeOf = (file) => (file.mimetype === "application/pdf" ? "PDF" : "Document");
const sizeLabel = (bytes) => `${(bytes / (1024 * 1024)).toFixed(1)} MB`;

// Validates the editor state sent with a drafted question bank and works out the
// numbers the reviewer sees. Returns { error } or { draft, stats, kind, difficulty }.
function analyseDraft(raw) {
  let draft;
  try {
    draft = typeof raw === "string" ? JSON.parse(raw) : raw;
  } catch {
    return { error: "The drafted question bank could not be read. Please try again." };
  }
  const sections = draft?.sections;
  if (!Array.isArray(sections) || sections.length === 0) return { error: "Add at least one section with questions." };

  const stats = { totalQuestions: 0, totalMarks: 0, difficulty: { Easy: 0, Medium: 0, Hard: 0 }, sections: [] };
  let allAnswered = true;

  for (const [si, s] of sections.entries()) {
    const label = `Section ${si + 1}`;
    if (!DRAFT_TYPES.includes(s.type)) return { error: `${label}: unknown question type.` };
    const marks = Number(s.marks);
    if (!Number.isFinite(marks) || marks <= 0 || marks > 100) return { error: `${label}: marks must be between 1 and 100.` };
    if (!Array.isArray(s.questions) || s.questions.length === 0) return { error: `${label}: add at least one question.` };

    for (const [qi, q] of s.questions.entries()) {
      const where = `${label}, question ${qi + 1}`;
      if (!String(q.prompt || "").trim()) return { error: `${where}: the question is empty.` };
      if (s.type === "Written" && s.eitherOr && !String(q.promptB || "").trim()) return { error: `${where}: option (b) is empty.` };
      if (s.type === "MCQ") {
        const opts = Array.isArray(q.options) ? q.options : [];
        if (opts.length < 2 || opts.length > 4) return { error: `${where}: an MCQ needs 2 to 4 options.` };
        if (opts.some((o) => !String(o.text || "").trim())) return { error: `${where}: an option is empty.` };
        if (opts.filter((o) => o.isCorrect).length !== 1) return { error: `${where}: mark exactly one correct option.` };
      }
      if (s.type === "TrueFalse" && typeof q.answer !== "boolean") return { error: `${where}: choose True or False as the answer.` };
      const level = LEVELS.includes(q.difficulty) && q.difficulty !== "Mixed" ? q.difficulty : "Medium";
      stats.difficulty[level] += 1;
    }

    if (s.type === "Written") allAnswered = false;
    stats.totalQuestions += s.questions.length;
    stats.totalMarks += s.questions.length * marks;
    stats.sections.push({ type: s.type, marks, count: s.questions.length, eitherOr: Boolean(s.eitherOr) });
  }

  const present = Object.entries(stats.difficulty).filter(([, n]) => n > 0);
  const difficulty = present.length === 1 ? present[0][0] : "Mixed";
  return { draft, stats, kind: allAnswered ? "With Answers" : "Questions Only", difficulty };
}

// Resolve + authorise the unit a teacher is submitting to.
async function resolveTarget({ teacher, courseId, subjectId, unitId }) {
  const course = await Course.findById(courseId);
  if (!course) return { status: 404, message: "Course not found." };
  const subject = findSubject(course, subjectId);
  if (!subject) return { status: 404, message: "Subject not found in this course." };
  if (!teacherTeachesSubject(teacher, subject.name)) {
    return { status: 403, message: "You can only submit question banks for subjects allocated to you." };
  }
  const unit = subject.units.id(unitId);
  if (!unit) return { status: 404, message: "Unit not found." };
  return { course, subject, unit };
}

/* ----------------------------- teacher ----------------------------- */

// POST /api/question-bank-submissions
// multipart: file, courseId, subjectId, unitId, source ("Draft"|"Upload"), name, note,
//            kind + difficulty (uploads), draft (JSON string — drafts)
export const createSubmission = async (req, res) => {
  const cleanup = () => req.file && removeFile(`/uploads/qb-submissions/${req.authUser.userId}/${req.file.filename}`);
  const fail = async (status, message) => { await cleanup(); return res.status(status).json({ message }); };
  try {
    const { courseId, subjectId, unitId, source, name, note } = req.body;
    if (!req.file) return fail(400, "Please attach the question bank file.");
    if (!courseId || !subjectId || !unitId) return fail(400, "Course, subject and unit are required.");
    if (!["Draft", "Upload"].includes(source)) return fail(400, "Invalid source.");

    let kind = req.body.kind;
    let difficulty = req.body.difficulty;
    let draft = null;
    let stats;

    if (source === "Draft") {
      if (req.file.mimetype !== "application/pdf") return fail(400, "A drafted question bank is sent as a PDF.");
      const analysed = analyseDraft(req.body.draft);
      if (analysed.error) return fail(400, analysed.error);
      ({ draft, stats, kind, difficulty } = analysed);
    } else {
      if (!KINDS.includes(kind)) return fail(400, "Choose whether the file has answers or questions only.");
      if (!LEVELS.includes(difficulty)) return fail(400, "Choose a difficulty level.");
    }

    const teacher = await resolveTeacher(req.authUser.userId, req);
    const actingUser = await User.findById(req.authUser.userId);
    if (!teacher || !actingUser) return fail(404, "Teacher not found.");

    const target = await resolveTarget({ teacher, courseId, subjectId, unitId });
    if (target.status) return fail(target.status, target.message);
    const { course, subject, unit } = target;

    const sub = await QuestionBankSubmission.create({
      teacherId: teacher._id,
      userId: actingUser._id,
      teacherName: teacher.name || actingUser.name,
      collegeId: teacher.collegeId || null,
      branchId: teacher.branchId || null,
      courseId: course._id,
      courseName: `${course.degreeType} - ${course.name}`,
      subjectId: subject._id,
      subjectCode: subject.code,
      subjectName: subject.name,
      unitId: unit._id,
      unitName: unit.name,
      source,
      kind,
      difficulty,
      type: fileTypeOf(req.file),
      name: (name || req.file.originalname).trim(),
      size: sizeLabel(req.file.size),
      mimeType: req.file.mimetype,
      fileUrl: `/uploads/qb-submissions/${req.authUser.userId}/${req.file.filename}`,
      note: note?.trim() || "",
      draft,
      ...(stats ? { stats } : {}),
    });

    await alertMasters(
      actingUser,
      `${actingUser.name} submitted a question bank "${sub.name}" for approval — ${subject.code || subject.name}, unit "${unit.name}".`
    );
    return res.status(201).json(toClient(sub));
  } catch (error) {
    await cleanup();
    console.error("CREATE QB SUBMISSION ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/question-bank-submissions/mine?subjectId=
export const getMySubmissions = async (req, res) => {
  try {
    const filter = { userId: req.authUser.userId };
    if (req.query.subjectId) filter.subjectId = req.query.subjectId;
    const list = await QuestionBankSubmission.find(filter).sort({ createdAt: -1 });
    return res.status(200).json(list.map(toClient));
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/question-bank-submissions/:id  (multipart, optional file; name, note, kind, difficulty, draft)
// Teacher fixes what the master asked for and sends it back for review.
export const resubmitSubmission = async (req, res) => {
  const cleanup = () => req.file && removeFile(`/uploads/qb-submissions/${req.authUser.userId}/${req.file.filename}`);
  const fail = async (status, message) => { await cleanup(); return res.status(status).json({ message }); };
  try {
    const sub = await QuestionBankSubmission.findById(req.params.id);
    if (!sub || String(sub.userId) !== String(req.authUser.userId)) return fail(404, "Submission not found.");
    if (sub.status !== "Correction Requested") return fail(409, "Only submissions that need correction can be resubmitted.");

    const { name, note } = req.body;

    if (sub.source === "Draft" && req.body.draft) {
      if (!req.file || req.file.mimetype !== "application/pdf") return fail(400, "Attach the regenerated PDF with your edited draft.");
      const analysed = analyseDraft(req.body.draft);
      if (analysed.error) return fail(400, analysed.error);
      sub.draft = analysed.draft;
      sub.stats = analysed.stats;
      sub.kind = analysed.kind;
      sub.difficulty = analysed.difficulty;
      sub.markModified("draft");
    } else if (sub.source === "Upload") {
      if (KINDS.includes(req.body.kind)) sub.kind = req.body.kind;
      if (LEVELS.includes(req.body.difficulty)) sub.difficulty = req.body.difficulty;
    }

    if (req.file) {
      await removeFile(sub.fileUrl);
      sub.fileUrl = `/uploads/qb-submissions/${req.authUser.userId}/${req.file.filename}`;
      sub.size = sizeLabel(req.file.size);
      sub.mimeType = req.file.mimetype;
      sub.type = fileTypeOf(req.file);
    }
    if (name?.trim()) sub.name = name.trim();
    if (typeof note === "string") sub.note = note.trim();
    sub.status = "Pending";
    sub.resubmitCount += 1;
    await sub.save();

    const actingUser = await User.findById(req.authUser.userId);
    if (actingUser) {
      await alertMasters(actingUser, `${actingUser.name} resubmitted question bank "${sub.name}" after correction — ${sub.subjectCode || sub.subjectName}.`);
    }
    return res.status(200).json(toClient(sub));
  } catch (error) {
    await cleanup();
    console.error("RESUBMIT QB ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/question-bank-submissions/:id  (owner; not once approved)
export const deleteSubmission = async (req, res) => {
  try {
    const sub = await QuestionBankSubmission.findById(req.params.id);
    if (!sub || String(sub.userId) !== String(req.authUser.userId)) return res.status(404).json({ message: "Submission not found." });
    if (sub.status === "Approved") return res.status(409).json({ message: "An approved question bank is part of the course and can't be removed here." });
    await removeFile(sub.fileUrl);
    await sub.deleteOne();
    return res.status(200).json({ ok: true });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* ------------------------------ master ------------------------------ */

// GET /api/question-bank-submissions?status=Pending
export const listSubmissions = async (req, res) => {
  try {
    const filter = {};
    if (req.query.status) filter.status = req.query.status;
    const list = await QuestionBankSubmission.find(filter).sort({ createdAt: -1 }).limit(300);
    return res.status(200).json(list.map(toClient));
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/question-bank-submissions/counts -> { Pending, "Correction Requested", Rejected, Approved }
export const getSubmissionCounts = async (req, res) => {
  try {
    const rows = await QuestionBankSubmission.aggregate([{ $group: { _id: "$status", n: { $sum: 1 } } }]);
    const out = { Pending: 0, "Correction Requested": 0, Rejected: 0, Approved: 0 };
    rows.forEach((r) => { out[r._id] = r.n; });
    return res.status(200).json(out);
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/question-bank-submissions/:id/approve
// Copies the file into the unit's question bank (Question Bank & Assessments).
export const approveSubmission = async (req, res) => {
  let movedTo = null;
  try {
    const sub = await QuestionBankSubmission.findById(req.params.id);
    if (!sub) return res.status(404).json({ message: "Submission not found." });
    if (sub.status !== "Pending") return res.status(409).json({ message: `This submission is already ${sub.status.toLowerCase()}.` });

    const master = await User.findById(req.authUser.userId);
    if (!master) return res.status(404).json({ message: "Reviewer not found." });

    const course = await Course.findById(sub.courseId);
    if (!course) return res.status(404).json({ message: "The course no longer exists." });
    const subject = findSubject(course, sub.subjectId);
    if (!subject) return res.status(404).json({ message: "The subject no longer exists in this course." });
    const unit = subject.units.id(sub.unitId);
    if (!unit) return res.status(404).json({ message: "The unit for this question bank no longer exists." });

    const srcAbs = absFromUrl(sub.fileUrl);
    if (!fsSync.existsSync(srcAbs)) return res.status(410).json({ message: "The uploaded file is missing on the server. Ask the teacher to upload it again." });

    // Same folder layout as Course Builder question-bank uploads
    const destDir = path.join(process.cwd(), "uploads", "courses", String(course._id), "units", String(unit._id));
    await fs.mkdir(destDir, { recursive: true });
    const destAbs = path.join(destDir, path.basename(srcAbs));
    await moveFile(srcAbs, destAbs);
    movedTo = destAbs;
    const fileUrl = `/uploads/courses/${course._id}/units/${unit._id}/${path.basename(destAbs)}`;

    unit.questionBank.push({ type: sub.type, kind: sub.kind, name: sub.name, size: sub.size, fileUrl, userId: sub.userId });
    const item = unit.questionBank[unit.questionBank.length - 1];
    course.userId = master._id;
    await course.save();

    sub.status = "Approved";
    sub.fileUrl = fileUrl;
    sub.reviewNote = req.body?.note?.trim() || "";
    sub.reviewedBy = master._id;
    sub.reviewedByName = master.name;
    sub.reviewedAt = new Date();
    sub.approvedItemId = item._id;
    sub.unitName = unit.name;
    await sub.save();

    await alertUser(sub.userId, master, `Your question bank "${sub.name}" for ${sub.subjectName} (${unit.name}) was approved and is now live in the unit's question bank.`);
    return res.status(200).json(toClient(sub));
  } catch (error) {
    if (movedTo) await fs.unlink(movedTo).catch(() => {});
    console.error("APPROVE QB SUBMISSION ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

async function review(req, res, status, verb) {
  try {
    const note = req.body?.note?.trim();
    if (!note || note.length < 3) return res.status(400).json({ message: "Please write a short note for the teacher." });
    const sub = await QuestionBankSubmission.findById(req.params.id);
    if (!sub) return res.status(404).json({ message: "Submission not found." });
    if (sub.status !== "Pending") return res.status(409).json({ message: `This submission is already ${sub.status.toLowerCase()}.` });
    const master = await User.findById(req.authUser.userId);
    if (!master) return res.status(404).json({ message: "Reviewer not found." });

    sub.status = status;
    sub.reviewNote = note;
    sub.reviewedBy = master._id;
    sub.reviewedByName = master.name;
    sub.reviewedAt = new Date();
    await sub.save();

    await alertUser(sub.userId, master, `Your question bank "${sub.name}" for ${sub.subjectName} was ${verb}: ${note}`);
    return res.status(200).json(toClient(sub));
  } catch (error) {
    console.error("REVIEW QB SUBMISSION ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
}

// POST /api/question-bank-submissions/:id/reject            { note }
export const rejectSubmission = (req, res) => review(req, res, "Rejected", "rejected");
// POST /api/question-bank-submissions/:id/request-correction { note }
export const requestCorrection = (req, res) => review(req, res, "Correction Requested", "sent back for correction");

/* ------------------------------ shared ------------------------------ */

// GET /api/question-bank-submissions/:id/file  (owner teacher or master) — token via header or ?token=
export const streamSubmissionFile = async (req, res) => {
  try {
    const sub = await QuestionBankSubmission.findById(req.params.id);
    if (!sub) return res.status(404).json({ message: "Submission not found." });
    const { userId, role } = req.authUser;
    if (role !== "master" && String(sub.userId) !== String(userId)) return res.status(403).json({ message: "Not authorized" });
    if (!sub.fileUrl) return res.status(404).json({ message: "No file stored." });
    const abs = absFromUrl(sub.fileUrl);
    if (!fsSync.existsSync(abs)) return res.status(404).json({ message: "File missing on server" });
    const ext = path.extname(abs).toLowerCase();
    const inline = ext === ".pdf";
    const base = sub.name.replace(/[^\w.\- ]+/g, "_");
    res.setHeader("Content-Disposition", `${inline ? "inline" : "attachment"}; filename="${base}${path.extname(base) ? "" : ext}"`);
    return res.sendFile(abs);
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};
