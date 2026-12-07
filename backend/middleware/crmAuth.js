import jwt from "jsonwebtoken";
import { CrmStaff } from "../models/crmModels.js";

export function signCrmToken(staff) {
  return jwt.sign(
    { crmStaffId: staff._id.toString(), crmRole: staff.role },
    process.env.JWT_SECRET,
    { expiresIn: process.env.JWT_EXPIRES_IN || "7d" }
  );
}

// Accepts EITHER a CRM staff token OR an existing LMS "master" token (master = CRM admin).
export async function crmProtect(req, res, next) {
  const header = req.headers.authorization || "";
  const token = header.startsWith("Bearer ") ? header.slice(7) : null; // header only: no ?token= on mobile
  if (!token) return res.status(401).json({ message: "Not authenticated" });
  try {
    const d = jwt.verify(token, process.env.JWT_SECRET);
    if (d.crmStaffId) {
      const staff = await CrmStaff.findById(d.crmStaffId).select("-password");
      if (!staff || !staff.active) return res.status(401).json({ message: "Account disabled" });
      req.crm = { id: staff._id, role: staff.role, name: staff.name, staff };
      // presence heartbeat (throttled to once per 30s)
      if (!staff.lastSeenAt || Date.now() - new Date(staff.lastSeenAt) > 30000) {
        CrmStaff.updateOne({ _id: staff._id }, { lastSeenAt: new Date() }).catch(() => {});
      }
      return next();
    }
    if (d.role === "master") {
      req.crm = { id: null, role: "admin", name: "Master Admin", staff: null };
      return next();
    }
    return res.status(403).json({ message: "No CRM access" });
  } catch {
    return res.status(401).json({ message: "Invalid or expired session" });
  }
}

export function crmAdminOnly(req, res, next) {
  if (req.crm?.role !== "admin") return res.status(403).json({ message: "Admin only" });
  next();
}
