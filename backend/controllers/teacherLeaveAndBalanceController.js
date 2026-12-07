import TeacherLeaveAndBalance from "../models/teacherLeaveAndBalanceModel.js";
import LeaveType from "../models/leaveTypeModel.js";
import Teacher from "../models/teacherModel.js";
import User from "../models/userModel.js";
import SecurityAlert from "../models/securityAlertModel.js";
import Director from "../models/directorModel.js";
import { notifyUser } from "../utils/notify.js";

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

const isMasterUser = (u) => u?.role === "master" || (Array.isArray(u?.roles) && u.roles.includes("master"));
const isDirectorUser = (u) => u?.role === "director" || (Array.isArray(u?.roles) && u.roles.includes("director"));

// In-app (bell) notification to every master, alongside the SecurityAlert feed.
async function notifyMastersInApp({ title, message, refId = null }) {
  const masters = await User.find({ $or: [{ role: "master" }, { roles: "master" }] }).select("_id");
  await Promise.all(
    masters.map((m) => notifyUser(m._id, { type: "teacher_leave_requested", title, message, refType: "teacher-leave", refId }))
  );
}

// Only the teacher themself (or a master/director logging on their behalf) may file.
async function canActForTeacher(actingUser, teacher) {
  if (isMasterUser(actingUser) || isDirectorUser(actingUser)) return true;
  return String(teacher.userId?._id || teacher.userId) === String(actingUser._id);
}

// Only master (any college) or a director of the teacher's college may decide.
async function canDecideForTeacher(actingUser, teacher) {
  if (isMasterUser(actingUser)) return true;
  if (!isDirectorUser(actingUser)) return false;
  const dir = await Director.findOne({ userId: actingUser._id }).select("collegeIds");
  return Boolean(dir?.collegeIds?.some((c) => String(c) === String(teacher.collegeId)));
}

async function findOrCreateRecord(teacherId, teacher) {
  let doc = await TeacherLeaveAndBalance.findOne({ teacherId });
  if (!doc) {
    doc = await TeacherLeaveAndBalance.create({
      teacherId,
      collegeId: teacher.collegeId,
      branchId: teacher.branchId,
      policyType: "Monthly",
      policies: [],
      balances: [],
      leaveRequests: [],
      permissionRequests: [],
    });
  }
  return doc;
}

function inclusiveDayCount(fromDate, toDate, isHalfDay) {
  const from = new Date(fromDate);
  const to = new Date(toDate);
  const days = Math.round((to - from) / (1000 * 60 * 60 * 24)) + 1;
  return isHalfDay ? 0.5 : Math.max(1, days);
}

