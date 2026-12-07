import Director from "../models/directorModel.js";
import SecurityAlert from "../models/securityAlertModel.js";

// SecurityAlert.notifiedRoles holds USER IDS (same pattern as getMyAlerts), so the bell in every
// portal (student / teacher / director / master) picks these up.
const ALERT_ROLES = ["master", "director", "teacher", "student"];

// User ids of the directors who look after a college
export async function directorUserIds(collegeId) {
  if (!collegeId) return [];
  const directors = await Director.find({ collegeIds: collegeId }).select("userId");
  return directors.map((d) => String(d.userId)).filter(Boolean);
}

// One alert, delivered to a list of user ids (duplicates / empty ids dropped)
export async function notifyUsers({ actingUser, userIds, message }) {
  try {
    const ids = [...new Set((userIds || []).filter(Boolean).map(String))];
    if (!ids.length) return;
    await SecurityAlert.create({
      role: ALERT_ROLES.includes(actingUser?.role) ? actingUser.role : "master",
      userId: actingUser?._id || null,
      name: actingUser?.name || "System",
      message,
      notifiedRoles: ids,
    });
  } catch (e) {
    console.error("notifyUsers error:", e.message);
  }
}
