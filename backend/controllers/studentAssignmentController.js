import StudentAssignment from "../models/studentAssignmentModel.js";
import StudentSubjectProgress from "../models/studentProgressModel.js";
import Student from "../models/studentModel.js";
import User from "../models/userModel.js";
import College from "../models/collegeModel.js";
import Course from "../models/courseModel.js";
import Assessment from "../models/assessmentModel.js";
import SecurityAlert from "../models/securityAlertModel.js";
import { resolveAssessmentConfig } from "../utils/resolveAssessmentConfig.js";
import { getSubjectTeacherUserIds } from "./studentProgressController.js";
import { queueAssignmentAnalysis } from "../utils/assignmentAnalysis.js";
import { notifyAssignmentEvent } from "../utils/learningNotify.js";
import { notifyUser } from "../utils/notify.js";
import fs from "fs";
import path from "path";

// The AI analysis names other students (duplicate matches) and holds the preliminary
// mark, so it is for staff only — students get the assignment without it.
function studentView(assignment) {
  const o = assignment.toObject ? assignment.toObject() : { ...assignment };
  delete o.analysis;
  return o;
}

function requireUser(req, res) {
  const userId = req.authUser?.userId || req.body.userId || req.query.userId;
  if (!userId) {
    res.status(400).json({ message: "userId is required" });
    return null;
  }
  return userId;
}

// Single source of truth for the unlock rule. finalAssessment.completed is only ever set
// when the student has passed the final assessment (which itself needs all units done),
// so every place below uses this instead of re-deriving the rule.
const isAssignmentUnlocked = (progress) => Boolean(progress?.finalAssessment?.completed);

// Ensures a StudentAssignment doc exists for a student+subject, unlocking
// it if (and only if) the subject's final assessment has been passed.
async function ensureAssignmentDoc({ studentId, courseId, yearNumber, semesterNumber, subjectId }) {
  let assignment = await StudentAssignment.findOne({ studentId, subjectId });
  if (assignment) return assignment;

  const progress = await StudentSubjectProgress.findOne({ studentId, subjectId });
  const unlocked = isAssignmentUnlocked(progress);

  assignment = await StudentAssignment.create({
    studentId,
    courseId,
    yearNumber,
    semesterNumber,
    subjectId,
    unlocked,
  });
  return assignment;
}