// GET /api/teacher-leave/requests/all?status=pending
// Approval inbox: every teacher leave request the caller may decide
// (master: all colleges; director: their colleges). Flattened, newest first.
export const getLeaveInbox = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const filter = {};
    if (!isMasterUser(actingUser)) {
      if (!isDirectorUser(actingUser)) return res.status(200).json({ requests: [] });
      const dir = await Director.findOne({ userId: actingUser._id }).select("collegeIds");
      filter.collegeId = { $in: dir?.collegeIds || [] };
    }
    const status = req.query.status ? String(req.query.status).toLowerCase() : null;

    const docs = await TeacherLeaveAndBalance.find(filter).populate({
      path: "teacherId",
      select: "employeeId userId",
      populate: { path: "userId", select: "name" },
    });
    const typeIds = new Set();
    docs.forEach((d) => d.leaveRequests.forEach((r) => typeIds.add(String(r.leaveTypeId))));
    const types = await LeaveType.find({ _id: { $in: [...typeIds] } }).select("name");
    const typeName = new Map(types.map((t) => [String(t._id), t.name]));

    const requests = [];
    for (const d of docs) {
      for (const r of d.leaveRequests) {
        if (status && r.status !== status) continue;
        requests.push({
          _id: r._id,
          teacherId: d.teacherId?._id || d.teacherId,
          applicantId: { _id: d.teacherId?.userId?._id || null, name: d.teacherId?.userId?.name || "Unknown" },
          applicantRole: "teacher",
          employeeId: d.teacherId?.employeeId || null,
          leaveType: typeName.get(String(r.leaveTypeId)) || "Leave",
          fromDate: r.fromDate,
          toDate: r.toDate,
          isHalfDay: r.isHalfDay,
          totalDays: inclusiveDayCount(r.fromDate, r.toDate, r.isHalfDay),
          reason: r.reason,
          status: r.status,
          decidedAt: r.decidedAt,
          createdAt: r.requestedAt,
          source: "teacher-leave",
        });
      }
    }
    requests.sort((a, b) => new Date(b.createdAt) - new Date(a.createdAt));
    return res.status(200).json({ requests });
  } catch (error) {
    console.error("LEAVE INBOX ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teacher-leave/:teacherId
// Returns the full record — policy, balances, and every leave/permission
// request. Auto-creates an empty record on first access.
export const getTeacherLeaveRecord = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const teacher = await Teacher.findById(teacherId);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await findOrCreateRecord(teacherId, teacher);
    return res.status(200).json(doc);
  } catch (error) {
    console.error("GET TEACHER LEAVE RECORD ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teacher-leave/:teacherId/policy
// Body: { policyType, policies: [{leaveTypeId, allowedLeaves, carryForwardLeaves}], userId }
// Sets the leave policy for this teacher. Also seeds/updates a matching
// balance row for every leave type in the policy — new leave types start
// at `current = allowedLeaves`, existing ones keep their live balance.
export const setLeavePolicy = async (req, res) => {
  try {
    const { policyType, policies } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    if (!Array.isArray(policies) || policies.length === 0) {
      return res.status(400).json({ message: "At least one leave policy entry is required" });
    }
    for (const p of policies) {
      if (!p.leaveTypeId) return res.status(400).json({ message: "leaveTypeId is required for every policy entry" });
      if (p.allowedLeaves == null || p.allowedLeaves < 0) return res.status(400).json({ message: "allowedLeaves must be 0 or greater" });
      if (p.carryForwardLeaves == null || p.carryForwardLeaves < 0) return res.status(400).json({ message: "carryForwardLeaves must be 0 or greater" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await findOrCreateRecord(req.params.teacherId, teacher);

    const oldAllowedByType = new Map((doc.policies || []).map((p) => [String(p.leaveTypeId), p.allowedLeaves]));

    if (policyType) doc.policyType = policyType;
    doc.policies = policies.map((p) => ({
      leaveTypeId: p.leaveTypeId,
      allowedLeaves: p.allowedLeaves,
      carryForwardLeaves: p.carryForwardLeaves,
    }));

    const policyLeaveTypeIds = new Set(policies.map((p) => String(p.leaveTypeId)));
    const existingBalances = new Map(doc.balances.map((b) => [String(b.leaveTypeId), b]));

    doc.balances = policies.map((p) => {
      const key = String(p.leaveTypeId);
      const existing = existingBalances.get(key);
      if (!existing) {
        // Brand new leave type on this policy — seed at full allowance.
        return { leaveTypeId: p.leaveTypeId, current: p.allowedLeaves, taken: 0 };
      }
      // Existing balance — if allowedLeaves changed, carry the delta into
      // current so the live balance stays in sync with the new allowance,
      // instead of freezing at whatever it was when first created.
      const oldAllowed = oldAllowedByType.get(key) ?? 0;
      const delta = p.allowedLeaves - oldAllowed;
      return {
        leaveTypeId: p.leaveTypeId,
        current: existing.current + delta,
        taken: existing.taken,
      };
    }).filter((b) => policyLeaveTypeIds.has(String(b.leaveTypeId)));

    await doc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} set the leave policy for ${teacher.userId?.name}.`,
    });

    return res.status(200).json(doc);
  } catch (error) {
    console.error("SET LEAVE POLICY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teacher-leave/:teacherId/permission-policy
// Body: { cycleType, allowedCount, allowedMinutes, maxDurationPerRequestMinutes, userId }
export const setPermissionPolicy = async (req, res) => {
  try {
    const { cycleType, allowedCount, allowedMinutes, maxDurationPerRequestMinutes } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await findOrCreateRecord(req.params.teacherId, teacher);

    if (cycleType) doc.permissionPolicy.cycleType = cycleType;
    if (allowedCount !== undefined) doc.permissionPolicy.allowedCount = allowedCount;
    if (allowedMinutes !== undefined) doc.permissionPolicy.allowedMinutes = allowedMinutes;
    if (maxDurationPerRequestMinutes !== undefined) doc.permissionPolicy.maxDurationPerRequestMinutes = maxDurationPerRequestMinutes;

    await doc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} set the permission policy for ${teacher.userId?.name}.`,
    });

    return res.status(200).json(doc);
  } catch (error) {
    console.error("SET PERMISSION POLICY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teacher-leave/:teacherId/leave-requests
// Body: { leaveTypeId, fromDate, toDate, isHalfDay, reason, documentUrl, userId }
export const requestLeave = async (req, res) => {
  try {
    const { leaveTypeId, fromDate, toDate, isHalfDay, reason, documentUrl } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!leaveTypeId) return res.status(400).json({ message: "leaveTypeId is required" });
    if (!fromDate || !toDate) return res.status(400).json({ message: "fromDate and toDate are required" });
    if (!reason?.trim()) return res.status(400).json({ message: "reason is required" });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    if (!(await canActForTeacher(actingUser, teacher))) {
      return res.status(403).json({ message: "You can only request leave for yourself" });
    }

    const leaveType = await LeaveType.findById(leaveTypeId);
    if (!leaveType) return res.status(404).json({ message: "Leave type not found" });

    const doc = await findOrCreateRecord(req.params.teacherId, teacher);

    doc.leaveRequests.push({
      leaveTypeId,
      fromDate,
      toDate,
      isHalfDay: Boolean(isHalfDay),
      reason: reason.trim(),
      documentUrl: documentUrl || null,
      status: "pending",
    });
    await doc.save();

    const newReq = doc.leaveRequests[doc.leaveRequests.length - 1];
    const leaveMsg = `${actingUser.name} logged a ${leaveType.name} request for ${teacher.userId?.name} (${fromDate} to ${toDate}).`;
    await notifyMasters({ actingUser, message: leaveMsg });
    await notifyMastersInApp({ title: "New teacher leave request", message: leaveMsg, refId: newReq?._id });

    return res.status(201).json(doc);
  } catch (error) {
    console.error("REQUEST LEAVE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teacher-leave/:teacherId/leave-requests/:requestId/decide
// Body: { status: "approved" | "rejected", userId }
// On approval, decrements the balance for that leave type by the number
// of days requested; on rejection, no balance change.
export const decideLeaveRequest = async (req, res) => {
  try {
    const { status } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!["approved", "rejected"].includes(status)) {
      return res.status(400).json({ message: "status must be 'approved' or 'rejected'" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    if (!(await canDecideForTeacher(actingUser, teacher))) {
      return res.status(403).json({ message: "Only a master or the college director can decide leave requests" });
    }

    const doc = await TeacherLeaveAndBalance.findOne({ teacherId: req.params.teacherId });
    if (!doc) return res.status(404).json({ message: "Leave record not found" });

    const request = doc.leaveRequests.id(req.params.requestId);
    if (!request) return res.status(404).json({ message: "Leave request not found" });
    if (request.status !== "pending") {
      return res.status(409).json({ message: `This request has already been ${request.status}` });
    }

    request.status = status;
    request.decidedAt = new Date();
    request.decidedBy = userId;

    if (status === "approved") {
      const days = inclusiveDayCount(request.fromDate, request.toDate, request.isHalfDay);
      const balance = doc.balances.find((b) => String(b.leaveTypeId) === String(request.leaveTypeId));
      if (balance) {
        balance.taken += days;
        balance.current = Math.max(0, balance.current - days);
      }
    }

    await doc.save();

    const leaveType = await LeaveType.findById(request.leaveTypeId);
    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${status} ${teacher.userId?.name}'s ${leaveType?.name || "leave"} request.`,
    });
    await notifyUser(teacher.userId?._id, {
      type: status === "approved" ? "leave_approved" : "leave_rejected",
      title: `Leave request ${status}`,
      message: `Your ${leaveType?.name || "leave"} request was ${status} by ${actingUser.name}.`,
      refType: "teacher-leave",
      refId: request._id,
    });

    return res.status(200).json(doc);
  } catch (error) {
    console.error("DECIDE LEAVE REQUEST ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teacher-leave/:teacherId/permission-requests
// Body: { date, fromTime, toTime, reason, userId }
export const requestPermission = async (req, res) => {
  try {
    const { date, fromTime, toTime, reason } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!date || !fromTime || !toTime) return res.status(400).json({ message: "date, fromTime and toTime are required" });
    if (!reason?.trim()) return res.status(400).json({ message: "reason is required" });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const [fh, fm] = fromTime.split(":").map(Number);
    const [th, tm] = toTime.split(":").map(Number);
    const durationMinutes = (th * 60 + tm) - (fh * 60 + fm);
    if (durationMinutes <= 0) return res.status(400).json({ message: "toTime must be after fromTime" });

    const doc = await findOrCreateRecord(req.params.teacherId, teacher);

    const maxDuration = doc.permissionPolicy?.maxDurationPerRequestMinutes || 300;
    if (durationMinutes > maxDuration) {
      return res.status(400).json({ message: `Permission cannot exceed ${maxDuration} minutes per request` });
    }

    doc.permissionRequests.push({
      date,
      fromTime,
      toTime,
      durationMinutes,
      reason: reason.trim(),
      status: "pending",
    });
    await doc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} logged a permission request for ${teacher.userId?.name} on ${date} (${fromTime}-${toTime}).`,
    });

    return res.status(201).json(doc);
  } catch (error) {
    console.error("REQUEST PERMISSION ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teacher-leave/:teacherId/permission-requests/:requestId/decide
// Body: { status: "approved" | "rejected", userId }
export const decidePermissionRequest = async (req, res) => {
  try {
    const { status } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!["approved", "rejected"].includes(status)) {
      return res.status(400).json({ message: "status must be 'approved' or 'rejected'" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await TeacherLeaveAndBalance.findOne({ teacherId: req.params.teacherId });
    if (!doc) return res.status(404).json({ message: "Leave record not found" });

    const request = doc.permissionRequests.id(req.params.requestId);
    if (!request) return res.status(404).json({ message: "Permission request not found" });
    if (request.status !== "pending") {
      return res.status(409).json({ message: `This request has already been ${request.status}` });
    }

    request.status = status;
    request.decidedAt = new Date();
    request.decidedBy = userId;
    await doc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${status} ${teacher.userId?.name}'s permission request for ${request.date.toISOString().slice(0, 10)}.`,
    });

    return res.status(200).json(doc);
  } catch (error) {
    console.error("DECIDE PERMISSION REQUEST ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teacher-leave/:teacherId/permission-usage?year=&month=
// Returns how many permission requests/minutes have been approved in the
// given cycle so far, against the policy's allowance — used to show
// "2 of 3 used this month" style UI without recomputing client-side.
export const getPermissionUsage = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const year = Number(req.query.year) || new Date().getFullYear();
    const month = Number(req.query.month) || new Date().getMonth() + 1;

    const doc = await TeacherLeaveAndBalance.findOne({ teacherId });
    if (!doc) return res.status(404).json({ message: "Leave record not found" });

    const policy = doc.permissionPolicy || {};
    const isYearly = policy.cycleType === "Yearly";

    const approved = doc.permissionRequests.filter((p) => {
      if (p.status !== "approved") return false;
      const d = new Date(p.date);
      if (isYearly) return d.getFullYear() === year;
      return d.getFullYear() === year && d.getMonth() + 1 === month;
    });

    const usedCount = approved.length;
    const usedMinutes = approved.reduce((sum, p) => sum + p.durationMinutes, 0);

    return res.status(200).json({
      cycleType: policy.cycleType || "Monthly",
      allowedCount: policy.allowedCount || 0,
      allowedMinutes: policy.allowedMinutes || 0,
      usedCount,
      usedMinutes,
    });
  } catch (error) {
    console.error("GET PERMISSION USAGE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};