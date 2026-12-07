import Semester from "../models/semesterModel.js";
import College from "../models/collegeModel.js";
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

// POST /api/semesters
// Body: { collegeId, branchId, label, startDate, endDate, userId }
export const createSemester = async (req, res) => {
  try {
    const { collegeId, branchId, label, startDate, endDate } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!collegeId || !branchId) return res.status(400).json({ message: "College and branch are required" });
    if (!label?.trim()) return res.status(400).json({ message: "Label is required" });
    if (!startDate || !endDate) return res.status(400).json({ message: "Start and end date are required" });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });
    const branch = college.branches.id(branchId);
    if (!branch) return res.status(404).json({ message: "Branch not found" });

    const semester = await Semester.create({
      collegeId,
      branchId,
      label: label.trim(),
      startDate,
      endDate,
      userId,
    });

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} created semester "${semester.label}" for branch "${branch.label}".`,
    });

    return res.status(201).json(semester);
  } catch (error) {
    console.error("CREATE SEMESTER ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/semesters?branchId=
export const getSemesters = async (req, res) => {
  try {
    const filter = {};
    if (req.query.branchId) filter.branchId = req.query.branchId;
    const semesters = await Semester.find(filter).sort({ startDate: -1 });
    return res.status(200).json(semesters);
  } catch (error) {
    console.error("GET SEMESTERS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/semesters/:semesterId/status
// Body: { status: "Upcoming" | "Active" | "Completed", userId }
export const updateSemesterStatus = async (req, res) => {
  try {
    const { status } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!["Upcoming", "Active", "Completed"].includes(status)) {
      return res.status(400).json({ message: "Invalid status" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const semester = await Semester.findById(req.params.semesterId);
    if (!semester) return res.status(404).json({ message: "Semester not found" });

    semester.status = status;
    semester.userId = userId;
    await semester.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} marked semester "${semester.label}" as ${status}.`,
    });

    return res.status(200).json(semester);
  } catch (error) {
    console.error("UPDATE SEMESTER STATUS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};