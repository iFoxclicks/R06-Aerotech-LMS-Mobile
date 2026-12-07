import fs from "fs/promises";
import fsSync from "fs";
import path from "path";
import mongoose from "mongoose";
import Course from "../models/courseModel.js";
import User from "../models/userModel.js";
import Student from "../models/studentModel.js";
import SecurityAlert from "../models/securityAlertModel.js";
import MaterialWatchProgress from "../models/materialWatchProgressModel.js";
import { convertToPdfAndCleanup } from "../utils/convertToPdf.js";
import { extractFileText } from "../utils/extractFileText.js";
import { parseQuestionBank } from "../utils/parseQuestionBank.js";

// ---- Shared helper: notify all master admins of a course change ----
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

// small helper so every handler doesn't repeat the same 400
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

async function deleteFileIfExists(fileUrl) {
  if (!fileUrl) return;
  const absPath = path.join(process.cwd(), fileUrl.replace(/^\/+/, "")); // fileUrl starts with /uploads/...
  try {
    await fs.unlink(absPath);
  } catch (err) {
    if (err.code !== "ENOENT") {
      console.error("Failed to delete file:", absPath, err.message);
    }
  }
}

/* =========================================================
   COURSE
========================================================= */

// POST /api/courses
// Body: { name, userId }
export const createCourse = async (req, res) => {
    try {
      const { name, degreeType } = req.body;
      const userId = requireUser(req, res);
      if (!userId) return;
      if (!name || !name.trim()) {
        return res.status(400).json({ message: "Course name is required" });
      }
      if (!degreeType || !degreeType.trim()) {
        return res.status(400).json({ message: "Degree type is required" });
      }
  
      const actingUser = await loadActingUser(userId, res);
      if (!actingUser) return;
  
      const course = await Course.create({
        degreeType: degreeType.trim(),
        name: name.trim(),
        totalYears: 1,
      years: [
        {
          label: "Year 1",
          semesters: [
            { label: "Semester I", subjects: [], userId },
            { label: "Semester II", subjects: [], userId },
          ],
          userId,
        },
      ],
      userId,
    });

    await notifyMasters({
        actingUser,
        message: `${actingUser.name} created a new course "${course.degreeType} - ${course.name}".`,
      });
  
      return res.status(201).json(course);
    } catch (error) {
      console.error("CREATE COURSE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/courses
export const getCourses = async (req, res) => {
  try {
    const courses = await Course.find().sort({ createdAt: -1 });
    return res.status(200).json(courses);
  } catch (error) {
    console.error("GET COURSES ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/courses/:courseId
export const getCourseById = async (req, res) => {
  try {
    const course = await Course.findById(req.params.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });
    return res.status(200).json(course);
  } catch (error) {
    console.error("GET COURSE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/courses/:courseId
// Body: { userId }
export const deleteCourse = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const course = await Course.findByIdAndDelete(req.params.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    await notifyMasters({
        actingUser,
        message: `${actingUser.name} deleted the course "${course.degreeType} - ${course.name}".`,
      });

    return res.status(200).json({ message: "Course deleted" });
  } catch (error) {
    console.error("DELETE COURSE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* =========================================================
   YEAR
========================================================= */

// POST /api/courses/:courseId/years
// Body: { userId }  — always appends the next year (Year N), max 5
export const addYear = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const course = await Course.findById(req.params.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    if (course.years.length >= 5) {
      return res.status(400).json({ message: "A course cannot have more than 5 years" });
    }

    const nextIndex = course.years.length + 1;
    course.years.push({
      label: `Year ${nextIndex}`,
      semesters: [
        { label: `Semester ${nextIndex * 2 - 1}`, subjects: [], userId },
        { label: `Semester ${nextIndex * 2}`, subjects: [], userId },
      ],
      userId,
    });
    course.totalYears = course.years.length;
    course.userId = userId;
    await course.save();

    await notifyMasters({
        actingUser,
        message: `${actingUser.name} added Year ${nextIndex} to course "${course.degreeType} - ${course.name}".`,
      });

    return res.status(201).json(course);
  } catch (error) {
    console.error("ADD YEAR ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/courses/:courseId/years/:yearId
// Body: { userId }
export const deleteYear = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const course = await Course.findById(req.params.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    const year = course.years.id(req.params.yearId);
    if (!year) return res.status(404).json({ message: "Year not found" });

    const yearLabel = year.label;
    year.deleteOne();
    course.totalYears = course.years.length;
    course.userId = userId;
    await course.save();

    await notifyMasters({
        actingUser,
        message: `${actingUser.name} deleted ${yearLabel} from course "${course.degreeType} - ${course.name}".`,
      });

    return res.status(200).json(course);
  } catch (error) {
    console.error("DELETE YEAR ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* =========================================================
   SUBJECT
========================================================= */

// POST /api/courses/:courseId/semesters/:semId/subjects
// Body: { code, name, userId }
export const addSubject = async (req, res) => {
  try {
    const { code, name } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!code?.trim() || !name?.trim()) {
      return res.status(400).json({ message: "Subject code and name are required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const course = await Course.findById(req.params.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    const semester = course.years
      .flatMap((y) => y.semesters)
      .find((s) => s._id.toString() === req.params.semId);
    if (!semester) return res.status(404).json({ message: "Semester not found" });

    semester.subjects.push({ code: code.trim(), name: name.trim(), units: [], userId });
    semester.userId = userId;
    course.userId = userId;
    await course.save();

    await notifyMasters({
        actingUser,
        message: `${actingUser.name} added subject "${code.trim()} - ${name.trim()}" to ${semester.label} in "${course.degreeType} - ${course.name}".`,
      });

    return res.status(201).json(course);
  } catch (error) {
    console.error("ADD SUBJECT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/courses/:courseId/semesters/:semId/subjects/:subjectId
// Body: { code, name, userId }
export const updateSubject = async (req, res) => {
  try {
    const { code, name } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!code?.trim() || !name?.trim()) {
      return res.status(400).json({ message: "Subject code and name are required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const course = await Course.findById(req.params.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    const semester = course.years
      .flatMap((y) => y.semesters)
      .find((s) => s._id.toString() === req.params.semId);
    if (!semester) return res.status(404).json({ message: "Semester not found" });

    const subject = semester.subjects.id(req.params.subjectId);
    if (!subject) return res.status(404).json({ message: "Subject not found" });

    const oldLabel = `${subject.code} - ${subject.name}`;
    subject.code = code.trim();
    subject.name = name.trim();
    subject.userId = userId;
    course.userId = userId;
    await course.save();

    await notifyMasters({
        actingUser,
        message: `${actingUser.name} updated subject "${oldLabel}" to "${subject.code} - ${subject.name}" in "${course.degreeType} - ${course.name}".`,
      });

    return res.status(200).json(course);
  } catch (error) {
    console.error("UPDATE SUBJECT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/courses/:courseId/semesters/:semId/subjects/:subjectId
// Body: { userId }
export const deleteSubject = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const course = await Course.findById(req.params.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    const semester = course.years
      .flatMap((y) => y.semesters)
      .find((s) => s._id.toString() === req.params.semId);
    if (!semester) return res.status(404).json({ message: "Semester not found" });

    const subject = semester.subjects.id(req.params.subjectId);
    if (!subject) return res.status(404).json({ message: "Subject not found" });

    const label = `${subject.code} - ${subject.name}`;
    subject.deleteOne();
    semester.userId = userId;
    course.userId = userId;
    await course.save();

    await notifyMasters({
        actingUser,
        message: `${actingUser.name} deleted subject "${label}" from "${course.degreeType} - ${course.name}".`,
      });

    return res.status(200).json(course);
  } catch (error) {
    console.error("DELETE SUBJECT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* =========================================================
   UNIT
========================================================= */

// POST /api/courses/:courseId/subjects/:subjectId/units
// Body: { name, materials: [{ type, name, size, fileUrl }], userId }
export const addUnit = async (req, res) => {
  try {
    const { name, materials = [] } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!name?.trim()) {
      return res.status(400).json({ message: "Unit name is required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const course = await Course.findById(req.params.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    const subject = course.years
      .flatMap((y) => y.semesters)
      .flatMap((s) => s.subjects)
      .find((sub) => sub._id.toString() === req.params.subjectId);
    if (!subject) return res.status(404).json({ message: "Subject not found" });

    subject.units.push({
      name: name.trim(),
      // materials: materials.map((m) => ({ ...m, userId })),
      materials: materials.filter((m) => m.fileUrl).map((m) => ({ ...m, userId })),
      userId,
    });
    subject.userId = userId;
    course.userId = userId;
    await course.save();

    await notifyMasters({
        actingUser,
        message: `${actingUser.name} added unit "${name.trim()}" (${materials.length} file${materials.length !== 1 ? "s" : ""}) to subject "${subject.code}" in "${course.degreeType} - ${course.name}".`,
      });

    return res.status(201).json(course);
  } catch (error) {
    console.error("ADD UNIT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/courses/:courseId/subjects/:subjectId/units/:unitId
// Body: { userId }
export const deleteUnit = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const course = await Course.findById(req.params.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    const subject = course.years
      .flatMap((y) => y.semesters)
      .flatMap((s) => s.subjects)
      .find((sub) => sub._id.toString() === req.params.subjectId);
    if (!subject) return res.status(404).json({ message: "Subject not found" });

    const unit = subject.units.id(req.params.unitId);
    if (!unit) return res.status(404).json({ message: "Unit not found" });

    const unitName = unit.name;
    unit.deleteOne();
    subject.userId = userId;
    course.userId = userId;
    await course.save();

    await notifyMasters({
        actingUser,
        message: `${actingUser.name} deleted unit "${unitName}" from subject "${subject.code}" in "${course.degreeType} - ${course.name}".`,
      });

    return res.status(200).json(course);
  } catch (error) {
    console.error("DELETE UNIT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* =========================================================
   MATERIAL
========================================================= */

// POST /api/courses/:courseId/units/:unitId/materials
// multipart/form-data — field name: "file". Body also has: type, name, userId
export const addMaterial = async (req, res) => {
  try {
    const { type, name } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!type || !name?.trim()) {
      return res.status(400).json({ message: "Material type and name are required" });
    }
    if (!req.file) {
      return res.status(400).json({ message: "A file is required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const course = await Course.findById(req.params.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    const unit = course.years
      .flatMap((y) => y.semesters)
      .flatMap((s) => s.subjects)
      .flatMap((sub) => sub.units)
      .find((u) => u._id.toString() === req.params.unitId);
    if (!unit) return res.status(404).json({ message: "Unit not found" });

    const uploadDir = path.join(process.cwd(), "uploads", "courses", req.params.courseId, "units", req.params.unitId);
    let finalFilename = req.file.filename;

    if (type === "PPT" || type === "Document") {
      const pdfAbsPath = await convertToPdfAndCleanup(req.file.path, uploadDir);
      finalFilename = path.basename(pdfAbsPath);
    }

    const fileUrl = `/uploads/courses/${req.params.courseId}/units/${req.params.unitId}/${finalFilename}`;
    const size = `${(req.file.size / (1024 * 1024)).toFixed(1)} MB`;

    unit.materials.push({ type, name: name.trim(), size, fileUrl, userId });
    unit.userId = userId;
    course.userId = userId;
    await course.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} added ${type} "${name.trim()}" to unit "${unit.name}" in "${course.degreeType} - ${course.name}".`,
    });

    return res.status(201).json(course);
  } catch (error) {
    console.error("ADD MATERIAL ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/courses/:courseId/units/:unitId/materials/:materialId
// Body: { userId }
export const deleteMaterial = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const course = await Course.findById(req.params.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    const unit = course.years
      .flatMap((y) => y.semesters)
      .flatMap((s) => s.subjects)
      .flatMap((sub) => sub.units)
      .find((u) => u._id.toString() === req.params.unitId);
    if (!unit) return res.status(404).json({ message: "Unit not found" });

    const material = unit.materials.id(req.params.materialId);
    if (!material) return res.status(404).json({ message: "Material not found" });

    const materialLabel = `${material.type} "${material.name}"`;
    const fileUrlToDelete = material.fileUrl;
    material.deleteOne();
    unit.userId = userId;
    course.userId = userId;
    await course.save();

    await deleteFileIfExists(fileUrlToDelete);

    await notifyMasters({
        actingUser,
        message: `${actingUser.name} deleted ${materialLabel} from unit "${unit.name}" in "${course.degreeType} - ${course.name}".`,
      });

    return res.status(200).json(course);
  } catch (error) {
    console.error("DELETE MATERIAL ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* =========================================================
   QUESTION BANK
========================================================= */
 
// POST /api/courses/:courseId/units/:unitId/question-bank
// multipart/form-data — field name: "files" (multiple). Body also has: types[], kinds[], names[], userId
export const addQuestionBankItems = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    if (!req.files || req.files.length === 0) {
      return res.status(400).json({ message: "At least one question bank file is required" });
    }

    // types/kinds/names arrive as arrays aligned by index with req.files
    const types = [].concat(req.body.types || []);
    const kinds = [].concat(req.body.kinds || []);
    const names = [].concat(req.body.names || []);

    for (let i = 0; i < req.files.length; i++) {
      if (!["PDF", "Document"].includes(types[i])) {
        return res.status(400).json({ message: "Each question bank file must be type PDF or Document" });
      }
      if (!["With Answers", "Questions Only"].includes(kinds[i])) {
        return res.status(400).json({ message: "Each question bank file must specify a valid kind" });
      }
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const course = await Course.findById(req.params.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    const unit = course.years
      .flatMap((y) => y.semesters)
      .flatMap((s) => s.subjects)
      .flatMap((sub) => sub.units)
      .find((u) => u._id.toString() === req.params.unitId);
    if (!unit) return res.status(404).json({ message: "Unit not found" });

    const newItems = req.files.map((file, i) => ({
      type: types[i],
      kind: kinds[i],
      name: (names[i] || file.originalname).trim(),
      size: `${(file.size / (1024 * 1024)).toFixed(1)} MB`,
      fileUrl: `/uploads/courses/${req.params.courseId}/units/${req.params.unitId}/${file.filename}`,
      userId,
    }));

    unit.questionBank.push(...newItems);
    for (const file of req.files) {
      console.log("Multer saved file check:", file.path, fsSync.existsSync(file.path));
    }
    unit.userId = userId;
    course.userId = userId;
    await course.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} added ${newItems.length} question bank file${newItems.length !== 1 ? "s" : ""} to unit "${unit.name}".`,
    });

    return res.status(201).json(course);
  } catch (error) {
    console.error("ADD QUESTION BANK ITEMS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};
 
// DELETE /api/courses/:courseId/units/:unitId/question-bank/:itemId
// Body: { userId }
export const deleteQuestionBankItem = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;
 
    const course = await Course.findById(req.params.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });
 
    const unit = course.years
      .flatMap((y) => y.semesters)
      .flatMap((s) => s.subjects)
      .flatMap((sub) => sub.units)
      .find((u) => u._id.toString() === req.params.unitId);
    if (!unit) return res.status(404).json({ message: "Unit not found" });
 
    const item = unit.questionBank.id(req.params.itemId);
    if (!item) return res.status(404).json({ message: "Question bank file not found" });
 
    const itemLabel = `${item.kind} "${item.name}"`;
    const fileUrlToDelete = item.fileUrl;
    item.deleteOne();
    unit.userId = userId;
    course.userId = userId;
    await course.save();

    await deleteFileIfExists(fileUrlToDelete);
 
    await notifyMasters({
      actingUser,
      message: `${actingUser.name} deleted question bank file ${itemLabel} from unit "${unit.name}" in "${course.degreeType} - ${course.name}".`,
    });
 
    return res.status(200).json(course);
  } catch (error) {
    console.error("DELETE QUESTION BANK ITEM ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/courses/:courseId/units/:unitId/materials/:materialId/stream
export const streamMaterial = async (req, res) => {
  try {
    const { userId, role } = req.authUser;

    const course = await Course.findById(req.params.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    const unit = course.years
      .flatMap((y) => y.semesters)
      .flatMap((s) => s.subjects)
      .flatMap((sub) => sub.units)
      .find((u) => u._id.toString() === req.params.unitId);
    if (!unit) return res.status(404).json({ message: "Unit not found" });

    const material = unit.materials.id(req.params.materialId);
    if (!material) return res.status(404).json({ message: "Material not found" });

    if (!material.fileUrl) {
      console.error(`Material ${material._id} ("${material.name}") has no fileUrl stored.`);
      return res.status(422).json({ message: "This file has no stored location and cannot be streamed. It may have been added incorrectly." });
    }

    // ---- Enrollment check ----
    // Staff roles (teacher/director/master) can always view.
    // Students must be enrolled in a department whose courseId matches this course.
    if (role === "student") {
      const student = await Student.findOne({ userId });
      if (!student) return res.status(403).json({ message: "Not authorized" });

      const College = (await import("../models/collegeModel.js")).default;
      const college = await College.findById(student.collegeId);
      const branch = college?.branches?.id(student.branchId);
      const department = branch?.departments?.id(student.departmentId);

      const isEnrolledInThisCourse = department?.courseId?.toString() === course._id.toString();
      if (!isEnrolledInThisCourse) {
        return res.status(403).json({ message: "Not authorized to view this course" });
      }
    } else if (!["teacher", "director", "master"].includes(role)) {
      return res.status(403).json({ message: "Not authorized" });
    }

    const absPath = path.join(process.cwd(), material.fileUrl.replace(/^\/+/, ""));
    if (!fsSync.existsSync(absPath)) return res.status(404).json({ message: "File missing on server" });

    const inlineTypes = ["PDF", "Video", "PPT"]; // PPT is now stored as a converted PDF — safe to inline
const disposition = inlineTypes.includes(material.type) ? "inline" : "attachment";
res.setHeader("Content-Disposition", `${disposition}; filename="${material.name}"`);
    return res.sendFile(absPath);
  } catch (error) {
    console.error("STREAM MATERIAL ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// Same shape for question bank items
export const streamQuestionBankItem = async (req, res) => {
  try {
    const { userId, role } = req.authUser;

    const course = await Course.findById(req.params.courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    const unit = course.years
      .flatMap((y) => y.semesters)
      .flatMap((s) => s.subjects)
      .flatMap((sub) => sub.units)
      .find((u) => u._id.toString() === req.params.unitId);
    if (!unit) return res.status(404).json({ message: "Unit not found" });

    const item = unit.questionBank.id(req.params.itemId);
    if (!item) return res.status(404).json({ message: "Question bank file not found" });

    if (role === "student") {
      const student = await Student.findOne({ userId });
      if (!student) return res.status(403).json({ message: "Not authorized" });

      const College = (await import("../models/collegeModel.js")).default;
      const college = await College.findById(student.collegeId);
      const branch = college?.branches?.id(student.branchId);
      const department = branch?.departments?.id(student.departmentId);

      const isEnrolledInThisCourse = department?.courseId?.toString() === course._id.toString();
      if (!isEnrolledInThisCourse) {
        return res.status(403).json({ message: "Not authorized to view this course" });
      }
    } else if (!["teacher", "director", "master"].includes(role)) {
      return res.status(403).json({ message: "Not authorized" });
    }

    const absPath = path.join(process.cwd(), item.fileUrl.replace(/^\/+/, ""));
    if (!fsSync.existsSync(absPath)) return res.status(404).json({ message: "File missing on server" });

    const inlineTypes = ["PDF", "Video", "PPT"];
const disposition = inlineTypes.includes(item.type) ? "inline" : "attachment";
res.setHeader("Content-Disposition", `${disposition}; filename="${item.name}"`);
    return res.sendFile(absPath);
  } catch (error) {
    console.error("STREAM QUESTION BANK ITEM ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/courses/:courseId/units/:unitId/materials/:materialId/idle-timeout
// Body: {} — fires when a student's viewer session times out with no response
// to the "still watching?" prompt. Logs a SecurityAlert for masters.
export const logMaterialIdleTimeout = async (req, res) => {
  try {
    const { userId, role } = req.authUser;
    if (role !== "student") return res.status(200).json({ message: "Ignored (non-student)" });

    const actingUser = await User.findById(userId);
    if (!actingUser) return res.status(404).json({ message: "User not found" });

    const course = await Course.findById(req.params.courseId);
    const unit = course?.years
      .flatMap((y) => y.semesters)
      .flatMap((s) => s.subjects)
      .flatMap((sub) => sub.units)
      .find((u) => u._id.toString() === req.params.unitId);

    const materialName =
      unit?.materials.id(req.params.materialId)?.name ||
      unit?.questionBank.id(req.params.materialId)?.name ||
      "a material";

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} left "${materialName}" open with no activity for over 13 minutes (inactivity prompt was not answered). Viewer session was auto-closed.`,
    });

    return res.status(200).json({ message: "Logged" });
  } catch (error) {
    console.error("LOG MATERIAL IDLE TIMEOUT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/courses/:courseId/units/:unitId/materials/:materialId/watch-progress
// Body: { studentId, positionSeconds, durationSeconds }
// Called periodically (e.g. every 10s) while a student watches a video.
export const saveWatchProgress = async (req, res) => {
  try {
    const { studentId, positionSeconds, durationSeconds } = req.body;
    const { courseId, unitId, materialId } = req.params;

    if (studentId === undefined || positionSeconds === undefined) {
      return res.status(400).json({ message: "studentId and positionSeconds are required" });
    }

    const completed = durationSeconds > 0 && positionSeconds / durationSeconds >= 0.95;

    const progress = await MaterialWatchProgress.findOneAndUpdate(
      { studentId, materialId },
      {
        $set: {
          courseId, unitId, materialId,
          lastPositionSeconds: positionSeconds,
          durationSeconds: durationSeconds || 0,
          completed,
        },
      },
      { upsert: true, returnDocument: "after" }
    );

    return res.status(200).json(progress);
  } catch (error) {
    console.error("SAVE WATCH PROGRESS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/courses/:courseId/units/:unitId/materials/:materialId/watch-progress?studentId=
export const getWatchProgress = async (req, res) => {
  try {
    const { materialId } = req.params;
    const { studentId } = req.query;
    if (!studentId) return res.status(400).json({ message: "studentId is required" });

    const progress = await MaterialWatchProgress.findOne({ studentId, materialId });
    return res.status(200).json(progress || { lastPositionSeconds: 0, durationSeconds: 0, completed: false });
  } catch (error) {
    console.error("GET WATCH PROGRESS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/courses/:courseId/units/:unitId/question-bank/:itemId/extract-preview
// Body: { userId }
// Reads the question-bank file, runs extraction + parsing, and returns the
// PREVIEW ONLY — no DB writes here. The teacher confirms via the separate
// bulk-replace endpoint after reviewing this.
export const previewExtraction = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const { courseId, unitId, itemId } = req.params;

    const course = await Course.findById(courseId);
    if (!course) return res.status(404).json({ message: "Course not found" });

    // Find the unit anywhere in the embedded tree (unit ids are unique
    // across the course, so we don't need year/semester/subject in the URL).
    let matchedUnit = null;
    for (const year of course.years) {
      for (const semester of year.semesters) {
        for (const subject of semester.subjects) {
          const unit = subject.units.id(unitId);
          if (unit) {
            matchedUnit = unit;
            break;
          }
        }
        if (matchedUnit) break;
      }
      if (matchedUnit) break;
    }

    if (!matchedUnit) return res.status(404).json({ message: "Unit not found" });

    const item = matchedUnit.questionBank.id(itemId);
if (!item) return res.status(404).json({ message: "Question bank item not found" });
if (!item.fileUrl) return res.status(400).json({ message: "This question bank item has no stored file to extract from" });

const absPath = path.join(process.cwd(), item.fileUrl.replace(/^\/+/, ""));
if (!fsSync.existsSync(absPath)) {
  return res.status(404).json({ message: "The stored file for this question bank item is missing on disk. Try re-uploading it." });
}

let rawText;
try {
  rawText = await extractFileText(absPath, item.type);
} catch (extractErr) {
  console.error("EXTRACT FILE TEXT ERROR:", extractErr);
  return res.status(422).json({ message: "Could not extract text from this file", error: extractErr.message });
}

    const { parsedQuestions, warnings } = parseQuestionBank(rawText);

    return res.status(200).json({ parsedQuestions, warnings });
  } catch (error) {
    console.error("PREVIEW EXTRACTION ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};
