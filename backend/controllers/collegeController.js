import mongoose from "mongoose";
import College from "../models/collegeModel.js";
import Director from "../models/directorModel.js";
import User from "../models/userModel.js";
import Student from "../models/studentModel.js";
import SecurityAlert from "../models/securityAlertModel.js";
import { to24Hour } from "../utils/timeFormat.js";
import { syncBatchStudentsFees } from "../utils/feeSync.js";

// Add this helper near the top of collegeController.js (or a shared utils file):
function timeToMinutes(t12) {
  const t24 = to24Hour(t12);
  if (!t24) return null;
  const [h, m] = t24.split(":").map(Number);
  return h * 60 + m;
}

function validateShiftPeriods(startTime, endTime, periods) {
  const shiftStart = timeToMinutes(startTime);
  const shiftEnd = timeToMinutes(endTime);

  for (const p of periods) {
    const pStart = timeToMinutes(p.startTime);
    const pEnd = timeToMinutes(p.endTime);
    if (pEnd <= pStart) {
      return `Period "${p.label}" end time must be after its start time.`;
    }
    if (pStart < shiftStart || pEnd > shiftEnd) {
      return `Period "${p.label}" (${p.startTime}-${p.endTime}) falls outside the shift's hours (${startTime}-${endTime}).`;
    }
  }

  const sorted = [...periods].sort((a, b) => timeToMinutes(a.startTime) - timeToMinutes(b.startTime));
  for (let i = 1; i < sorted.length; i++) {
    if (timeToMinutes(sorted[i].startTime) < timeToMinutes(sorted[i - 1].endTime)) {
      return `Periods "${sorted[i - 1].label}" and "${sorted[i].label}" overlap.`;
    }
  }

  return null;
}

// Retries a save-based mutation a few times if it hits a Mongoose
// VersionError — this happens when two requests race to modify the same
// College document (e.g. an auto-create-batch effect firing twice). Each
// retry re-fetches the latest document and re-applies the same mutation
// logic against it.
async function withRetryOnVersionConflict(fn, maxAttempts = 3) {
  let lastError;
  for (let attempt = 0; attempt < maxAttempts; attempt++) {
    try {
      return await fn();
    } catch (error) {
      if (error.name === "VersionError" && attempt < maxAttempts - 1) {
        lastError = error;
        continue;
      }
      throw error;
    }
  }
  throw lastError;
}


// ---- Shared helper: notify all master admins ----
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

