import User from "../models/userModel.js";
import Teacher from "../models/teacherModel.js";
import Director from "../models/directorModel.js";
import Student from "../models/studentModel.js";
import { ROLES, getRoles, hasRole, attachRole } from "../utils/userRoles.js";

const PROFILE_MODELS = { teacher: Teacher, director: Director, student: Student };
const PROFILE_HINT = {
  teacher: "Add them through Add Teacher (use their email or phone and confirm adding the role to the same account).",
  director: "Add them through Add Director (use their email or phone and confirm adding the role to the same account).",
  student: "Add them through Add Student (use their email or phone and confirm adding the role to the same account).",
};
const escapeRegex = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

// GET /api/users/access?search=&role=      (master only)
// Who can sign in, with which roles, and which role profiles already exist.
export const listUserAccess = async (req, res) => {
  try {
    const filter = {};
    const search = String(req.query.search || "").trim();
    if (search) {
      const rx = new RegExp(escapeRegex(search), "i");
      filter.$or = [{ name: rx }, { email: rx }, { phone: rx }];
    }
    const role = String(req.query.role || "");
    if (ROLES.includes(role)) filter.$and = [{ $or: [{ role }, { roles: role }] }];

    const users = await User.find(filter).select("name email phone role roles status").sort({ name: 1 }).limit(100);
    const ids = users.map((u) => u._id);
    const [teachers, directors, students] = await Promise.all(
      [Teacher, Director, Student].map((M) => M.find({ userId: { $in: ids } }).select("userId").lean())
    );
    const has = (docs) => new Set(docs.map((d) => String(d.userId)));
    const t = has(teachers), d = has(directors), s = has(students);

    return res.status(200).json(
      users.map((u) => ({
        id: u._id,
        name: u.name,
        email: u.email,
        phone: u.phone,
        status: u.status,
        primaryRole: u.role,
        roles: getRoles(u),
        profiles: { teacher: t.has(String(u._id)), director: d.has(String(u._id)), student: s.has(String(u._id)), master: true },
      }))
    );
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/users/:id/roles   Body: { role }   (master only)
// Grants an extra portal to an existing person. Teacher / director / student need an existing profile
// (it holds college, batch, etc.), so create that through the normal Add form first.
export const addUserRole = async (req, res) => {
  try {
    const { role } = req.body;
    if (!ROLES.includes(role)) return res.status(400).json({ message: "Unknown role" });
    const user = await User.findById(req.params.id);
    if (!user) return res.status(404).json({ message: "User not found" });
    if (hasRole(user, role)) return res.status(409).json({ message: `${user.name} already has the ${role} role` });

    const Model = PROFILE_MODELS[role];
    if (Model && !(await Model.exists({ userId: user._id }))) {
      return res.status(409).json({ code: "NO_PROFILE", message: `${user.name} has no ${role} profile yet. ${PROFILE_HINT[role]}` });
    }
    await attachRole(user, role);
    return res.status(200).json({ id: user._id, roles: getRoles(user) });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/users/:id/roles/:role   (master only)
// Removes an EXTRA portal. The primary role cannot be removed, and you cannot remove your own master access.
export const removeUserRole = async (req, res) => {
  try {
    const { id, role } = req.params;
    const user = await User.findById(id);
    if (!user) return res.status(404).json({ message: "User not found" });
    if (role === user.role) return res.status(400).json({ message: "The primary role cannot be removed here" });
    if (!(user.roles || []).includes(role)) return res.status(404).json({ message: "That role is not assigned" });
    if (String(user._id) === String(req.authUser.userId) && role === "master") {
      return res.status(400).json({ message: "You cannot remove your own master access" });
    }
    if (role === "master") {
      const colleges = await Teacher.countDocuments({ userId: user._id });
      if (colleges > 1) {
        return res.status(409).json({
          message: `${user.name} teaches in ${colleges} colleges. Only masters can teach in more than one college, so remove their extra college assignments first.`,
        });
      }
    }
    user.roles = user.roles.filter((r) => r !== role);
    await user.save();
    return res.status(200).json({ id: user._id, roles: getRoles(user) });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};