// GET /api/student-assignments/:studentId/subjects/:subjectId
export const getAssignment = async (req, res) => {
  try {
    const { studentId, subjectId } = req.params;
    const student = await Student.findById(studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const progress = await StudentSubjectProgress.findOne({ studentId, subjectId });
    if (!progress) return res.status(404).json({ message: "No progress record for this student/subject yet" });

    const assignment = await ensureAssignmentDoc({
      studentId,
      courseId: progress.courseId,
      yearNumber: progress.yearNumber,
      semesterNumber: progress.semesterNumber,
      subjectId,
    });

    // Keep unlocked in sync in case final assessment was completed after
    // this doc was first created.
    if (!assignment.unlocked && isAssignmentUnlocked(progress)) {
      assignment.unlocked = true;
      await assignment.save();
    }

    return res.status(200).json(req.authUser?.role === "student" ? studentView(assignment) : assignment);
  } catch (error) {
    console.error("GET ASSIGNMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// Review-queue scope: teachers only see submissions for subjects they take; master/director see all;
// students never. Placeholder docs (never submitted) are always excluded.
function reviewScope(req) {
  const role = req.authUser?.role;
  if (!["teacher", "director", "master"].includes(role)) return null;
  const filter = { submittedAt: { $ne: null } };
  if (role === "teacher") filter.teacherUserIds = req.authUser.userId;
  return filter;
}

// GET /api/student-assignments?subjectId=&status=  (teacher review queue)
export const getAssignmentsForReview = async (req, res) => {
  try {
    const filter = reviewScope(req);
    if (!filter) return res.status(403).json({ message: "Not authorized for this action" });
    if (req.query.subjectId) filter.subjectId = req.query.subjectId;
    if (req.query.status) filter.status = req.query.status;

    const assignments = await StudentAssignment.find(filter)
      .sort({ submittedAt: -1 })
      .populate({ path: "studentId", select: "roll userId", populate: { path: "userId", select: "name" } });

    return res.status(200).json(assignments);
  } catch (error) {
    console.error("GET ASSIGNMENTS FOR REVIEW ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/student-assignments/:studentId/subjects/:subjectId/submit
// Body: { fileUrl, fileName, userId }
// fileUrl/fileName come from a prior file-upload call (PDF conversion
// happens client-side or via a separate upload endpoint, same pattern as
// uploadStudentFile elsewhere in this codebase).
export const submitAssignment = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const { studentId, subjectId } = req.params;
    const { fileUrl, fileName } = req.body;
    if (!fileUrl?.trim()) return res.status(400).json({ message: "fileUrl is required" });

    const progress = await StudentSubjectProgress.findOne({ studentId, subjectId });
    if (!progress) return res.status(404).json({ message: "No progress record for this student/subject" });

    const assignment = await ensureAssignmentDoc({
      studentId,
      courseId: progress.courseId,
      yearNumber: progress.yearNumber,
      semesterNumber: progress.semesterNumber,
      subjectId,
    });

    if (!assignment.unlocked && !isAssignmentUnlocked(progress)) {
      return res.status(403).json({ message: "Assignment is locked until the final assessment is passed" });
    }
    assignment.unlocked = true;

    if (assignment.status === "Approved") {
      return res.status(409).json({ message: "This assignment is already approved" });
    }

    assignment.fileUrl = fileUrl.trim();
    assignment.fileName = fileName;
    assignment.submittedAt = new Date();
    assignment.status = "Submitted";
    assignment.history.push({ action: "Submitted", by: userId, at: new Date() });

    await assignment.save();
    notifyAssignmentEvent({ studentId, subjectName: assignment.subjectName, stage: "submitted", actingUserId: userId });
    return res.status(200).json(assignment);
  } catch (error) {
    console.error("SUBMIT ASSIGNMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/student-assignments/:assignmentId/review
// Body: { action: "Approved" | "Rejected" | "Correction Requested", remarks, userId }
export const reviewAssignment = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const { action, remarks } = req.body;
    if (!["Approved", "Rejected", "Correction Requested"].includes(action)) {
      return res.status(400).json({ message: "action must be 'Approved', 'Rejected', or 'Correction Requested'" });
    }

    const reviewer = await User.findById(userId);
    if (!reviewer) return res.status(404).json({ message: "Reviewer not found" });

    const assignment = await StudentAssignment.findById(req.params.assignmentId);
    if (!assignment) return res.status(404).json({ message: "Assignment not found" });
    if (assignment.status !== "Submitted") {
      return res.status(409).json({ message: "Only a submitted assignment can be reviewed" });
    }

    assignment.status = action;
    assignment.remarks = remarks;
    assignment.reviewedBy = userId;
    assignment.reviewedAt = new Date();
    assignment.resultSeenAt = null; 
    assignment.history.push({ action, by: userId, remarks, at: new Date() });

    await assignment.save();
    notifyAssignmentEvent({ studentId: assignment.studentId, subjectName: assignment.subjectName, stage: action, remarks, actingUserId: userId });
    return res.status(200).json(assignment);
  } catch (error) {
    console.error("REVIEW ASSIGNMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/student-assignments/:studentId/subjects/:subjectId/eligible
// Convenience check for promotion logic: is this student clear to move on
// for this subject (i.e. assignment approved)?
export const getPromotionEligibility = async (req, res) => {
  try {
    const assignment = await StudentAssignment.findOne({
      studentId: req.params.studentId,
      subjectId: req.params.subjectId,
    });
    return res.status(200).json({ eligible: assignment?.status === "Approved" });
  } catch (error) {
    console.error("GET PROMOTION ELIGIBILITY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/student-assignments/review-queue/count  (teacher nav badge)
export const getReviewQueueCount = async (req, res) => {
  try {
    const filter = reviewScope(req);
    if (!filter) return res.status(403).json({ message: "Not authorized for this action" });
    filter.status = { $in: ["Submitted", "Evaluated"] };
    const pending = await StudentAssignment.countDocuments(filter);
    return res.status(200).json({ pending });
  } catch (error) {
    console.error("GET REVIEW QUEUE COUNT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// Walks the student's college -> course tree to find the current semester's subjects.
async function loadCurrentSubjects(student) {
  const college = await College.findById(student.collegeId);
  const department = college?.branches?.id(student.branchId)?.departments?.id(student.departmentId);
  if (!department?.courseId) return [];
  const course = await Course.findById(department.courseId);
  const year = course?.years.find((y) => y.label === `Year ${student.currentYearNumber}`)
    || course?.years[student.currentYearNumber - 1];
  const semester = year?.semesters?.[student.currentSemesterNumber - 1];
  return semester?.subjects || [];
}

// GET /api/student-assignments/:studentId/overview
// One row per subject of the student's current semester: unit progress, final-assessment
// result vs. the pass mark, whether the assignment is unlocked, and the submission state.
export const getAssignmentsOverview = async (req, res) => {
  try {
    const student = await Student.findById(req.params.studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });
    if (req.authUser?.role === "student" && String(student.userId) !== String(req.authUser.userId)) {
      return res.status(403).json({ message: "Not authorized for this action" });
    }

    const subjects = await loadCurrentSubjects(student);
    const subjectIds = subjects.map((s) => s._id);

    const [progresses, assignments, finals] = await Promise.all([
      StudentSubjectProgress.find({ studentId: student._id, subjectId: { $in: subjectIds } }),
      StudentAssignment.find({ studentId: student._id, subjectId: { $in: subjectIds } }),
      Assessment.find({ subjectId: { $in: subjectIds }, type: "Final", status: "Published" }),
    ]);
    const progressBy = new Map(progresses.map((p) => [String(p.subjectId), p]));
    const assignmentBy = new Map(assignments.map((a) => [String(a.subjectId), a]));
    const finalBy = new Map(finals.map((a) => [String(a.subjectId), a]));

    const rows = await Promise.all(
      subjects.map(async (s) => {
        const progress = progressBy.get(String(s._id));
        const assignment = assignmentBy.get(String(s._id));
        const finalAssessment = finalBy.get(String(s._id));
        const config = finalAssessment
          ? await resolveAssessmentConfig(finalAssessment, {
              collegeId: student.collegeId, departmentId: student.departmentId, batchId: student.batchId,
            })
          : null;
        const totalUnits = s.units?.length || 0;
        const completedUnits = progress ? progress.units.filter((u) => u.completed).length : 0;

        return {
          subjectId: s._id,
          code: s.code,
          name: s.name,
          totalUnits,
          completedUnits,
          final: {
            configured: Boolean(finalAssessment),
            unlocked: Boolean(progress?.finalAssessment?.unlocked),
            completed: Boolean(progress?.finalAssessment?.completed),
            bestScorePercentage: progress?.finalAssessment?.bestScorePercentage || 0,
            passPercentage: config?.passPercentage ?? null,
          },
          unlocked: isAssignmentUnlocked(progress) || Boolean(assignment?.unlocked),
          assignment: assignment
            ? {
                _id: assignment._id,
                status: assignment.status,
                submittedAt: assignment.submittedAt,
                pageCount: assignment.pageCount,
                blankPageNumbers: assignment.blankPageNumbers,
                pages: assignment.pages,
                fileUrl: assignment.fileUrl,
                remarks: assignment.remarks,
                reviewedAt: assignment.reviewedAt,
                resultSeenAt: assignment.resultSeenAt,
              }
            : null,
        };
      })
    );

    return res.status(200).json({ studentId: student._id, subjects: rows });
  } catch (error) {
    console.error("GET ASSIGNMENTS OVERVIEW ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

function discardUploads(files) {
  Object.values(files || {}).flat().forEach((f) => fs.unlink(f.path, () => {}));
}

// POST /api/student-assignments/:studentId/subjects/:subjectId/upload   (multipart)
// Fields: pages[] (JPEG/PNG, in page order), pdf (optional combined PDF),
//         pageStats (JSON: [{ inkRatio, blank, width, height }] — same order as pages), fileName
// Blank pages never block the upload; they are recorded so the teacher is told about them.
export const uploadAssignment = async (req, res) => {
  const fail = (status, message) => {
    discardUploads(req.files);
    return res.status(status).json({ message });
  };
  try {
    const userId = req.authUser?.userId;
    const { studentId, subjectId } = req.params;

    const student = await Student.findById(studentId);
    if (!student) return fail(404, "Student not found");
    if (String(student.userId) !== String(userId)) return fail(403, "You can only submit your own assignment");

    const pageFiles = req.files?.pages || [];
    if (pageFiles.length === 0) return fail(400, "Add at least one page before uploading");

    const progress = await StudentSubjectProgress.findOne({ studentId, subjectId });
    if (!progress) return fail(404, "No progress record for this student/subject");
    if (!isAssignmentUnlocked(progress)) {
      return fail(403, "Assignment is locked until the final assessment is passed");
    }

    const assignment = await ensureAssignmentDoc({
      studentId, courseId: progress.courseId, yearNumber: progress.yearNumber,
      semesterNumber: progress.semesterNumber, subjectId,
    });
    if (!["Not Submitted", "Rejected", "Correction Requested"].includes(assignment.status)) {
      return fail(409, assignment.status === "Approved" || assignment.status === "Published"
        ? "This assignment is already finalised"
        : "This assignment has already been submitted and is awaiting review");
    }

    let stats = [];
    try { stats = JSON.parse(req.body.pageStats || "[]"); } catch { stats = []; }
    const num = (v, d = 0) => (Number.isFinite(Number(v)) ? Number(v) : d);

    const base = `/uploads/students/${studentId}/assignments`;
    const pages = pageFiles.map((f, i) => ({
      pageNumber: i + 1,
      imageUrl: `${base}/${f.filename}`,
      inkRatio: Math.min(1, Math.max(0, num(stats[i]?.inkRatio))),
      isBlank: Boolean(stats[i]?.blank),
      width: num(stats[i]?.width),
      height: num(stats[i]?.height),
      sizeBytes: f.size,
    }));
    const pdfFile = req.files?.pdf?.[0];

    const course = await Course.findOne({ "years.semesters.subjects._id": subjectId });
    const subjectName = course?.years.flatMap((y) => y.semesters).flatMap((s) => s.subjects)
      .find((s) => String(s._id) === String(subjectId))?.name || "Subject";

    const teacherUserIds = await getSubjectTeacherUserIds(student, subjectId, subjectName);

    assignment.subjectName = subjectName;
    assignment.pages = pages;
    assignment.pageCount = pages.length;
    assignment.blankPageNumbers = pages.filter((p) => p.isBlank).map((p) => p.pageNumber);
    assignment.teacherUserIds = teacherUserIds;
    assignment.fileUrl = pdfFile ? `${base}/${pdfFile.filename}` : pages[0].imageUrl;
    assignment.fileName = (req.body.fileName || pdfFile?.originalname || `${subjectName} assignment.pdf`).toString().trim();
    assignment.submittedAt = new Date();
    assignment.status = "Submitted";
    assignment.unlocked = true;
    assignment.remarks = undefined;
    assignment.reviewedBy = null;
    assignment.reviewedAt = null;
    assignment.analysis = { status: "Pending", queuedAt: new Date(), completedAt: null };
    assignment.history.push({ action: "Submitted", by: userId, at: new Date() });
    await assignment.save();

    // Tell the subject's teachers (shows up on their Notifications page). Never fails the upload.
    try {
      if (teacherUserIds.length > 0) {
        const user = await User.findById(student.userId).select("name");
        const studentName = user?.name || "A student";
        const blank = assignment.blankPageNumbers.length;
        const message = `${studentName} (Roll ${student.roll}) submitted the written assignment for ${subjectName} — ${pages.length} page${pages.length === 1 ? "" : "s"}${blank ? `, ${blank} blank` : ""}. Awaiting your review.`;
        await SecurityAlert.insertMany(
          teacherUserIds.map((uid) => ({ role: "teacher", userId: uid, name: studentName, message, notifiedRoles: [uid] }))
        );
        // insertMany skips the save hook that mirrors alerts to the Notification feed + push, so send that here.
        await Promise.all(
          teacherUserIds.map((uid) =>
            notifyUser(uid, { type: "assignment_update", title: "Assignment submitted", message, refType: "assignment", refId: assignment._id })
          )
        );
      }
    } catch (err) {
      console.error("NOTIFY TEACHERS (ASSIGNMENT) ERROR:", err);
    }

    notifyAssignmentEvent({ studentId, subjectName: assignment.subjectName, stage: "submitted", actingUserId: userId });

    // OCR + duplicate check + content score run in the background; never blocks or fails the upload.
    queueAssignmentAnalysis(assignment._id);

    return res.status(200).json(studentView(assignment));
  } catch (error) {
    discardUploads(req.files);
    console.error("UPLOAD ASSIGNMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/student-assignments/:assignmentId/analysis/retry
// Re-runs the AI analysis (OCR, duplicate check, content score). Staff only.
export const retryAssignmentAnalysis = async (req, res) => {
  try {
    const scope = reviewScope(req);
    if (!scope) return res.status(403).json({ message: "Not authorized for this action" });
    const assignment = await StudentAssignment.findOne({ ...scope, _id: req.params.assignmentId });
    if (!assignment) return res.status(404).json({ message: "Assignment not found" });
    if (!assignment.pages?.length) return res.status(400).json({ message: "This submission has no page images to analyse" });
    if (assignment.analysis?.status === "Running") return res.status(409).json({ message: "Analysis is already running" });

    assignment.analysis.status = "Pending";
    assignment.analysis.queuedAt = new Date();
    assignment.analysis.error = null;
    assignment.analysis.progress = 0;
    assignment.markModified("analysis");
    await assignment.save();
    queueAssignmentAnalysis(assignment._id);
    return res.status(200).json({ ok: true });
  } catch (error) {
    console.error("RETRY ASSIGNMENT ANALYSIS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};


const REVIEWED = ["Approved", "Rejected", "Correction Requested"];

// GET /api/student-assignments/my-unseen-reviews
export const getMyUnseenAssignmentReviews = async (req, res) => {
  try {
    const student = await Student.findOne({ userId: req.authUser?.userId }).select("_id");
    if (!student) return res.status(200).json({ count: 0 });
    const count = await StudentAssignment.countDocuments({
      studentId: student._id,
      status: { $in: REVIEWED },
      reviewedAt: { $ne: null },
      resultSeenAt: null,
    });
    return res.status(200).json({ count });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/student-assignments/:assignmentId/seen
export const markAssignmentResultSeen = async (req, res) => {
  try {
    const assignment = await StudentAssignment.findById(req.params.assignmentId).select("studentId");
    if (!assignment) return res.status(404).json({ message: "Assignment not found" });
    const student = await Student.findById(assignment.studentId).select("userId");
    if (!student || String(student.userId) !== String(req.authUser?.userId)) {
      return res.status(403).json({ message: "Not allowed" });
    }
    await StudentAssignment.updateOne(
      { _id: assignment._id, status: { $in: REVIEWED }, resultSeenAt: null },
      { $set: { resultSeenAt: new Date() } }
    );
    return res.status(200).json({ ok: true });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};