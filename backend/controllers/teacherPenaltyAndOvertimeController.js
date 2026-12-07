import TeacherPenaltyAndOvertime from "../models/teacherPenaltyAndOvertimeModel.js";
import Teacher from "../models/teacherModel.js";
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

async function findOrCreateRecord(teacherId, teacher) {
  let doc = await TeacherPenaltyAndOvertime.findOne({ teacherId });
  if (!doc) {
    doc = await TeacherPenaltyAndOvertime.create({
      teacherId,
      collegeId: teacher.collegeId,
      branchId: teacher.branchId,
      earlyLeavingPolicy: null,
      lateComingPolicy: null,
      overtimePolicy: null,
      creatorId: teacher.userId, // placeholder, overwritten by first real save
    });
  }
  return doc;
}

function validateEarlyLeavingPolicy(p) {
  if (p.allowedEarlyLeavingDays == null || p.allowedEarlyLeavingDays < 0) return "allowedEarlyLeavingDays must be 0 or greater";
  if (p.onlyDeductIfEarlierThan == null || p.onlyDeductIfEarlierThan < 0) return "onlyDeductIfEarlierThan must be 0 or greater";
  if (!["No, use a fixed deduction for early leaving", "Yes, deduct based on how early they left"].includes(p.deductionMode)) return "Invalid deductionMode";
  if (!["Half Day Salary", "Full Day Salary", "1.5x Daily Salary", "Custom Multiplier", "Fixed Daily Rate"].includes(p.deductionType)) return "Invalid deductionType";
  if (p.amount == null || p.amount < 0) return "amount must be 0 or greater";
  return null;
}

function validateLateComingPolicy(p) {
  if (p.allowedLateDays == null || p.allowedLateDays < 0) return "allowedLateDays must be 0 or greater";
  if (p.onlyDeductIfLateByMoreThan == null || p.onlyDeductIfLateByMoreThan < 0) return "onlyDeductIfLateByMoreThan must be 0 or greater";
  if (!["No, use a fixed deduction for late arrival", "Yes, deduct based on how late they arrived"].includes(p.deductionMode)) return "Invalid deductionMode";
  if (!["Half Day Salary", "Full Day Salary", "1.5x Daily Salary", "Custom Multiplier", "Fixed Daily Rate"].includes(p.deductionType)) return "Invalid deductionType";
  if (p.amount == null || p.amount < 0) return "amount must be 0 or greater";
  return null;
}

function validateOvertimePolicy(p) {
  if (p.workingDays) {
    const wd = p.workingDays;
    if (wd.overtimeConsideredAfter == null || wd.overtimeConsideredAfter < 0) return "workingDays.overtimeConsideredAfter must be 0 or greater";
    if (!["0.5x Hourly Salary", "1.0x Hourly Salary", "1.5x Hourly Salary", "Custom Multiplier", "Fixed Hourly Rate"].includes(wd.extraHoursPay)) return "Invalid workingDays.extraHoursPay";
    if (wd.amount == null || wd.amount < 0) return "workingDays.amount must be 0 or greater";
  }
  if (p.weekoffsAndHolidays) {
    const wh = p.weekoffsAndHolidays;
    const payOptions = ["Half Day Salary", "Full Day Salary", "1.5x Daily Salary", "Custom Multiplier", "Fixed Daily Rate"];
    if (!payOptions.includes(wh.publicHolidayPay)) return "Invalid weekoffsAndHolidays.publicHolidayPay";
    if (wh.amountPublicHolidayPay == null || wh.amountPublicHolidayPay < 0) return "weekoffsAndHolidays.amountPublicHolidayPay must be 0 or greater";
    if (!payOptions.includes(wh.weekOffPay)) return "Invalid weekoffsAndHolidays.weekOffPay";
    if (wh.amountWeekOffPay == null || wh.amountWeekOffPay < 0) return "weekoffsAndHolidays.amountWeekOffPay must be 0 or greater";
  }
  return null;
}

// GET /api/teacher-penalty-overtime/:teacherId
// Auto-creates an empty record (all policies null/disabled) on first access.
export const getPolicy = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const teacher = await Teacher.findById(teacherId);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await findOrCreateRecord(teacherId, teacher);
    return res.status(200).json(doc);
  } catch (error) {
    console.error("GET PENALTY & OVERTIME POLICY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teacher-penalty-overtime/:teacherId/early-leaving
// Body: { enabled, allowedEarlyLeavingDays, onlyDeductIfEarlierThan, deductionMode, deductionType, amount, userId }
export const setEarlyLeavingPolicy = async (req, res) => {
  try {
    const { enabled, ...policyFields } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    if (enabled) {
      const err = validateEarlyLeavingPolicy(policyFields);
      if (err) return res.status(400).json({ message: err });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await findOrCreateRecord(req.params.teacherId, teacher);
    doc.earlyLeavingPolicy = enabled
      ? {
          enabled: true,
          allowedEarlyLeavingDays: policyFields.allowedEarlyLeavingDays,
          onlyDeductIfEarlierThan: policyFields.onlyDeductIfEarlierThan,
          deductionMode: policyFields.deductionMode,
          deductionType: policyFields.deductionType,
          amount: policyFields.amount,
        }
      : null;
    doc.creatorId = userId;
    await doc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${enabled ? "set" : "disabled"} the early-leaving penalty policy for ${teacher.userId?.name}.`,
    });

    return res.status(200).json(doc);
  } catch (error) {
    console.error("SET EARLY LEAVING POLICY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teacher-penalty-overtime/:teacherId/late-coming
// Body: { enabled, allowedLateDays, onlyDeductIfLateByMoreThan, deductionMode, deductionType, amount, userId }
export const setLateComingPolicy = async (req, res) => {
  try {
    const { enabled, ...policyFields } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    if (enabled) {
      const err = validateLateComingPolicy(policyFields);
      if (err) return res.status(400).json({ message: err });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await findOrCreateRecord(req.params.teacherId, teacher);
    doc.lateComingPolicy = enabled
      ? {
          enabled: true,
          allowedLateDays: policyFields.allowedLateDays,
          onlyDeductIfLateByMoreThan: policyFields.onlyDeductIfLateByMoreThan,
          deductionMode: policyFields.deductionMode,
          deductionType: policyFields.deductionType,
          amount: policyFields.amount,
        }
      : null;
    doc.creatorId = userId;
    await doc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${enabled ? "set" : "disabled"} the late-coming penalty policy for ${teacher.userId?.name}.`,
    });

    return res.status(200).json(doc);
  } catch (error) {
    console.error("SET LATE COMING POLICY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teacher-penalty-overtime/:teacherId/overtime
// Body: { enabled, workingDays: {...}, weekoffsAndHolidays: {...}, userId }
export const setOvertimePolicy = async (req, res) => {
  try {
    const { enabled, workingDays, weekoffsAndHolidays } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    if (enabled) {
      const err = validateOvertimePolicy({ workingDays, weekoffsAndHolidays });
      if (err) return res.status(400).json({ message: err });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(req.params.teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await findOrCreateRecord(req.params.teacherId, teacher);
    doc.overtimePolicy = enabled
      ? {
          enabled: true,
          workingDays: workingDays || null,
          weekoffsAndHolidays: weekoffsAndHolidays || null,
        }
      : null;
    doc.creatorId = userId;
    await doc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${enabled ? "set" : "disabled"} the overtime policy for ${teacher.userId?.name}.`,
    });

    return res.status(200).json(doc);
  } catch (error) {
    console.error("SET OVERTIME POLICY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};