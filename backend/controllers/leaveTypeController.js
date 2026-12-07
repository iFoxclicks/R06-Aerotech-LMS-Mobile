import LeaveType from "../models/leaveTypeModel.js";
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

// Ensures Casual and Sick leave types exist for a college. Called whenever
// a college's leave types are fetched, so every college gets these two
// rows the first time anyone looks, without needing a separate migration
// step. Idempotent — safe to call repeatedly.
async function ensureDefaultLeaveTypes(collegeId, userId) {
  const existing = await LeaveType.find({ collegeId, code: { $in: ["CASUAL", "SICK"] } });
  const haveCasual = existing.some((l) => l.code === "CASUAL");
  const haveSick = existing.some((l) => l.code === "SICK");

  const toCreate = [];
  if (!haveCasual) {
    toCreate.push({ collegeId, name: "Casual Leave", code: "CASUAL", isSystemDefault: true, isActive: true });
  }
  if (!haveSick) {
    toCreate.push({ collegeId, name: "Sick Leave", code: "SICK", isSystemDefault: true, isActive: true });
  }
  if (toCreate.length > 0) {
    await LeaveType.insertMany(toCreate);
  }
}

// GET /api/leave-types?collegeId=
// Returns every leave type for a college, auto-creating Casual/Sick first
// if they don't exist yet.
export const getLeaveTypes = async (req, res) => {
  try {
    const { collegeId } = req.query;
    if (!collegeId) return res.status(400).json({ message: "collegeId is required" });

    const college = await College.findById(collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    await ensureDefaultLeaveTypes(collegeId);

    const leaveTypes = await LeaveType.find({ collegeId }).sort({ isSystemDefault: -1, createdAt: 1 });
    return res.status(200).json(leaveTypes);
  } catch (error) {
    console.error("GET LEAVE TYPES ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/leave-types
// Body: { collegeId, name, userId }
// Creates a custom leave type for a college. Casual/Sick can't be created
// here manually — they're auto-provisioned via ensureDefaultLeaveTypes.
export const createLeaveType = async (req, res) => {
  try {
    const { collegeId, name } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    if (!collegeId) return res.status(400).json({ message: "collegeId is required" });
    if (!name?.trim()) return res.status(400).json({ message: "Leave type name is required" });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    const existing = await LeaveType.findOne({ collegeId, name: name.trim() });
    if (existing) {
      return res.status(409).json({ message: `A leave type named "${name.trim()}" already exists for this college` });
    }

    const leaveType = await LeaveType.create({
      collegeId,
      name: name.trim(),
      code: "CUSTOM",
      isSystemDefault: false,
      isActive: true,
    });

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} added leave type "${leaveType.name}" for "${college.name}".`,
    });

    return res.status(201).json(leaveType);
  } catch (error) {
    console.error("CREATE LEAVE TYPE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/leave-types/:leaveTypeId
// Body: { name, userId }
// Renaming is allowed even for system-default types (Casual/Sick can be
// relabeled, e.g. to match a college's own terminology), but their `code`
// never changes, so downstream policy logic can still identify them.
export const updateLeaveType = async (req, res) => {
  try {
    const { name } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!name?.trim()) return res.status(400).json({ message: "Leave type name is required" });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const leaveType = await LeaveType.findById(req.params.leaveTypeId);
    if (!leaveType) return res.status(404).json({ message: "Leave type not found" });

    const duplicate = await LeaveType.findOne({
      _id: { $ne: leaveType._id },
      collegeId: leaveType.collegeId,
      name: name.trim(),
    });
    if (duplicate) {
      return res.status(409).json({ message: `A leave type named "${name.trim()}" already exists for this college` });
    }

    const oldName = leaveType.name;
    leaveType.name = name.trim();
    await leaveType.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} renamed leave type "${oldName}" to "${leaveType.name}".`,
    });

    return res.status(200).json(leaveType);
  } catch (error) {
    console.error("UPDATE LEAVE TYPE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/leave-types/:leaveTypeId/status
// Body: { isActive: boolean, userId }
// System-default types (Casual/Sick) can be deactivated but not deleted —
// deactivating hides them from new policy assignment without breaking
// historical leave requests that reference them.
export const updateLeaveTypeStatus = async (req, res) => {
  try {
    const { isActive } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (typeof isActive !== "boolean") {
      return res.status(400).json({ message: "isActive must be a boolean" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const leaveType = await LeaveType.findById(req.params.leaveTypeId);
    if (!leaveType) return res.status(404).json({ message: "Leave type not found" });

    leaveType.isActive = isActive;
    await leaveType.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${isActive ? "activated" : "deactivated"} leave type "${leaveType.name}".`,
    });

    return res.status(200).json(leaveType);
  } catch (error) {
    console.error("UPDATE LEAVE TYPE STATUS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/leave-types/:leaveTypeId
// Body: { userId }
// System-default leave types (Casual/Sick) cannot be deleted, only
// deactivated — they're mandatory per the requirement.
export const deleteLeaveType = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const leaveType = await LeaveType.findById(req.params.leaveTypeId);
    if (!leaveType) return res.status(404).json({ message: "Leave type not found" });

    if (leaveType.isSystemDefault) {
      return res.status(400).json({ message: `"${leaveType.name}" is a mandatory leave type and cannot be deleted. Deactivate it instead.` });
    }

    await LeaveType.findByIdAndDelete(req.params.leaveTypeId);

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} deleted leave type "${leaveType.name}".`,
    });

    return res.status(200).json({ message: "Leave type deleted" });
  } catch (error) {
    console.error("DELETE LEAVE TYPE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};