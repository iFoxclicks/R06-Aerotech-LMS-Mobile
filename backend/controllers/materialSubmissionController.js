import fs from "fs/promises";
import fsSync from "fs";
import path from "path";
import Course from "../models/courseModel.js";
import Teacher from "../models/teacherModel.js";
import User from "../models/userModel.js";
import SecurityAlert from "../models/securityAlertModel.js";
import MaterialSubmission from "../models/materialSubmissionModel.js";
import { convertToPdfAndCleanup } from "../utils/convertToPdf.js";
import { resolveTeacher } from "../utils/teacherPlacements.js";

const TYPES = ["Video", "PPT", "PDF", "Document"];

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

// Per-user notification (same pattern as getMyAlerts: notifiedRoles holds the user id)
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

/* ----------------------------- teacher ----------------------------- */

// POST /api/material-submissions   (multipart: file, courseId, subjectId, unitId | newUnitName, type, name, note)
export const createSubmission = async (req, res) => {
  const cleanup = () => req.file && removeFile(`/uploads/submissions/${req.authUser.userId}/${req.file.filename}`);
  try {
    const { courseId, subjectId, unitId, newUnitName, type, name, note } = req.body;
    if (!req.file) return res.status(400).json({ message: "Please choose a file to upload." });
    if (!courseId || !subjectId) { await cleanup(); return res.status(400).json({ message: "Course and subject are required." }); }
    if (!TYPES.includes(type)) { await cleanup(); return res.status(400).json({ message: "Invalid material type." }); }
    if (!unitId && !newUnitName?.trim()) { await cleanup(); return res.status(400).json({ message: "Choose a unit or enter a new unit name." }); }

    const teacher = await resolveTeacher(req.authUser.userId, req);
    const actingUser = await User.findById(req.authUser.userId);
    if (!teacher || !actingUser) { await cleanup(); return res.status(404).json({ message: "Teacher not found." }); }

    const course = await Course.findById(courseId);
    if (!course) { await cleanup(); return res.status(404).json({ message: "Course not found." }); }
    const subject = findSubject(course, subjectId);
    if (!subject) { await cleanup(); return res.status(404).json({ message: "Subject not found in this course." }); }

    if (!teacherTeachesSubject(teacher, subject.name)) {
      await cleanup();
      return res.status(403).json({ message: "You can only upload material for subjects allocated to you." });
    }

    let unit = null;
    if (unitId) {
      unit = subject.units.id(unitId);
      if (!unit) { await cleanup(); return res.status(404).json({ message: "Unit not found." }); }
    }

    const sub = await MaterialSubmission.create({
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
      unitId: unit ? unit._id : null,
      newUnitName: unit ? null : newUnitName.trim(),
      unitName: unit ? unit.name : newUnitName.trim(),
      type,
      name: (name || req.file.originalname).trim(),
      size: `${(req.file.size / (1024 * 1024)).toFixed(1)} MB`,
      mimeType: req.file.mimetype,
      fileUrl: `/uploads/submissions/${req.authUser.userId}/${req.file.filename}`,
      note: note?.trim() || "",
    });

    await alertMasters(
      actingUser,
      `${actingUser.name} submitted ${type} "${sub.name}" for approval — ${subject.code || subject.name}, ${sub.newUnitName ? `new unit "${sub.unitName}"` : `unit "${sub.unitName}"`}.`
    );
    return res.status(201).json(toClient(sub));
  } catch (error) {
    await cleanup();
    console.error("CREATE SUBMISSION ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/material-submissions/mine?subjectId=
export const getMySubmissions = async (req, res) => {
  try {
    const filter = { userId: req.authUser.userId };
    if (req.query.subjectId) filter.subjectId = req.query.subjectId;
    const list = await MaterialSubmission.find(filter).sort({ createdAt: -1 });
    return res.status(200).json(list.map(toClient));
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/material-submissions/:id   (multipart, optional file; name, note)
// Teacher fixes what the master asked for and sends it back for review.
export const resubmitSubmission = async (req, res) => {
  const cleanup = () => req.file && removeFile(`/uploads/submissions/${req.authUser.userId}/${req.file.filename}`);
  try {
    const sub = await MaterialSubmission.findById(req.params.id);
    if (!sub || String(sub.userId) !== String(req.authUser.userId)) { await cleanup(); return res.status(404).json({ message: "Submission not found." }); }
    if (sub.status !== "Correction Requested") {
      await cleanup();
      return res.status(409).json({ message: "Only submissions that need correction can be resubmitted." });
    }
    const { name, note, type } = req.body;
    if (req.file) {
      await removeFile(sub.fileUrl);
      sub.fileUrl = `/uploads/submissions/${req.authUser.userId}/${req.file.filename}`;
      sub.size = `${(req.file.size / (1024 * 1024)).toFixed(1)} MB`;
      sub.mimeType = req.file.mimetype;
      if (TYPES.includes(type)) sub.type = type;
    }
    if (name?.trim()) sub.name = name.trim();
    if (typeof note === "string") sub.note = note.trim();
    sub.status = "Pending";
    sub.resubmitCount += 1;
    await sub.save();

    const actingUser = await User.findById(req.authUser.userId);
    if (actingUser) await alertMasters(actingUser, `${actingUser.name} resubmitted ${sub.type} "${sub.name}" after correction — ${sub.subjectCode || sub.subjectName}.`);
    return res.status(200).json(toClient(sub));
  } catch (error) {
    await cleanup();
    console.error("RESUBMIT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/material-submissions/:id  (owner; not once approved)
export const deleteSubmission = async (req, res) => {
  try {
    const sub = await MaterialSubmission.findById(req.params.id);
    if (!sub || String(sub.userId) !== String(req.authUser.userId)) return res.status(404).json({ message: "Submission not found." });
    if (sub.status === "Approved") return res.status(409).json({ message: "Approved material is part of the course and can't be removed here." });
    await removeFile(sub.fileUrl);
    await sub.deleteOne();
    return res.status(200).json({ ok: true });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* ------------------------------ master ------------------------------ */

// GET /api/material-submissions?status=Pending
export const listSubmissions = async (req, res) => {
  try {
    const filter = {};
    if (req.query.status) filter.status = req.query.status;
    const list = await MaterialSubmission.find(filter).sort({ createdAt: -1 }).limit(300);
    return res.status(200).json(list.map(toClient));
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/material-submissions/counts  -> { Pending, "Correction Requested", Rejected, Approved }
export const getSubmissionCounts = async (req, res) => {
  try {
    const rows = await MaterialSubmission.aggregate([{ $group: { _id: "$status", n: { $sum: 1 } } }]);
    const out = { Pending: 0, "Correction Requested": 0, Rejected: 0, Approved: 0 };
    rows.forEach((r) => { out[r._id] = r.n; });
    return res.status(200).json(out);
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/material-submissions/:id/approve
// Copies the file into the course unit (creating the unit if the teacher proposed one).
export const approveSubmission = async (req, res) => {
  let movedTo = null;
  try {
    const sub = await MaterialSubmission.findById(req.params.id);
    if (!sub) return res.status(404).json({ message: "Submission not found." });
    if (sub.status !== "Pending") return res.status(409).json({ message: `This submission is already ${sub.status.toLowerCase()}.` });

    const master = await User.findById(req.authUser.userId);
    if (!master) return res.status(404).json({ message: "Reviewer not found." });

    const course = await Course.findById(sub.courseId);
    if (!course) return res.status(404).json({ message: "The course no longer exists." });
    const subject = findSubject(course, sub.subjectId);
    if (!subject) return res.status(404).json({ message: "The subject no longer exists in this course." });

    // Resolve / create the unit
    let unit = sub.unitId ? subject.units.id(sub.unitId) : null;
    if (!unit && sub.newUnitName) {
      unit = subject.units.find((u) => u.name.trim().toLowerCase() === sub.newUnitName.trim().toLowerCase()) || null;
      if (!unit) {
        subject.units.push({ name: sub.newUnitName.trim(), materials: [], userId: sub.userId });
        unit = subject.units[subject.units.length - 1];
      }
    }
    if (!unit) return res.status(404).json({ message: "The unit for this material no longer exists." });

    const srcAbs = absFromUrl(sub.fileUrl);
    if (!fsSync.existsSync(srcAbs)) return res.status(410).json({ message: "The uploaded file is missing on the server. Ask the teacher to upload it again." });

    // Move into the course folder (same layout as Course Builder uploads)
    const destDir = path.join(process.cwd(), "uploads", "courses", String(course._id), "units", String(unit._id));
    await fs.mkdir(destDir, { recursive: true });
    let destAbs = path.join(destDir, path.basename(srcAbs));
    await moveFile(srcAbs, destAbs);
    movedTo = destAbs;
    if (sub.type === "PPT" || sub.type === "Document") {
      destAbs = await convertToPdfAndCleanup(destAbs, destDir);
      movedTo = destAbs;
    }
    const fileUrl = `/uploads/courses/${course._id}/units/${unit._id}/${path.basename(destAbs)}`;

    unit.materials.push({ type: sub.type, name: sub.name, size: sub.size, fileUrl, userId: sub.userId });
    const material = unit.materials[unit.materials.length - 1];
    course.userId = master._id;
    await course.save();

    sub.status = "Approved";
    sub.fileUrl = fileUrl;
    sub.reviewNote = req.body?.note?.trim() || "";
    sub.reviewedBy = master._id;
    sub.reviewedByName = master.name;
    sub.reviewedAt = new Date();
    sub.approvedUnitId = unit._id;
    sub.approvedMaterialId = material._id;
    sub.unitId = unit._id;
    sub.unitName = unit.name;
    await sub.save();

    await alertUser(sub.userId, master, `Your ${sub.type} "${sub.name}" for ${sub.subjectName} (${unit.name}) was approved and is now live in the course.`);
    return res.status(200).json(toClient(sub));
  } catch (error) {
    if (movedTo) await fs.unlink(movedTo).catch(() => {});
    console.error("APPROVE SUBMISSION ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

async function review(req, res, status, verb) {
  try {
    const note = req.body?.note?.trim();
    if (!note || note.length < 3) return res.status(400).json({ message: "Please write a short note for the teacher." });
    const sub = await MaterialSubmission.findById(req.params.id);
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

    await alertUser(sub.userId, master, `Your ${sub.type} "${sub.name}" for ${sub.subjectName} was ${verb}: ${note}`);
    return res.status(200).json(toClient(sub));
  } catch (error) {
    console.error("REVIEW SUBMISSION ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
}

// POST /api/material-submissions/:id/reject            { note }
export const rejectSubmission = (req, res) => review(req, res, "Rejected", "rejected");
// POST /api/material-submissions/:id/request-correction { note }
export const requestCorrection = (req, res) => review(req, res, "Correction Requested", "sent back for correction");

/* ------------------------------ shared ------------------------------ */

// GET /api/material-submissions/:id/file  (owner teacher or master) — token via header or ?token=
export const streamSubmissionFile = async (req, res) => {
  try {
    const sub = await MaterialSubmission.findById(req.params.id);
    if (!sub) return res.status(404).json({ message: "Submission not found." });
    const { userId, role } = req.authUser;
    if (role !== "master" && String(sub.userId) !== String(userId)) return res.status(403).json({ message: "Not authorized" });
    if (!sub.fileUrl) return res.status(404).json({ message: "No file stored." });
    const abs = absFromUrl(sub.fileUrl);
    if (!fsSync.existsSync(abs)) return res.status(404).json({ message: "File missing on server" });
    const ext = path.extname(abs).toLowerCase();
    const inline = sub.type === "Video" || ext === ".pdf";
    res.setHeader("Content-Disposition", `${inline ? "inline" : "attachment"}; filename="${encodeURIComponent(sub.name)}${path.extname(sub.name) ? "" : ext}"`);
    return res.sendFile(abs);
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};
