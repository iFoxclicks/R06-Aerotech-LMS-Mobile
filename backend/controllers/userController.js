import User from "../models/userModel.js";
import { checkRoleLink, attachRole, hasRole, getRoles } from "../utils/userRoles.js";
import SecurityAlert from "../models/securityAlertModel.js";
import { masterUserIds } from "../utils/lockoutRecipients.js";

// POST /api/auth/create-master
// Body: { name, email, phone, password, createdByUserId }
// Creates a new master (Super Admin) account. Requires the id of the
// master who is performing this action, so the audit trail can name them.
export const createMaster = async (req, res) => {
    try {
      const { name, email, phone } = req.body;
      const createdByUserId = req.body.createdByUserId || req.authUser?.userId;
  
      if (!name || !email || !phone || !createdByUserId) {
        return res.status(400).json({ message: "Name, email, phone, and creator are required" });
      }
  
      const creator = await User.findById(createdByUserId);
      if (!creator || !hasRole(creator, "master")) {
        return res.status(403).json({ message: "Only an existing master can create another master account" });
      }
  
      const normalizedEmail = email.trim().toLowerCase();
      const normalizedPhone = phone.replace(/[^\d]/g, "").replace(/^91/, "").slice(-10);
      const existingUsers = await User.find({
        $or: [{ email: normalizedEmail }, { phone: normalizedPhone }],
      });
      let reuseUser = null;
      if (existingUsers.length > 0) {
        const link = checkRoleLink(existingUsers, { role: "master", email: normalizedEmail, phone: normalizedPhone, confirmed: req.body.linkExistingUser === true });
        if (link.status) return res.status(link.status).json(link.body);
        reuseUser = link.user;
      }

const newMaster = reuseUser
  ? await attachRole(reuseUser, "master")
  : await User.create({
      name: name.trim(),
      email: normalizedEmail,
      phone: normalizedPhone,
      password: null,
      role: "master",
    });
  
      await SecurityAlert.create({
        role: "master",
        userId: newMaster._id,
        name: newMaster.name,
        message: `${creator.name} created a new Master account for ${newMaster.name}.`,
        notifiedRoles: await masterUserIds([creator._id, newMaster._id]),
      });
  
      return res.status(201).json({
        message: "Master account created",
        user: {
          id: newMaster._id,
          name: newMaster.name,
          email: newMaster.email,
          role: newMaster.role,
        },
      });
    } catch (error) {
        console.error("CREATE MASTER ERROR:", error);
        return res.status(500).json({ message: "Something went wrong", error: error.message });
      }
  };

// GET /api/users/masters?search=     (master only)
// Everyone who can open the Master portal (primary role or extra role), newest first.
export const listMasters = async (req, res) => {
  try {
    const search = String(req.query.search || "").trim();
    const filter = { $or: [{ role: "master" }, { roles: "master" }] };
    if (search) {
      const rx = new RegExp(search.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "i");
      filter.$and = [{ $or: [{ name: rx }, { email: rx }, { phone: rx }] }];
    }
    const users = await User.find(filter)
      .select("name email phone role roles status lastLogin createdAt")
      .sort({ createdAt: -1 })
      .limit(200)
      .lean();

    return res.status(200).json(
      users.map((u) => ({
        id: u._id,
        name: u.name,
        email: u.email,
        phone: u.phone,
        status: u.status,
        primaryRole: u.role,
        roles: getRoles(u),
        lastLogin: u.lastLogin || null,
        createdAt: u.createdAt || null,
      }))
    );
  } catch (error) {
    console.error("LIST MASTERS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};