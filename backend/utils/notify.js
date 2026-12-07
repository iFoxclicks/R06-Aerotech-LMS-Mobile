import Notification from "../models/notificationModel.js";
import User from "../models/userModel.js";
import { getMessaging } from "./firebase.js";
import Student from "../models/studentModel.js";
import Teacher from "../models/teacherModel.js";
import College from "../models/collegeModel.js";

// Sends a system (tray) push to every device registered for this user.
// Never throws: a push failure must not break the action that triggered it.
async function sendPush(userId, { title, message, type, refType, context }) {
  const messaging = getMessaging();
  if (!messaging) return;
  try {
    const user = await User.findById(userId).select("fcmTokens");
    const tokens = user?.fcmTokens || [];
    if (!tokens.length) return;

    const res = await messaging.sendEachForMulticast({
      tokens,
      notification: { title, body: context ? `${message}\n${context}` : message },
      data: { type: String(type || ""), refType: String(refType || "") },
      android: { priority: "high", notification: { channelId: "alerts" } },
    });

    // Drop tokens that are no longer valid (uninstalled app, logged out, ...).
    const dead = res.responses
      .map((r, i) =>
        !r.success && /registration-token-not-registered|invalid-argument|invalid-registration-token/.test(r.error?.code || "")
          ? tokens[i]
          : null
      )
      .filter(Boolean);
    if (dead.length) {
      await User.updateOne({ _id: userId }, { $pull: { fcmTokens: { $in: dead } } });
    }
  } catch (err) {
    console.error("SEND PUSH FAILED:", err.message);
  }
}

// Builds a short "where is this person from" line for a student or teacher user, e.g.
//   student: "R06 College · Main Campus · B.Sc Aviation · Batch 2024-2027 · Section A · Year 2 · Room 10"
//   teacher: "R06 College · Main Campus · B.Sc Aviation, B.Com"
// Returns "" for masters/directors or when nothing can be found. Never throws.
export async function describeActor(userId) {
  if (!userId) return "";
  try {
    const student = await Student.findOne({ userId }).select(
      "collegeId branchId departmentId batchId sectionId currentClassId currentYearNumber"
    );
    if (student) {
      const college = await College.findById(student.collegeId).select("name branches");
      const branch = college?.branches?.id(student.branchId);
      const dept = branch?.departments?.id(student.departmentId);
      const batch = dept?.batches?.id(student.batchId);
      const section = batch?.sections?.id(student.sectionId);
      const cls = section?.classes?.id(student.currentClassId);
      return [
        college?.name,
        branch?.label,
        dept?.name,
        batch?.label,
        section?.label,
        student.currentYearNumber ? `Year ${student.currentYearNumber}` : null,
        cls?.label,
      ]
        .filter(Boolean)
        .join(" · ");
    }

    const teachers = await Teacher.find({ userId }).select("collegeId branchId departmentIds").limit(3);
    if (teachers.length) {
      const parts = [];
      for (const t of teachers) {
        const college = await College.findById(t.collegeId).select("name branches");
        const branch = college?.branches?.id(t.branchId);
        const depts = (t.departmentIds || []).map((id) => branch?.departments?.id(id)?.name).filter(Boolean);
        parts.push([college?.name, branch?.label, depts.join(", ")].filter(Boolean).join(" · "));
      }
      return parts.filter(Boolean).join(" | ");
    }
  } catch (err) {
    console.error("DESCRIBE ACTOR FAILED:", err.message);
  }
  return "";
}

// Fire-and-forget: a failed notification must never break the action that
// triggered it, so errors are logged and swallowed.
export async function notifyUser(userId, { type, title, message, refType = null, refId = null, context = "" }) {
  if (!userId) return null;
  try {
    // Same text to the same person within a minute = same event (e.g. a controller that writes
    // a SecurityAlert AND calls notifyUser) -> don't show / push it twice.
    if (message) {
      const dup = await Notification.findOne({
        userId,
        message,
        createdAt: { $gte: new Date(Date.now() - 60 * 1000) },
      }).select("_id");
      if (dup) return dup;
    }
    const doc = await Notification.create({ userId, type, title, message, refType, refId, context });
    // Not awaited on purpose: push delivery must not slow down the caller.
    sendPush(userId, { title, message, type, refType, context });
    return doc;
  } catch (err) {
    console.error("NOTIFY USER FAILED:", err.message);
    return null;
  }
}

// Student / teacher activity (profile edits, document uploads, fee payments, ...) -> in-app bell + phone push
// for every master except the person who did it. The same events are also kept as SecurityAlert rows
// by the controllers; this adds them to the Notification feed that the mobile bell and push read.
export async function notifyMastersOfActivity({ actingUser, message, kind = "student" }) {
  try {
    const masters = await User.find({ $or: [{ role: "master" }, { roles: "master" }] }).select("_id");
    const context = await describeActor(actingUser?._id);
    const isDoc = /document|re-?upload|receipt|payment/i.test(message);
    const type = isDoc ? `${kind}_document` : `${kind}_update`;
    const title = isDoc
      ? (/payment|receipt/i.test(message) ? "Fee payment activity" : "Document activity")
      : (kind === "teacher" ? "Teacher update" : "Student update");
    await Promise.all(
      masters
        .filter((m) => String(m._id) !== String(actingUser?._id))
        .map((m) => notifyUser(m._id, { type, title, message, refType: kind, refId: actingUser?._id || null, context }))
    );
  } catch (err) {
    console.error("NOTIFY MASTERS OF ACTIVITY FAILED:", err.message);
  }
}


// Every SecurityAlert (the older "bell" feed that most controllers still write) is mirrored here into the
// Notification feed + phone push, so those events reach the mobile app too. Called from the SecurityAlert
// model's post-save hook; set `doc.$locals.skipPush = true` before save() to opt out (when the caller
// already sends its own notification for the same event).
export async function mirrorAlertToNotifications(alert) {
  try {
    const ids = [...new Set((alert.notifiedRoles || []).map(String).filter((x) => /^[a-f\d]{24}$/i.test(x)))];
    if (!ids.length) return;
    const fromSomeone = alert.name && alert.name !== "System";
    const actorId = alert.userId ? String(alert.userId) : null;
    const context = fromSomeone ? await describeActor(alert.userId) : "";
    const title = fromSomeone ? `${alert.name}${alert.role ? ` (${alert.role})` : ""}` : "Notification";
    await Promise.all(
      ids
        .filter((id) => !(fromSomeone && id === actorId)) // don't notify people about their own action
        .map((id) =>
          notifyUser(id, { type: "alert", title, message: alert.message, refType: "alert", refId: alert._id, context })
        )
    );
  } catch (err) {
    console.error("MIRROR ALERT FAILED:", err.message);
  }
}