// POST /api/colleges
// Body: everything the AddCollegeModal form collects, plus userId
export const createCollege = async (req, res) => {
  try {
    const {
      name, legalName, type, affiliation, approvalNumber, gstin,
      headOfficeAddress, city, state, pincode, headOfficeIsBranch,
      directorId,
      adminName, adminEmail, adminPhone,
      courseIds, studentStrength, academicStartMonth,
      billingContactName, billingEmail,
    } = req.body;

    const userId = requireUser(req, res);
    if (!userId) return;

    if (!name || !name.trim()) {
      return res.status(400).json({ message: "College name is required" });
    }
    if (!type) return res.status(400).json({ message: "Institution type is required" });
    if (!affiliation) return res.status(400).json({ message: "Affiliation body is required" });
    if (!headOfficeAddress || !city || !state || !pincode) {
      return res.status(400).json({ message: "Head office address, city, state and pincode are required" });
    }
    if (!directorId) return res.status(400).json({ message: "Director is required" });
    if (!Array.isArray(courseIds) || courseIds.length === 0) {
      return res.status(400).json({ message: "At least one course is required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const director = await Director.findById(directorId).populate("userId", "name");
    if (!director) return res.status(404).json({ message: "Selected director not found" });

    const branches = [];
    if (headOfficeIsBranch) {
      branches.push({
        label: "Main Campus",
        address: headOfficeAddress.trim(),
        city: city.trim(),
        state: state.trim(),
        pincode: pincode.trim(),
        userId,
      });
    }

    const college = await College.create({
      name: name.trim(),
      legalName: legalName?.trim(),
      type,
      affiliation,
      approvalNumber: approvalNumber?.trim(),
      gstin: gstin?.trim(),
      headOfficeAddress: headOfficeAddress.trim(),
      headOfficeCity: city.trim(),
      headOfficeState: state.trim(),
      headOfficePincode: pincode.trim(),
      headOfficeIsBranch: Boolean(headOfficeIsBranch),
      branches,
      directorId,
      adminName: adminName?.trim(),
      adminEmail: adminEmail?.trim().toLowerCase(),
      adminPhone: adminPhone?.trim(),
      courseIds,
      studentStrength: studentStrength ? Number(studentStrength) : undefined,
      academicStartMonth: academicStartMonth || "June",
      billingContactName: billingContactName?.trim(),
      billingEmail: billingEmail?.trim().toLowerCase(),
      userId,
    });

    const directorName = director.userId?.name || "Unknown Director";

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} added a new college "${college.name}" and assigned it to director ${directorName}.`,
    });

    return res.status(201).json(college);
  } catch (error) {
    console.error("CREATE COLLEGE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/colleges
export const getColleges = async (req, res) => {
  try {
    const colleges = await College.find()
      .sort({ createdAt: -1 })
      .populate({ path: "directorId", populate: { path: "userId", select: "name email phone" } })
      .populate("courseIds", "name degreeType")
      .populate("branches.departments.courseId", "name degreeType totalYears");

    // Attach staffCount / studentCount per college so list views don't need N extra requests.
    const collegeIds = colleges.map((c) => c._id);
    const studentCounts = await Student.aggregate([
      { $match: { collegeId: { $in: collegeIds } } },
      { $group: { _id: "$collegeId", count: { $sum: 1 } } },
    ]);
    const studentCountMap = new Map(studentCounts.map((s) => [s._id.toString(), s.count]));

    const shaped = colleges.map((c) => {
      const staffCount = (c.branches || []).reduce((sum, b) => sum + (b.teacherIds?.length || 0), 0);
      const studentCount = studentCountMap.get(c._id.toString()) || 0;
      return { ...c.toObject(), staffCount, studentCount };
    });

    return res.status(200).json(shaped);
  } catch (error) {
    console.error("GET COLLEGES ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/colleges/:collegeId
export const getCollegeById = async (req, res) => {
  try {
    const college = await College.findById(req.params.collegeId)
      .populate({ path: "directorId", populate: { path: "userId", select: "name email phone" } })
      .populate("courseIds", "name degreeType")
      .populate("branches.departments.courseId", "name degreeType totalYears");
    if (!college) return res.status(404).json({ message: "College not found" });
    return res.status(200).json(college);
  } catch (error) {
    console.error("GET COLLEGE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/colleges/:collegeId
// Body: { userId }
export const deleteCollege = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findByIdAndDelete(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} deleted the college "${college.name}".`,
    });

    return res.status(200).json({ message: "College deleted" });
  } catch (error) {
    console.error("DELETE COLLEGE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/colleges/:collegeId/status
// Body: { status: "Active" | "Inactive", userId }
export const updateCollegeStatus = async (req, res) => {
  try {
    const { status } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!["Active", "Inactive"].includes(status)) {
      return res.status(400).json({ message: "Status must be 'Active' or 'Inactive'" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    college.status = status;
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${status === "Active" ? "activated" : "deactivated"} college "${college.name}".`,
    });

    return res.status(200).json(college);
  } catch (error) {
    console.error("UPDATE COLLEGE STATUS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/colleges/:collegeId/branches
// Body: { label, address, city, state, pincode, userId } — address is optional
export const addBranch = async (req, res) => {
  try {
    const { label, address, city, state, pincode } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!label?.trim() || !city?.trim() || !state?.trim() || !pincode?.trim()) {
      return res.status(400).json({ message: "Branch name, city, state and pincode are required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    college.branches.push({
      label: label.trim(),
      address: address?.trim() || label.trim(),
      city: city.trim(),
      state: state.trim(),
      pincode: pincode.trim(),
      userId,
    });
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} added branch "${label.trim()}" to college "${college.name}".`,
    });

    return res.status(201).json(college);
  } catch (error) {
    console.error("ADD BRANCH ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/colleges/:collegeId/branches/:branchId/status
// Body: { status: "Active" | "Inactive", userId }
export const updateBranchStatus = async (req, res) => {
  try {
    const { status } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!["Active", "Inactive"].includes(status)) {
      return res.status(400).json({ message: "Status must be 'Active' or 'Inactive'" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const branch = college.branches.id(req.params.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    branch.status = status;
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${status === "Active" ? "activated" : "deactivated"} branch "${branch.label}" in college "${college.name}".`,
    });

    return res.status(200).json(college);
  } catch (error) {
    console.error("UPDATE BRANCH STATUS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/colleges/:collegeId/branches/:branchId/departments
// Body: { name, courseId, userId }
export const addDepartment = async (req, res) => {
  try {
    const { name, courseId } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!name?.trim()) return res.status(400).json({ message: "Department name is required" });
    if (!courseId) return res.status(400).json({ message: "Course is required" });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const branch = college.branches.id(req.params.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    branch.departments.push({ name: name.trim(), courseId, userId });
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} added department "${name.trim()}" to branch "${branch.label}" in college "${college.name}".`,
    });

    return res.status(201).json(college);
  } catch (error) {
    console.error("ADD DEPARTMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/colleges/:collegeId/branches/:branchId/departments/:departmentId
// Body: { name, courseId, userId }
export const updateDepartment = async (req, res) => {
  try {
    const { name, courseId } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const branch = college.branches.id(req.params.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    const department = branch.departments.id(req.params.departmentId);
    if (!department) return res.status(404).json({ message: "Department not found" });

    const oldName = department.name;
    if (name?.trim()) department.name = name.trim();
    if (courseId) department.courseId = courseId;
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated department "${oldName}" to "${department.name}" in branch "${branch.label}", college "${college.name}".`,
    });

    return res.status(200).json(college);
  } catch (error) {
    console.error("UPDATE DEPARTMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/colleges/:collegeId/branches/:branchId/departments/:departmentId/status
// Body: { status: "Active" | "Inactive", userId }
export const updateDepartmentStatus = async (req, res) => {
  try {
    const { status } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!["Active", "Inactive"].includes(status)) {
      return res.status(400).json({ message: "Status must be 'Active' or 'Inactive'" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const branch = college.branches.id(req.params.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    const department = branch.departments.id(req.params.departmentId);
    if (!department) return res.status(404).json({ message: "Department not found" });

    department.status = status;
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${status === "Active" ? "activated" : "deactivated"} department "${department.name}" in branch "${branch.label}", college "${college.name}".`,
    });

    return res.status(200).json(college);
  } catch (error) {
    console.error("UPDATE DEPARTMENT STATUS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/colleges/:collegeId/branches/:branchId/departments/:departmentId
// Body: { userId }
export const deleteDepartment = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const branch = college.branches.id(req.params.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    const department = branch.departments.id(req.params.departmentId);
    if (!department) return res.status(404).json({ message: "Department not found" });

    const deptName = department.name;
    department.deleteOne();
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} deleted department "${deptName}" from branch "${branch.label}", college "${college.name}".`,
    });

    return res.status(200).json(college);
  } catch (error) {
    console.error("DELETE DEPARTMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/colleges/:collegeId/branches/:branchId/departments/:departmentId/batches
// Body: { startYear, durationYears, autoCreated?, userId }
export const addBatch = async (req, res) => {
  try {
    const { startYear, durationYears, autoCreated } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (startYear === undefined || startYear === null) {
      return res.status(400).json({ message: "Admission year is required" });
    }
    if (!durationYears) {
      return res.status(400).json({ message: "Course duration is required" });
    }
    if (Number(startYear) < 1800) {
      return res.status(400).json({ message: "Admission year cannot be before 1800" });
    }
    const currentYear = new Date().getFullYear();
    if (Number(startYear) > currentYear + 1) {
      return res.status(400).json({ message: `Admission year cannot be later than ${currentYear + 1}` });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const startYearNum = Number(startYear);
    const durationYearsNum = Number(durationYears);
    let responsePayload = null;
    let alreadyExists = false;
    let notifyLabel = null;
    let notifyDeptName = null;
    let notifyBranchLabel = null;
    let notifyCollegeName = null;

    await withRetryOnVersionConflict(async () => {
      const college = await College.findById(req.params.collegeId);
      if (!college) return res.status(404).json({ message: "College not found" });

      const branch = college.branches.id(req.params.branchId);
      if (!branch) return res.status(404).json({ message: "Branch not found" });

      const department = branch.departments.id(req.params.departmentId);
      if (!department) return res.status(404).json({ message: "Department not found" });

      const duplicate = department.batches.find((b) => b.startYear === startYearNum);
      if (duplicate) {
        alreadyExists = true;
        responsePayload = college;
        return;
      }

      const label = `Batch ${startYearNum}-${startYearNum + durationYearsNum}`;

      department.batches.push({
        label,
        startYear: startYearNum,
        durationYears: durationYearsNum,
        autoCreated: Boolean(autoCreated),
        sections: [{ label: "Section 1", classes: [], userId }],
        userId,
      });
      college.userId = userId;
      await college.save();

      responsePayload = college;
      notifyLabel = label;
      notifyDeptName = department.name;
      notifyBranchLabel = branch.label;
      notifyCollegeName = college.name;
    });

    if (!responsePayload) return; // a 404 was already sent inside the retry block

    if (alreadyExists) {
      // Duplicate admission year — most likely a race where another
      // request already created this exact batch a moment ago. Treat as
      // a harmless no-op rather than a hard error for auto-create flows.
      return res.status(200).json(responsePayload);
    }

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${autoCreated ? "auto-created" : "created"} "${notifyLabel}" for department "${notifyDeptName}" in branch "${notifyBranchLabel}", college "${notifyCollegeName}".`,
    });

    return res.status(201).json(responsePayload);
  } catch (error) {
    console.error("ADD BATCH ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/colleges/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId/sections
// Body: { label, userId }
export const addSection = async (req, res) => {
  try {
    const { label } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!label?.trim()) return res.status(400).json({ message: "Section name is required" });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const branch = college.branches.id(req.params.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    const department = branch.departments.id(req.params.departmentId);
    if (!department) return res.status(404).json({ message: "Department not found" });

    const batch = department.batches.id(req.params.batchId);
    if (!batch) return res.status(404).json({ message: "Batch not found" });

    // Backward-compat migration: older batches saved before sections
    // existed may have no sections array populated — ensure Section 1
    // exists before appending a new one.
    if (!batch.sections || batch.sections.length === 0) {
      batch.sections = [{ label: "Section 1", classes: batch.classes || [], userId }];
    }

    batch.sections.push({ label: label.trim(), classes: [], userId });
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} added section "${label.trim()}" to "${batch.label}" in department "${department.name}", college "${college.name}".`,
    });

    return res.status(201).json(college);
  } catch (error) {
    console.error("ADD SECTION ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/colleges/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId/sections/:sectionId
// Body: { userId }
export const deleteSection = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const branch = college.branches.id(req.params.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    const department = branch.departments.id(req.params.departmentId);
    if (!department) return res.status(404).json({ message: "Department not found" });

    const batch = department.batches.id(req.params.batchId);
    if (!batch) return res.status(404).json({ message: "Batch not found" });

    if (batch.sections.length <= 1) {
      return res.status(400).json({ message: "A batch must have at least one section" });
    }

    const section = batch.sections.id(req.params.sectionId);
    if (!section) return res.status(404).json({ message: "Section not found" });

    const sectionLabel = section.label;
    section.deleteOne();
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} deleted section "${sectionLabel}" from "${batch.label}" in department "${department.name}", college "${college.name}".`,
    });

    return res.status(200).json(college);
  } catch (error) {
    console.error("DELETE SECTION ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/colleges/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId
// Body: { userId }
export const deleteBatch = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const branch = college.branches.id(req.params.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    const department = branch.departments.id(req.params.departmentId);
    if (!department) return res.status(404).json({ message: "Department not found" });

    const batch = department.batches.id(req.params.batchId);
    if (!batch) return res.status(404).json({ message: "Batch not found" });

    const batchLabel = batch.label;
    batch.deleteOne();
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} deleted "${batchLabel}" from department "${department.name}" in branch "${branch.label}", college "${college.name}".`,
    });

    return res.status(200).json(college);
  } catch (error) {
    console.error("DELETE BATCH ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// Helper: get (and migrate if needed) the section this class-related request
// targets. sectionId comes from the URL; if omitted, defaults to the batch's
// first section (Section 1), for routes that don't yet pass one explicitly.
function resolveSection(batch, sectionId, fallbackUserId) {
  if (!batch.sections || batch.sections.length === 0) {
    batch.sections = [{ label: "Section 1", classes: batch.classes || [], userId: fallbackUserId }];
  }
  if (sectionId) return batch.sections.id(sectionId);
  return batch.sections[0];
}

// POST /api/colleges/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId/sections/:sectionId/classes
// Body: { yearNumber, label, userId }
export const addClass = async (req, res) => {
  try {
    const { yearNumber, semesterNumber, label, shiftId } = req.body;   // ← add semesterNumber
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!yearNumber) return res.status(400).json({ message: "Year number is required" });
    if (!semesterNumber) return res.status(400).json({ message: "Semester number is required" }); // ← add
    if (![1, 2].includes(Number(semesterNumber))) {
      return res.status(400).json({ message: "Semester number must be 1 or 2" });
    }
    if (!label?.trim()) return res.status(400).json({ message: "Classroom name / number is required" });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const branch = college.branches.id(req.params.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    const department = branch.departments.id(req.params.departmentId);
    if (!department) return res.status(404).json({ message: "Department not found" });

    const batch = department.batches.id(req.params.batchId);
    if (!batch) return res.status(404).json({ message: "Batch not found" });

    const section = resolveSection(batch, req.params.sectionId, userId);
    if (!section) return res.status(404).json({ message: "Section not found" });

    const yearNum = Number(yearNumber);
    const semNum = Number(semesterNumber);
    if (yearNum < 1 || yearNum > batch.durationYears) {
      return res.status(400).json({ message: `Year must be between 1 and ${batch.durationYears} for this batch` });
    }

    // Duplicate check now scoped to yearNumber + semesterNumber + shiftId
    const duplicate = section.classes.find(
      (c) => c.yearNumber === yearNum &&
        c.semesterNumber === semNum &&
        String(c.shiftId || "") === String(shiftId || "")
    );
    if (duplicate) {
      return res.status(409).json({ message: `Year ${yearNum}, Semester ${semNum} already has a classroom assigned for this shift` });
    }

    section.classes.push({ yearNumber: yearNum, semesterNumber: semNum, label: label.trim(), shiftId: shiftId || null, userId });
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} assigned classroom "${label.trim()}" for Year ${yearNum}, Semester ${semNum} of "${section.label}", "${batch.label}" in department "${department.name}", branch "${branch.label}", college "${college.name}".`,
    });

    return res.status(201).json(college);
  } catch (error) {
    console.error("ADD CLASS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/colleges/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId/sections/:sectionId/classes/:classId/status
// Body: { status: "Active" | "Inactive", userId }
export const updateClassStatus = async (req, res) => {
  try {
    const { status } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!["Active", "Inactive"].includes(status)) {
      return res.status(400).json({ message: "Status must be 'Active' or 'Inactive'" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const branch = college.branches.id(req.params.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    const department = branch.departments.id(req.params.departmentId);
    if (!department) return res.status(404).json({ message: "Department not found" });

    const batch = department.batches.id(req.params.batchId);
    if (!batch) return res.status(404).json({ message: "Batch not found" });

    const section = resolveSection(batch, req.params.sectionId, userId);
    if (!section) return res.status(404).json({ message: "Section not found" });

    const cls = section.classes.id(req.params.classId);
    if (!cls) return res.status(404).json({ message: "Classroom not found" });

    cls.status = status;
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${status === "Active" ? "activated" : "deactivated"} classroom "${cls.label}" (Year ${cls.yearNumber}, Sem ${cls.semesterNumber}) in "${section.label}", "${batch.label}", department "${department.name}", college "${college.name}".`,
    });

    return res.status(200).json(college);
  } catch (error) {
    console.error("UPDATE CLASS STATUS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/colleges/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId/sections/:sectionId/classes/:classId
// Body: { userId }
export const deleteClass = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const branch = college.branches.id(req.params.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    const department = branch.departments.id(req.params.departmentId);
    if (!department) return res.status(404).json({ message: "Department not found" });

    const batch = department.batches.id(req.params.batchId);
    if (!batch) return res.status(404).json({ message: "Batch not found" });

    const section = resolveSection(batch, req.params.sectionId, userId);
    if (!section) return res.status(404).json({ message: "Section not found" });

    const cls = section.classes.id(req.params.classId);
    if (!cls) return res.status(404).json({ message: "Classroom not found" });

    const classLabel = cls.label;
    const yearNum = cls.yearNumber;
    cls.deleteOne();
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${status === "Active" ? "activated" : "deactivated"} classroom "${cls.label}" (Year ${cls.yearNumber}, Sem ${cls.semesterNumber}) in "${section.label}", "${batch.label}", department "${department.name}", college "${college.name}".`,
    });

    return res.status(200).json(college);
  } catch (error) {
    console.error("DELETE CLASS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/colleges/:collegeId/branches/:branchId
// Body: { userId }
export const deleteBranch = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const branch = college.branches.id(req.params.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    const branchLabel = branch.label;
    branch.deleteOne();
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} deleted branch "${branchLabel}" from college "${college.name}".`,
    });

    return res.status(200).json(college);
  } catch (error) {
    console.error("DELETE BRANCH ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/colleges/:collegeId/branches/:branchId/shifts
// Body: { name, startTime, endTime, periods: [{label, startTime, endTime, type}], userId }
export const addShift = async (req, res) => {
  try {
    const { name, startTime, endTime, periods } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!name?.trim() || !startTime || !endTime) {
      return res.status(400).json({ message: "Shift name, start time and end time are required" });
    }
    if (!Array.isArray(periods) || periods.length === 0) {
      return res.status(400).json({ message: "At least one period is required" });
    }

    const periodError = validateShiftPeriods(startTime, endTime, periods);
    if (periodError) return res.status(400).json({ message: periodError });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const branch = college.branches.id(req.params.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    branch.shifts.push({
      name: name.trim(),
      startTime,
      endTime,
      periods: periods.map((p) => ({
        label: p.label,
        startTime: p.startTime,
        endTime: p.endTime,
        type: p.type || "Class",
      })),
    });
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} added shift "${name.trim()}" to branch "${branch.label}" in college "${college.name}".`,
    });

    return res.status(201).json(college);
  } catch (error) {
    console.error("ADD SHIFT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/colleges/:collegeId/branches/:branchId/shifts/:shiftId
// Body: { name, startTime, endTime, periods, userId }
export const updateShift = async (req, res) => {
  try {
    const { name, startTime, endTime, periods } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    if (startTime && endTime && Array.isArray(periods)) {
      const periodError = validateShiftPeriods(startTime, endTime, periods);
      if (periodError) return res.status(400).json({ message: periodError });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const branch = college.branches.id(req.params.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    const shift = branch.shifts.id(req.params.shiftId);
    if (!shift) return res.status(404).json({ message: "Shift not found" });

    if (name?.trim()) shift.name = name.trim();
    if (startTime) shift.startTime = startTime;
    if (endTime) shift.endTime = endTime;
    if (Array.isArray(periods)) {
      shift.periods = periods.map((p) => ({
        label: p.label,
        startTime: p.startTime,
        endTime: p.endTime,
        type: p.type || "Class",
      }));
    }
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated shift "${shift.name}" in branch "${branch.label}", college "${college.name}".`,
    });

    return res.status(200).json(college);
  } catch (error) {
    console.error("UPDATE SHIFT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/colleges/:collegeId/branches/:branchId/shifts/:shiftId
// Body: { userId }
export const deleteShift = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const branch = college.branches.id(req.params.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    const shift = branch.shifts.id(req.params.shiftId);
    if (!shift) return res.status(404).json({ message: "Shift not found" });

    const shiftName = shift.name;
    shift.deleteOne();
    college.userId = userId;
    await college.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} deleted shift "${shiftName}" from branch "${branch.label}", college "${college.name}".`,
    });

    return res.status(200).json(college);
  } catch (error) {
    console.error("DELETE SHIFT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PUT /api/colleges/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId/fee-structure
// Body: { feeStructure: [{ yearNumber, items: [{ feeType, amount }] }], userId }
export const updateBatchFeeStructure = async (req, res) => {
  try {
    const { feeStructure } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!Array.isArray(feeStructure)) {
      return res.status(400).json({ message: "feeStructure must be an array" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });
    const branch = college.branches.id(req.params.branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });
    const department = branch.departments.id(req.params.departmentId);
    if (!department) return res.status(404).json({ message: "Department not found" });
    const batch = department.batches.id(req.params.batchId);
    if (!batch) return res.status(404).json({ message: "Batch not found" });

    // ---- validate ----
    const seenYears = new Set();
    for (const y of feeStructure) {
      const yn = Number(y.yearNumber);
      if (!yn || yn < 1 || yn > batch.durationYears) {
        return res.status(400).json({ message: `Year must be between 1 and ${batch.durationYears}` });
      }
      if (seenYears.has(yn)) return res.status(400).json({ message: `Year ${yn} appears more than once` });
      seenYears.add(yn);
      const seenTypes = new Set();
      for (const it of y.items || []) {
        if (!it.feeType) return res.status(400).json({ message: "Fee type is required" });
        if (seenTypes.has(it.feeType)) {
          return res.status(400).json({ message: `"${it.feeType}" is listed twice in Year ${yn}` });
        }
        seenTypes.add(it.feeType);
        if (Number(it.amount) < 0 || Number.isNaN(Number(it.amount))) {
          return res.status(400).json({ message: "Amount must be a valid non-negative number" });
        }
      }
    }

    // Preserve existing item _ids where feeType+year match, so linked
    // student fee items keep pointing at the right structure item.
    const oldIdByKey = new Map();
    for (const y of batch.feeStructure || []) {
      for (const it of y.items) oldIdByKey.set(`${y.yearNumber}__${it.feeType}`, it._id);
    }

    batch.feeStructure = feeStructure.map((y) => ({
      yearNumber: Number(y.yearNumber),
      items: (y.items || []).map((it) => ({
        _id: oldIdByKey.get(`${y.yearNumber}__${it.feeType}`) || undefined,
        feeType: it.feeType,
        amount: Number(it.amount) || 0,
        scope: it.feeType === "Tuition Fee" ? "Year" : "Semester",
      })),
    }));

    college.userId = userId;
    await college.save();

    const updatedStudents = await syncBatchStudentsFees(college, batch._id);

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated the fee structure of "${batch.label}" in department "${department.name}", college "${college.name}". ${updatedStudents} student(s) synced.`,
    });

    return res.status(200).json({ college, studentsSynced: updatedStudents });
  } catch (error) {
    console.error("UPDATE BATCH FEE STRUCTURE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/colleges/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId/fee-structure/sync
// Manual re-sync button (e.g. after bulk imports)
export const syncBatchFees = async (req, res) => {
  try {
    const college = await College.findById(req.params.collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });
    const updated = await syncBatchStudentsFees(college, req.params.batchId);
    return res.status(200).json({ studentsSynced: updated });
  } catch (error) {
    console.error("SYNC BATCH FEES ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/colleges/:collegeId/class-student-counts
// Returns { [classId]: studentCount } — one tiny aggregate used by the live
// campus view so it never has to download full student records.
export const getClassStudentCounts = async (req, res) => {
  try {
    const { collegeId } = req.params;
    if (!mongoose.Types.ObjectId.isValid(collegeId)) return res.status(400).json({ message: "Invalid college id" });
    const rows = await Student.aggregate([
      { $match: { collegeId: new mongoose.Types.ObjectId(collegeId), currentClassId: { $ne: null } } },
      { $group: { _id: "$currentClassId", count: { $sum: 1 } } },
    ]);
    const counts = {};
    rows.forEach((r) => { counts[String(r._id)] = r.count; });
    return res.status(200).json(counts);
  } catch (error) {
    console.error("GET CLASS STUDENT COUNTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};
