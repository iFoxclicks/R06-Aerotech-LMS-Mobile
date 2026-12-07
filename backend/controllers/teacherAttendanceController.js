import mongoose from "mongoose";
import TeacherAttendance from "../models/teacherAttendanceModel.js";
import TeacherLeaveAndBalance from "../models/teacherLeaveAndBalanceModel.js";
import Teacher from "../models/teacherModel.js";
import College from "../models/collegeModel.js";
import Student from "../models/studentModel.js";
import Course from "../models/courseModel.js";
import StudentAttendance from "../models/studentAttendanceModel.js";
import User from "../models/userModel.js";
import SecurityAlert from "../models/securityAlertModel.js";
import { notifyPeriodChange, notifyTeacherAbsent, teacherDisplayName } from "../utils/attendanceAlerts.js";

const PAID_LEAVE_STATUSES = { "Paid Leave": 1, "Paid Half Day Leave": 0.5 };

// ---- Punch helpers ----
const PUNCH_RADIUS_METERS = 30;
const PERIOD_EARLY_MIN = 10; // can punch in up to 10 min before period start
const SHIFT_EARLY_MIN = 60;

const toMinutes = (hhmm) => {
  if (!hhmm || typeof hhmm !== "string") return null;
  const str = hhmm.trim();

  // 12-hour format: "08:45 AM" / "8:45 PM"
  const ampmMatch = str.match(/^(\d{1,2}):(\d{2})\s*(AM|PM)$/i);
  if (ampmMatch) {
    let [, h, m, suffix] = ampmMatch;
    h = Number(h);
    m = Number(m);
    if (suffix.toUpperCase() === "PM" && h !== 12) h += 12;
    if (suffix.toUpperCase() === "AM" && h === 12) h = 0;
    return h * 60 + m;
  }

  // 24-hour format: "08:45"
  const [h, m] = str.split(":").map(Number);
  if (Number.isNaN(h) || Number.isNaN(m)) return null;
  return h * 60 + m;
};

// Haversine distance in meters
function distanceMeters(lat1, lng1, lat2, lng2) {
  const R = 6371000;
  const toRad = (d) => (d * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(a));
}

function validLocation(loc) {
  return (
    loc &&
    typeof loc.lat === "number" &&
    typeof loc.lng === "number" &&
    Math.abs(loc.lat) <= 90 &&
    Math.abs(loc.lng) <= 180
  );
}

// Returns { ok, distance, message }. Only enforces radius if the branch
// has coordinates configured (see branch.location note below).
async function verifyWithinBranch(teacher, loc, action = "punch in") {
  const college = await College.findById(teacher.collegeId).select("branches");
  const branch = college?.branches.id(teacher.branchId);
  const bLoc = branch?.location;
  if (!bLoc?.lat || !bLoc?.lng) return { ok: true, distance: null }; // not configured yet
  const distance = Math.round(distanceMeters(loc.lat, loc.lng, bLoc.lat, bLoc.lng));
  const radius = branch.attendanceRadiusMeters || PUNCH_RADIUS_METERS;
  if (distance > radius) {
    return { ok: false, distance, message: `You are ${distance}m away. You must be within ${radius}m of the campus to ${action}.` };
  }
  return { ok: true, distance };
}


async function adjustLeaveBalance(teacherId, leaveTypeId, deltaDays) {
  // deltaDays positive = consume leave (decrease current, increase taken)
  // deltaDays negative = refund leave (increase current, decrease taken)
  if (!leaveTypeId) return;
  const doc = await TeacherLeaveAndBalance.findOne({ teacherId });
  if (!doc) return;
  const balance = doc.balances.find((b) => String(b.leaveTypeId) === String(leaveTypeId));
  if (!balance) return;
  balance.current -= deltaDays; // can legally go negative — carries forward as a deficit
  balance.taken += deltaDays;
  await doc.save();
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

const DAY_NAME_BY_INDEX = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];

// Finds or creates the TeacherAttendance document for a teacher.
async function findOrCreateAttendanceDoc(teacherId, teacher) {
  let doc = await TeacherAttendance.findOne({ teacherId });
  if (!doc) {
    doc = await TeacherAttendance.create({
      teacherId,
      collegeId: teacher.collegeId,
      branchId: teacher.branchId,
      years: [],
    });
  }
  return doc;
}

// Finds or creates the year → month → day nodes for a given date, mutating
// the in-memory doc (caller must .save() after). Auto-populates periods
// from the teacher's timetable if the day has none yet.
function findOrCreateDay(doc, teacher, dateObj) {
  const year = dateObj.getFullYear();
  const month = dateObj.getMonth() + 1;
  const dateOnly = new Date(Date.UTC(year, dateObj.getMonth(), dateObj.getDate()));

  let yearNode = doc.years.find((y) => y.year === year);
  if (!yearNode) {
    doc.years.push({ year, months: [] });
    yearNode = doc.years[doc.years.length - 1];
  }

  let monthNode = yearNode.months.find((m) => m.month === month);
  if (!monthNode) {
    yearNode.months.push({ month, days: [] });
    monthNode = yearNode.months[yearNode.months.length - 1];
  }

  let dayNode = monthNode.days.find(
    (d) => d.date.toISOString().slice(0, 10) === dateOnly.toISOString().slice(0, 10)
  );

  const weekdayName = DAY_NAME_BY_INDEX[dateObj.getDay()];
  // const activeEntry = (teacher.timetableHistory || []).find((e) => e.isActive);
  const activeEntry =
  (teacher.timetableHistory || []).find((e) => e.isActive && (e.slots || []).length > 0) ||
  (teacher.timetableHistory || []).find((e) => e.isActive);
  const slotsForDay = (activeEntry?.slots || []).filter((s) => s.day === weekdayName);

  if (!dayNode) {
    const periods = slotsForDay
      .filter((slot) => slot.periodLabel)
      .map((slot) => ({
      timetableSlotId: slot._id,
      period: slot.periodLabel,
      subject: slot.subject,
      departmentId: slot.departmentId,
      batchId: slot.batchId,
      sectionId: slot.sectionId,
      classId: slot.classId,
      room: slot.room,
      isSpecialClass: false,
      status: "Upcoming",
    }));

    monthNode.days.push({
      date: dateOnly,
      dayStatus: "Absent",
      isWeekOff: false, // no longer inferred from slot count — see note below
      periods,
    });
    dayNode = monthNode.days[monthNode.days.length - 1];
  } else {
    // Refresh subject/room on periods nobody has acted on yet, so timetable
// edits show up in attendance instead of leaving old subjects behind.
dayNode.periods.forEach((p) => {
  if (!p.timetableSlotId) return;
  const slot = slotsForDay.find((s) => String(s._id) === String(p.timetableSlotId));
  if (!slot) return;
  const untouched = p.status === "Upcoming" && !p.lastEditedBy && !p.punchIn?.time;
  if (untouched) {
    p.subject = slot.subject;
    p.room = slot.room;
    p.departmentId = slot.departmentId;
    p.batchId = slot.batchId;
    p.sectionId = slot.sectionId;
    p.classId = slot.classId;
  }
});

    // Re-sync: add any timetable slots not yet represented in this day's
    // periods (e.g. slots added to the timetable after this day was first
    // touched). Never removes or overwrites existing periods, since those
    // may already carry real punch data or manual overrides.
    const existingSlotIds = new Set(
      dayNode.periods.filter((p) => p.timetableSlotId).map((p) => String(p.timetableSlotId))
    );
    const missingSlots = slotsForDay.filter((slot) => slot.periodLabel && !existingSlotIds.has(String(slot._id)));
    missingSlots.forEach((slot) => {
      dayNode.periods.push({
        timetableSlotId: slot._id,
        period: slot.periodLabel,
        subject: slot.subject,
        departmentId: slot.departmentId,
        batchId: slot.batchId,
        sectionId: slot.sectionId,
        classId: slot.classId,
        room: slot.room,
        isSpecialClass: false,
        status: "Upcoming",
      });
    });
  }

  return dayNode;
}

// Recomputes a day's rollup dayStatus from its periods' statuses.
function recomputeDayStatus(dayNode) {
  if (dayNode.periods.length === 0) {
    dayNode.dayStatus = dayNode.isWeekOff ? "Week Off" : "Absent";
    return;
  }
  const statuses = dayNode.periods.map((p) => p.status);
  const allPresent = statuses.every((s) => s === "Punched In" || s === "Present" || s === "Late");
  const allAbsent = statuses.every((s) => s === "Missed Punch" || s === "Absent");
  const anyLeave = statuses.some((s) => s === "On Leave" || s === "Leave" || s === "Paid Leave");

  if (allPresent) dayNode.dayStatus = "Present";
  else if (allAbsent) dayNode.dayStatus = "Absent";
  else if (anyLeave && statuses.every((s) => ["On Leave", "Leave", "Paid Leave"].includes(s))) dayNode.dayStatus = "Paid Leave";
  else dayNode.dayStatus = "Half Day";
}

// GET /api/teacher-attendance/:teacherId?year=&month=
// Returns the day list (with periods) for one month, auto-populating
// periods from the timetable for any day not yet touched.
export const getMonthlyAttendance = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const year = Number(req.query.year) || new Date().getFullYear();
    const month = Number(req.query.month) || new Date().getMonth() + 1;

    const teacher = await Teacher.findById(teacherId);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await findOrCreateAttendanceDoc(teacherId, teacher);

    const daysInMonth = new Date(year, month, 0).getDate();
    let mutated = false;
    for (let d = 1; d <= daysInMonth; d++) {
      const dateObj = new Date(year, month - 1, d);
      if (dateObj > new Date()) break; // don't pre-populate future days
      const before = doc.years.length;
      findOrCreateDay(doc, teacher, dateObj);
      if (doc.years.length !== before || true) mutated = true;
    }
    if (mutated) await doc.save();

    const yearNode = doc.years.find((y) => y.year === year);
    const monthNode = yearNode?.months.find((m) => m.month === month);

    return res.status(200).json({ year, month, days: monthNode?.days || [] });
  } catch (error) {
    console.error("GET MONTHLY ATTENDANCE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teacher-attendance/:teacherId/day?date=YYYY-MM-DD
// Returns one day's periods, auto-populating from timetable if untouched.
export const getDayAttendance = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const { date } = req.query;
    if (!date) return res.status(400).json({ message: "date query param is required" });

    const teacher = await Teacher.findById(teacherId);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await findOrCreateAttendanceDoc(teacherId, teacher);
    const dateObj = new Date(date + "T00:00:00");
    const dayNode = findOrCreateDay(doc, teacher, dateObj);
    await doc.save();

    return res.status(200).json(dayNode);
  } catch (error) {
    console.error("GET DAY ATTENDANCE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teacher-attendance/:teacherId/period/:periodId
// Body: { date, status, note, userId }
// Overrides a single period's status (from EditAttendanceModal).
export const updatePeriodStatus = async (req, res) => {
  try {
    const { teacherId, periodId } = req.params;
    const { date, status, note, punchTime } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!date) return res.status(400).json({ message: "date is required" });
    if (!status) return res.status(400).json({ message: "status is required" });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await findOrCreateAttendanceDoc(teacherId, teacher);
    const dateObj = new Date(date + "T00:00:00");
    const dayNode = findOrCreateDay(doc, teacher, dateObj);

    const period = dayNode.periods.id(periodId);
    if (!period) return res.status(404).json({ message: "Period not found" });

    // Write directly onto the period's real fields instead of a
    // separate override object.
    period.status = status;
    period.remarks = note || period.remarks;

    if (punchTime) {
      const punchDate = new Date(`${date}T${punchTime}:00`);
      if (!isNaN(punchDate.getTime())) {
        period.punchIn = {
          ...(period.punchIn || {}),
          time: punchDate,
          punchedFrom: period.punchIn?.punchedFrom || "Web",
        };
      } else {
        console.warn(`Invalid punchTime "${punchTime}" for date "${date}" — skipping punchIn.time update.`);
      }
    }

    // Track who last edited this period, without nesting the real values
    // under a separate override object.
    period.remarks = note || period.remarks;
    period.lastEditedBy = userId;
    period.lastEditedAt = new Date();

    recomputeDayStatus(dayNode);
    await doc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} changed ${teacher.userId?.name}'s attendance for ${period.period} on ${date} to "${status}"${note ? ` — ${note}` : ""}.`,
    });

    if (status === "Absent") {
      await notifyTeacherAbsent({ teacher, when: `for ${period.period} on ${date}`, actingUserId: actingUser._id });
    }

    return res.status(200).json(dayNode);
  } catch (error) {
    console.error("UPDATE PERIOD STATUS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teacher-attendance/:teacherId/day
// Body: { date, status, note, userId }
// Sets a whole-day override status (from MarkDayModal) — applies the
// override to every period in that day and recomputes dayStatus.
export const markDayStatus = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const { date, dayStatus, leaveTypeId, note } = req.body;
    const status = dayStatus; // rest of the function already uses `status`
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!date) return res.status(400).json({ message: "date is required" });
    if (!status) return res.status(400).json({ message: "status is required" });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await findOrCreateAttendanceDoc(teacherId, teacher);
    const dateObj = new Date(date + "T00:00:00");
    const dayNode = findOrCreateDay(doc, teacher, dateObj);

    // Reverse any PREVIOUS paid-leave deduction on this day before applying
    // the new status — handles Paid Leave -> Present, or switching between
    // two different leave types on the same day.
    const prevStatus = dayNode.dayStatus;
    const prevLeaveTypeId = dayNode.leaveTypeId;
    if (PAID_LEAVE_STATUSES[prevStatus] && prevLeaveTypeId) {
      await adjustLeaveBalance(teacherId, prevLeaveTypeId, -PAID_LEAVE_STATUSES[prevStatus]);
    }

    // Validate leave type is provided when the new status requires one.
    if (PAID_LEAVE_STATUSES[status] && !leaveTypeId) {
      return res.status(400).json({ message: "leaveTypeId is required for paid leave statuses" });
    }

    dayNode.periods.forEach((period) => {
      period.status = status;
      period.lastEditedBy = userId;
      period.lastEditedAt = new Date();
    });
    dayNode.dayStatus = status;
    dayNode.leaveTypeId = PAID_LEAVE_STATUSES[status] ? leaveTypeId : null;
    dayNode.remarks = note || dayNode.remarks;

    // Apply the NEW deduction, if this status is a paid-leave variant.
    if (PAID_LEAVE_STATUSES[status]) {
      await adjustLeaveBalance(teacherId, leaveTypeId, PAID_LEAVE_STATUSES[status]);
    }

    await doc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} marked ${teacher.userId?.name}'s day on ${date} as "${status}"${note ? ` — ${note}` : ""}.`,
    });

    if (status === "Absent") {
      await notifyTeacherAbsent({ teacher, when: `for the whole day on ${date}`, actingUserId: actingUser._id });
    }

    return res.status(200).json(dayNode);
  } catch (error) {
    console.error("MARK DAY STATUS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teacher-attendance/:teacherId/period
// Body: { date, period, subject, room, note, userId }
// Adds an ad-hoc/special class period to a specific day.
export const addSpecialPeriod = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const { date, period, subject, room, note, isSubstitute, departmentId, batchId, sectionId, classId, shiftId, periodDefId } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!date) return res.status(400).json({ message: "date is required" });
    if (!period) return res.status(400).json({ message: "period label is required" });

    const substitute = Boolean(isSubstitute); 

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await findOrCreateAttendanceDoc(teacherId, teacher);
    const dateObj = new Date(date + "T00:00:00");
    const dayNode = findOrCreateDay(doc, teacher, dateObj);

    // Look for an existing special (non-timetable-linked) period with the
    // same label for this day — update it instead of creating a duplicate.
    const existing = dayNode.periods.find(
      (p) => (p.isSpecialClass || p.isSubstitute) && !p.timetableSlotId &&
        String(p.shiftId) === String(shiftId) && String(p.periodDefId) === String(periodDefId)
    );

    if (existing) {
      existing.subject = subject || null;
      existing.room = room || null;
      existing.isSpecialClass = !substitute;
      existing.isSubstitute = substitute;
      existing.specialClassNote = note || null;
      existing.departmentId = departmentId || null;
      existing.batchId = batchId || null;
      existing.sectionId = sectionId || null;
      existing.classId = classId || null;
      existing.shiftId = shiftId || null;
      existing.periodDefId = periodDefId || null;
    } else {
      dayNode.periods.push({
        period,
        subject: subject || null,
        room: room || null,
        isSpecialClass: !substitute,
        isSubstitute: substitute,
        specialClassNote: note || null,
        departmentId: departmentId || null,
        batchId: batchId || null,
        sectionId: sectionId || null,
        classId: classId || null,
        shiftId: shiftId || null,
        periodDefId: periodDefId || null,
        status: "Upcoming",
      });
    }

    await doc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${existing ? "updated" : "added"} ${isSubstitute ? "a substitute" : "a special"} class "${period}" (${subject || "no subject"}) for ${teacher.userId?.name} on ${date}.`,
    });

    await notifyPeriodChange({
      title: substitute ? "Substitute class" : "Special class",
      message: `${teacher.userId?.name || "A teacher"}: ${period} (${subject || "no subject"}) ${existing ? "updated" : "added"} as a ${substitute ? "substitute" : "special"} class on ${date}.`,
      teacherIds: [teacherId],
      actingUserId: actingUser._id,
    });

    return res.status(existing ? 200 : 201).json(dayNode);
  } catch (error) {
    console.error("ADD SPECIAL PERIOD ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};


// GET /api/teacher-attendance/summary?teacherIds=id1,id2,...&month=YYYY-MM
// Returns, per teacherId: today's dayStatus, this month's Present%, and
// overall (all-time) Present%. Used by teacher list views to avoid N+1
// per-teacher attendance fetches.
export const getAttendanceSummary = async (req, res) => {
  try {
    const { teacherIds, month } = req.query;
    if (!teacherIds) return res.status(400).json({ message: "teacherIds is required" });

    const ids = teacherIds.split(",").filter(Boolean);
    const objectIds = ids.map((id) => new mongoose.Types.ObjectId(id));

    const now = new Date();
    const todayStr = now.toISOString().slice(0, 10);
    const [targetYear, targetMonth] = (month || now.toISOString().slice(0, 7)).split("-").map(Number);

    const docs = await TeacherAttendance.find({ teacherId: { $in: objectIds } })
      .select("teacherId years")
      .lean();

    const summary = {};

    // const isCountable = (d) => !d.isWeekOff && !d.isHoliday;
    const isCountable = (d) => !d.isHoliday;
    const isPresentish = (d) => d.dayStatus === "Present" || d.dayStatus === "Half Day";

    for (const doc of docs) {
      const tid = String(doc.teacherId);

      let todayDay = null;
      let monthDays = [];
      let allDays = [];

      (doc.years || []).forEach((y) => {
        (y.months || []).forEach((m) => {
          (m.days || []).forEach((d) => {
            allDays.push(d);

            const dDate = new Date(d.date);
            if (dDate.toISOString().slice(0, 10) === todayStr) {
              todayDay = d;
            }
            if (y.year === targetYear && m.month === targetMonth) {
              monthDays.push(d);
            }
          });
        });
      });

      const monthCountable = monthDays.filter(isCountable);
      const monthPresent = monthCountable.filter(isPresentish).length;
      const monthPct = monthCountable.length ? Math.round((monthPresent / monthCountable.length) * 100) : 0;

      const overallCountable = allDays.filter(isCountable);
      const overallPresent = overallCountable.filter(isPresentish).length;
      const overallPct = overallCountable.length ? Math.round((overallPresent / overallCountable.length) * 100) : 0;

      summary[tid] = {
        todayStatus: todayDay?.dayStatus || null,
        monthPct,
        overallPct,
      };
    }

    // Fill in teachers with no attendance doc at all
    ids.forEach((id) => {
      if (!summary[id]) summary[id] = { todayStatus: null, monthPct: 0, overallPct: 0 };
    });

    return res.status(200).json(summary);
  } catch (error) {
    console.error("GET ATTENDANCE SUMMARY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teacher-attendance/:teacherId/bulk-mark-present?year=&month=
// Body: { userId }
// Marks every currently-Absent day in the given month as Present (and every
// period within those days as Present), for this teacher. Skips Week Off /
// Holiday days — those aren't "Absent" and shouldn't be touched.
export const bulkMarkMonthPresent = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const year = Number(req.query.year) || new Date().getFullYear();
    const month = Number(req.query.month) || new Date().getMonth() + 1;
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const teacher = await Teacher.findById(teacherId).populate("userId", "name");
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await findOrCreateAttendanceDoc(teacherId, teacher);

    // Ensure every day in the month exists (auto-populates from timetable),
    // same as getMonthlyAttendance does, so days not yet touched are included.
    const daysInMonth = new Date(year, month, 0).getDate();
    for (let d = 1; d <= daysInMonth; d++) {
      const dateObj = new Date(year, month - 1, d);
      if (dateObj > new Date()) break;
      findOrCreateDay(doc, teacher, dateObj);
    }

    const yearNode = doc.years.find((y) => y.year === year);
    const monthNode = yearNode?.months.find((m) => m.month === month);

    let updatedCount = 0;
    (monthNode?.days || []).forEach((dayNode) => {
      if (dayNode.dayStatus !== "Absent") return;
      dayNode.periods.forEach((period) => {
        period.status = "Present";
        period.lastEditedBy = userId;
        period.lastEditedAt = new Date();
      });
      dayNode.dayStatus = "Present";
      updatedCount++;
    });

    await doc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} marked ${updatedCount} absent day(s) as Present for ${teacher.userId?.name} in ${month}/${year}.`,
    });

    return res.status(200).json({ updatedCount, days: monthNode?.days || [] });
  } catch (error) {
    console.error("BULK MARK MONTH PRESENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teacher-attendance/:teacherId/today
// Returns today's day node with real periods (from timetable), enriched with
// the shift window so the client knows when the day punch is allowed.
// True when student attendance for this period (class + period label) has
// already been saved today. Saving marks every student of the class, so
// checking the first student is enough.
async function isAttendanceMarked(period, dateStr) {
  try {
    if (!period.classId) return false;
    const stu = await Student.findOne({ currentClassId: period.classId }).select("_id").sort({ roll: 1 }).lean();
    if (!stu) return false;
    const year = Number(dateStr.slice(0, 4));
    const doc = await StudentAttendance.findOne({ studentId: stu._id })
      .select({ years: { $elemMatch: { year } } })
      .lean();
    const yearEntry = doc?.years?.[0];
    if (!yearEntry) return false;
    for (const m of yearEntry.months || []) {
      for (const d of m.days || []) {
        if (new Date(d.date).toISOString().slice(0, 10) !== dateStr) continue;
        return (d.periods || []).some(
          (sp) => sp.period === period.period && String(sp.classId) === String(period.classId)
        );
      }
    }
    return false;
  } catch (e) {
    console.error("isAttendanceMarked error:", e.message);
    return false;
  }
}

export const getTodayPunchState = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const teacher = await Teacher.findById(teacherId);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await findOrCreateAttendanceDoc(teacherId, teacher);
    const now = new Date();
    const dayNode = findOrCreateDay(doc, teacher, now);
    await doc.save();

    // Enrich periods with timing from the timetable slot + class label.
    const activeEntry =
      (teacher.timetableHistory || []).find((e) => e.isActive && (e.slots || []).length > 0) ||
      (teacher.timetableHistory || []).find((e) => e.isActive);

    const college = await College.findById(teacher.collegeId).select("branches");
    const branch = college?.branches.id(teacher.branchId);

    const todayStr = now.toISOString().slice(0, 10);
    const markedCache = new Map();
    const periods = await Promise.all(dayNode.periods.map(async (p) => {
      const slot = p.timetableSlotId
        ? (activeEntry?.slots || []).find((s) => String(s._id) === String(p.timetableSlotId))
        : null;
      const shift = slot ? branch?.shifts.id(slot.shiftId) : p.shiftId ? branch?.shifts.id(p.shiftId) : null;
      const periodDef = shift?.periods.id(slot?.periodId || p.periodDefId);
      const dept = branch?.departments.id(p.departmentId);
      const batch = dept?.batches.id(p.batchId);
      const section = batch?.sections.id(p.sectionId);
      const cls = section?.classes.id(p.classId);
      // Has the teacher already saved student attendance for this period?
      const markKey = `${p.classId}|${p.period}`;
      if (!markedCache.has(markKey)) markedCache.set(markKey, isAttendanceMarked(p, todayStr));
      const attendanceMarked = await markedCache.get(markKey);
      return {
        ...p.toObject(),
        periodType: periodDef?.type || "Class",
        attendanceMarked,
        // which branch shift-period this occupies (timetable or added by teacher)
        shiftKey: `${slot?.shiftId || p.shiftId || ""}|${slot?.periodId || p.periodDefId || ""}`,
        startTime: slot?.startTime || periodDef?.startTime || null,
        endTime: slot?.endTime || periodDef?.endTime || null,
        classLabel: cls?.label || p.room || null,
        yearNumber: cls?.yearNumber || null,
        departmentName: dept?.name || null,
        batchLabel: batch?.label || null,
        sectionLabel: section?.label || null,
      };
    }));

    // Breaks and lunch are never punchable periods, even if one slipped into a timetable.
    for (let i = periods.length - 1; i >= 0; i--) {
      if (periods[i].periodType === "Break" || periods[i].periodType === "Lunch") periods.splice(i, 1);
    }

    // Shift window = earliest period start .. latest period end of the day
    const starts = periods.map((p) => toMinutes(p.startTime)).filter((v) => v != null);
    const ends = periods.map((p) => toMinutes(p.endTime)).filter((v) => v != null);
    const shiftStart = starts.length ? Math.min(...starts) : null;
    const shiftEnd = ends.length ? Math.max(...ends) : null;
    const wh = activeEntry
      ? { start: activeEntry.workingHoursStart, end: activeEntry.workingHoursEnd }
      : {};

    periods.sort((a, b) => (toMinutes(a.startTime) ?? 0) - (toMinutes(b.startTime) ?? 0));

    // Class-type periods of the teacher's shift(s) that aren't in today's list:
    // free periods the teacher can punch for without a class.
    const usedKeys = new Set(periods.map((p) => p.shiftKey));
    const shiftIds = new Set(
      (activeEntry?.slots || []).map((s) => String(s.shiftId || "")).filter(Boolean)
    );
    const freePeriods = [];
    for (const sh of branch?.shifts || []) {
      if (!shiftIds.has(String(sh._id))) continue;
      for (const def of sh.periods || []) {
        if (def.type === "Break" || def.type === "Lunch") continue;
        if (usedKeys.has(`${sh._id}|${def._id}`)) continue;
        freePeriods.push({
          shiftId: sh._id,
          periodDefId: def._id,
          period: def.label,
          startTime: def.startTime,
          endTime: def.endTime,
        });
      }
    }
    freePeriods.sort((a, b) => (toMinutes(a.startTime) ?? 0) - (toMinutes(b.startTime) ?? 0));

    return res.status(200).json({
      freePeriods,
      date: dayNode.date,
      dayStatus: dayNode.dayStatus,
      dayPunchIn: dayNode.dayPunchIn,
      dayPunchOut: dayNode.dayPunchOut || null,
      workingHoursStart: wh.start || null,
      workingHoursEnd: wh.end || null,
      shiftStartMinutes: shiftStart,
      shiftEndMinutes: shiftEnd,
      serverTime: now,
      periods,
    });
  } catch (error) {
    console.error("GET TODAY PUNCH STATE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// Selfie saved by multer for mobile punches (null for web punches).
function punchPhotoPath(req, teacherId) {
  return req.file ? `/uploads/teacher-attendance/${teacherId}/${req.file.filename}` : null;
}

// POST /api/teacher-attendance/:teacherId/punch-in/day
// Body: { location: { lat, lng, address? }, punchedFrom? }
// Shift-start punch. Marks the whole day Present.
export const punchInDay = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const { location, punchedFrom } = req.body;

    if (!validLocation(location)) {
      return res.status(400).json({ message: "Location is required. Please allow location access." });
    }
    if (punchedFrom === "Mobile" && !req.file) {
      return res.status(400).json({ message: "A selfie photo is required to punch in from the mobile app." });
    }

    const teacher = await Teacher.findById(teacherId);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const geo = await verifyWithinBranch(teacher, location);
    if (!geo.ok) return res.status(403).json({ message: geo.message });

    const doc = await findOrCreateAttendanceDoc(teacherId, teacher);
    const now = new Date();
    const dayNode = findOrCreateDay(doc, teacher, now);

    if (dayNode.dayPunchIn?.time) {
      return res.status(409).json({ message: "You have already punched in for today." });
    }

    // Timing: allow from SHIFT_EARLY_MIN before first period.
    const nowMin = now.getHours() * 60 + now.getMinutes();
    const starts = dayNode.periods
      .map((p) => {
        const slot = (teacher.timetableHistory || [])
          .find((e) => e.isActive)?.slots.id(p.timetableSlotId);
        return toMinutes(slot?.startTime);
      })
      .filter((v) => v != null);
    const firstStart = starts.length ? Math.min(...starts) : null;
    const wh = (teacher.timetableHistory || []).find((e) => e.isActive);
    const shiftStart = toMinutes(wh?.workingHoursStart) ?? firstStart;

    if (shiftStart != null && nowMin < shiftStart - SHIFT_EARLY_MIN) {
      return res.status(400).json({ message: "Too early to punch in. Attendance opens closer to your shift start." });
    }

    const status = shiftStart != null && nowMin > shiftStart + 15 ? "Late" : "On Time";

    dayNode.dayPunchIn = {
      time: now,
      status,
      punchedFrom: punchedFrom || "Web",
      photo: punchPhotoPath(req, teacherId),
      location: {
        lat: location.lat,
        lng: location.lng,
        address: location.address || null,
      },
    };
    dayNode.dayStatus = "Present";
    dayNode.isWeekOff = false;

    await doc.save();

    return res.status(200).json({ dayPunchIn: dayNode.dayPunchIn, dayStatus: dayNode.dayStatus, distance: geo.distance });
  } catch (error) {
    console.error("PUNCH IN DAY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teacher-attendance/:teacherId/punch-out/day
// Body: { location: { lat, lng, address? }, punchedFrom? }
// Leaving-college punch. Needs the day punch-in first; marked "Early" when
// before the end of the working hours.
export const punchOutDay = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const { location, punchedFrom } = req.body;

    if (!validLocation(location)) {
      return res.status(400).json({ message: "Location is required. Please allow location access." });
    }
    if (punchedFrom === "Mobile" && !req.file) {
      return res.status(400).json({ message: "A selfie photo is required to punch out from the mobile app." });
    }

    const teacher = await Teacher.findById(teacherId);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const geo = await verifyWithinBranch(teacher, location, "punch out");
    if (!geo.ok) return res.status(403).json({ message: geo.message });

    const doc = await findOrCreateAttendanceDoc(teacherId, teacher);
    const now = new Date();
    const dayNode = findOrCreateDay(doc, teacher, now);

    if (!dayNode.dayPunchIn?.time) {
      return res.status(400).json({ message: "Punch in to college first, then punch out when you leave." });
    }
    if (dayNode.dayPunchOut?.time) {
      return res.status(409).json({ message: "You have already punched out for today." });
    }

    const nowMin = now.getHours() * 60 + now.getMinutes();
    const wh = (teacher.timetableHistory || []).find((e) => e.isActive);
    const shiftEnd = toMinutes(wh?.workingHoursEnd);
    const status = shiftEnd != null && nowMin < shiftEnd ? "Early" : "On Time";

    dayNode.dayPunchOut = {
      time: now,
      status,
      punchedFrom: punchedFrom || "Web",
      photo: punchPhotoPath(req, teacherId),
      location: {
        lat: location.lat,
        lng: location.lng,
        address: location.address || null,
      },
    };

    await doc.save();

    return res.status(200).json({ dayPunchOut: dayNode.dayPunchOut, distance: geo.distance });
  } catch (error) {
    console.error("PUNCH OUT DAY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teacher-attendance/:teacherId/period/:periodId/punch-in
// Body: { location: { lat, lng, address? }, punchedFrom? }
// Per-period punch. Requires day punch first. Unlocks marking students
// for that period.
export const punchInPeriod = async (req, res) => {
  try {
    const { teacherId, periodId } = req.params;
    const { location, punchedFrom } = req.body;

    if (!validLocation(location)) {
      return res.status(400).json({ message: "Location is required. Please allow location access." });
    }
    if (punchedFrom === "Mobile" && !req.file) {
      return res.status(400).json({ message: "A selfie photo is required to punch in from the mobile app." });
    }

    const teacher = await Teacher.findById(teacherId);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const geo = await verifyWithinBranch(teacher, location);
    if (!geo.ok) return res.status(403).json({ message: geo.message });

    const doc = await findOrCreateAttendanceDoc(teacherId, teacher);
    const now = new Date();
    const dayNode = findOrCreateDay(doc, teacher, now);

    if (!dayNode.dayPunchIn?.time) {
      return res.status(400).json({ message: "Punch in for the day first." });
    }
    if (dayNode.dayPunchOut?.time) {
      return res.status(400).json({ message: "You have already punched out of college today, so period punch-in is closed. Ask your master if this was a mistake." });
    }

    let period;
    if (periodId === "free") {
      // Free period (no class): build it in memory from the college's period
      // definition. Nothing is saved unless every check below passes.
      const { shiftId, periodDefId } = req.body;
      const collegeForFree = await College.findById(teacher.collegeId).select("branches");
      const branchForFree = collegeForFree?.branches.id(teacher.branchId);
      const def = shiftId && periodDefId ? branchForFree?.shifts.id(shiftId)?.periods.id(periodDefId) : null;
      if (!def) return res.status(404).json({ message: "That period does not exist in your campus schedule." });
      if (def.type === "Break" || def.type === "Lunch") {
        return res.status(400).json({ message: `${def.type} is not a class period, so there is nothing to punch in for.` });
      }
      const activeForFree = (teacher.timetableHistory || []).find((e) => e.isActive);
      const takenFree = dayNode.periods.find((p) => {
        if (p.shiftId && p.periodDefId) {
          return String(p.shiftId) === String(shiftId) && String(p.periodDefId) === String(periodDefId);
        }
        const sl = p.timetableSlotId ? activeForFree?.slots.id(p.timetableSlotId) : null;
        return sl && String(sl.shiftId) === String(shiftId) && String(sl.periodId) === String(periodDefId);
      });
      if (takenFree) {
        return res.status(409).json({ message: "This period is already in your day.", periodId: takenFree._id });
      }
      dayNode.periods.push({
        period: def.label,
        subject: "Free period",
        shiftId,
        periodDefId,
        isSpecialClass: false,
        isFreePeriod: true,
        status: "Upcoming",
      });
      period = dayNode.periods[dayNode.periods.length - 1];
    } else {
      period = dayNode.periods.id(periodId);
    }
    if (!period) return res.status(404).json({ message: "Period not found" });
    if (period.punchIn?.time) {
      return res.status(409).json({ message: "You have already punched in for this period." });
    }

    // Resolve this period's timing (timetable slot, else the college's shift definition).
    const activeEntry = (teacher.timetableHistory || []).find((e) => e.isActive);
    const collegeDoc = await College.findById(teacher.collegeId).select("branches");
    const branchDoc = collegeDoc?.branches.id(teacher.branchId);
    const timesOf = (p) => {
      const sl = p.timetableSlotId ? activeEntry?.slots.id(p.timetableSlotId) : null;
      let st = sl?.startTime;
      let en = sl?.endTime;
      if (!st && p.shiftId && p.periodDefId) {
        const def = branchDoc?.shifts.id(p.shiftId)?.periods.id(p.periodDefId);
        st = def?.startTime;
        en = def?.endTime;
      }
      return { startMin: toMinutes(st), endMin: toMinutes(en) };
    };
    const { startMin, endMin } = timesOf(period);
    const nowMin = now.getHours() * 60 + now.getMinutes();

    {
      const sl = period.timetableSlotId ? activeEntry?.slots.id(period.timetableSlotId) : null;
      const sId = sl?.shiftId || period.shiftId;
      const pId = sl?.periodId || period.periodDefId;
      const kind = sId && pId ? branchDoc?.shifts.id(sId)?.periods.id(pId)?.type : null;
      if (kind === "Break" || kind === "Lunch") {
        return res.status(400).json({ message: `${kind} is not a class period, so there is no attendance to punch in for.` });
      }
    }

    // One period at a time: while a period you already punched in for is still
    // running (per the college timings), you can't punch in for another one.
    const running = dayNode.periods.find((p) => {
      if (String(p._id) === String(periodId) || !p.punchIn?.time) return false;
      const t = timesOf(p);
      return t.endMin != null && nowMin < t.endMin;
    });
    if (running) {
      const t = timesOf(running);
      const hh = Math.floor(t.endMin / 60);
      const mm = String(t.endMin % 60).padStart(2, "0");
      const label = `${hh % 12 === 0 ? 12 : hh % 12}:${mm} ${hh >= 12 ? "PM" : "AM"}`;
      return res.status(400).json({
        message: `You are already punched in for ${running.period}. You can punch in for the next period after it ends at ${label}.`,
      });
    }

    if (startMin != null && nowMin < startMin - PERIOD_EARLY_MIN) {
      return res.status(400).json({ message: `Too early. Punch-in opens at ${PERIOD_EARLY_MIN} minutes before the period starts.` });
    }
    if (endMin != null && nowMin >= endMin) {
      return res.status(400).json({ message: "This period has already ended." });
    }

    const minutesLate = startMin != null ? Math.max(0, nowMin - startMin) : 0;
    const status = minutesLate > 15 ? "Late" : nowMin < (startMin ?? nowMin) ? "Early" : "On Time";

    period.punchIn = {
      time: now,
      status,
      punchedFrom: punchedFrom || "Web",
      photo: punchPhotoPath(req, teacherId),
      location: {
        lat: location.lat,
        lng: location.lng,
        address: location.address || null,
      },
    };
    period.minutesLate = minutesLate;
    period.status = minutesLate > 15 ? "Late" : "Punched In";
    period.lastEditedBy = null;
    period.lastEditedAt = now;

    recomputeDayStatus(dayNode);
    // Day punch already established presence; never downgrade below Present
    // just because later periods are still Upcoming.
    if (dayNode.dayPunchIn?.time) dayNode.dayStatus = "Present";

    await doc.save();

    return res.status(200).json({ period, dayStatus: dayNode.dayStatus, distance: geo.distance });
  } catch (error) {
    console.error("PUNCH IN PERIOD ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teacher-attendance/:teacherId/period/:periodId/students?date=YYYY-MM-DD
// Student roster for this period's class. Only visible after the teacher
// has punched in for the period.
// True when the period this teacher is marking (today, matched by class +
// period label) has already ended — student attendance must be entered
// before the period ends. Fails open if the period or its end time can't
// be resolved, so it never blocks a legitimate save by mistake.
export const getPeriodEndStatus = async (teacherId, classId, periodLabel) => {
  const teacher = await Teacher.findById(teacherId);
  if (!teacher) return { ended: false };
  const doc = await TeacherAttendance.findOne({ teacherId });
  if (!doc) return { ended: false };

  const now = new Date();
  const key = new Date(Date.UTC(now.getFullYear(), now.getMonth(), now.getDate()))
    .toISOString()
    .slice(0, 10);
  const dayNode = doc.years
    .find((y) => y.year === now.getFullYear())
    ?.months.find((m) => m.month === now.getMonth() + 1)
    ?.days.find((d) => d.date.toISOString().slice(0, 10) === key);
  const period = dayNode?.periods.find(
    (p) => p.period === periodLabel && String(p.classId) === String(classId)
  );
  if (!period) return { ended: false };

  const activeEntry = (teacher.timetableHistory || []).find((e) => e.isActive);
  const slot = period.timetableSlotId ? activeEntry?.slots.id(period.timetableSlotId) : null;
  let endTime = slot?.endTime;
  if (!endTime && period.shiftId && period.periodDefId) {
    const college = await College.findById(teacher.collegeId).select("branches");
    const branch = college?.branches.id(teacher.branchId);
    endTime = branch?.shifts.id(period.shiftId)?.periods.id(period.periodDefId)?.endTime;
  }
  const endMin = toMinutes(endTime);
  const nowMin = now.getHours() * 60 + now.getMinutes();
  return { ended: endMin != null && nowMin >= endMin };
};

export const getPeriodStudents = async (req, res) => {
  try {
    const { teacherId, periodId } = req.params;
    const teacher = await Teacher.findById(teacherId);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await findOrCreateAttendanceDoc(teacherId, teacher);
    const dayNode = findOrCreateDay(doc, teacher, new Date());
    const period = dayNode.periods.id(periodId);
    if (!period) return res.status(404).json({ message: "Period not found" });

    if (!period.punchIn?.time) {
      return res.status(403).json({ message: "Punch in for this period to view the student list." });
    }
    if (!period.classId) {
      return res.status(200).json({ students: [] });
    }

    const students = await Student.find({ currentClassId: period.classId })
  .select("roll studentProfile userId")
  .populate("userId", "name")
  .sort({ roll: 1 })
  .lean();

// Already-saved status for THIS period + class today, so reopening the
// page ("View attendance") shows what was marked instead of a blank roster.
const iso = new Date().toISOString().slice(0, 10); // same UTC date the app sends
const [y, m, d] = iso.split("-").map(Number);
const dayDate = new Date(Date.UTC(y, m - 1, d));
const saved = await StudentAttendance.aggregate([
  { $match: { studentId: { $in: students.map((s) => s._id) } } },
  { $unwind: "$years" },
  { $match: { "years.year": y } },
  { $unwind: "$years.months" },
  { $match: { "years.months.month": m } },
  { $unwind: "$years.months.days" },
  { $match: { "years.months.days.date": dayDate } },
  { $unwind: "$years.months.days.periods" },
  { $match: { "years.months.days.periods.period": period.period, "years.months.days.periods.classId": period.classId } },
  { $project: { studentId: 1, status: "$years.months.days.periods.status", override: "$years.months.days.periods.override.status" } },
]);
const savedMap = new Map(saved.map((r) => [String(r.studentId), r.override || r.status]));

return res.status(200).json({
  students: students.map((s) => ({
    _id: s._id,
    name: s.userId?.name || "Unnamed",
    roll: s.roll,
    studentProfile: s.studentProfile || null,
    attendanceStatus: savedMap.get(String(s._id)) || null,
  })),
});
  } catch (error) {
    console.error("GET PERIOD STUDENTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// ======================================================================
//  CLASS PICKER — timetable varies daily, so the teacher can choose the
//  subject + class for a period at the last minute (and flag a substitute).
// ======================================================================

// Finds a class inside a department and returns the full path (batch and
// section are derived from the class, so the client only sends classId).
function findClassInDepartment(branch, departmentId, classId) {
  const dept = branch?.departments?.id(departmentId);
  if (!dept) return null;
  for (const batch of dept.batches || []) {
    for (const section of batch.sections || []) {
      const cls = section.classes?.id(classId);
      if (cls) return { dept, batch, section, cls };
    }
  }
  return null;
}

// Best-effort: map the chosen subject name to the curriculum subject _id
// (class's own year first, then any year of the course).
async function resolveSubjectId(dept, cls, name) {
  if (!name) return null;
  const course = await Course.findById(dept.courseId).select("years").lean();
  const years = course?.years || [];
  const own = (cls.yearNumber || 1) - 1;
  const ordered = [years[own], ...years.filter((_, i) => i !== own)].filter(Boolean);
  const target = name.trim().toLowerCase();
  for (const y of ordered) {
    for (const sm of y.semesters || []) {
      for (const sb of sm.subjects || []) {
        if (sb.name?.trim().toLowerCase() === target) return sb._id;
      }
    }
  }
  return null;
}

async function loadTeacherBranch(teacherId, res) {
  const teacher = await Teacher.findById(teacherId);
  if (!teacher) {
    res.status(404).json({ message: "Teacher not found" });
    return {};
  }
  const college = await College.findById(teacher.collegeId).select("branches");
  const branch = college?.branches.id(teacher.branchId);
  if (!branch) {
    res.status(404).json({ message: "Branch not found" });
    return {};
  }
  return { teacher, branch };
}

// GET /api/teacher-attendance/:teacherId/class-options
// Powers the picker: the teacher's own subjects, the branch's shift periods,
// and per department → its course subjects + every active classroom
// (display like "Classroom A (B.Sc Aviation, Batch 2025-2028, Y1, Section 1)").
export const getClassOptions = async (req, res) => {
  try {
    const { teacher, branch } = await loadTeacherBranch(req.params.teacherId, res);
    if (!teacher) return;

    const departments = (branch.departments || []).filter((d) => d.status !== "Inactive");
    const courseIds = [...new Set(departments.map((d) => String(d.courseId)))];
    const courses = await Course.find({ _id: { $in: courseIds } }).select("years").lean();
    const courseById = new Map(courses.map((c) => [String(c._id), c]));

    const subjectNames = (courseId) => {
      const names = new Set();
      (courseById.get(String(courseId))?.years || []).forEach((y) =>
        (y.semesters || []).forEach((sm) =>
          (sm.subjects || []).forEach((sb) => sb.name && names.add(sb.name.trim()))
        )
      );
      return [...names].sort((a, b) => a.localeCompare(b));
    };

    const shifts = (branch.shifts || [])
      .filter((sh) => sh.status !== "Inactive")
      .map((sh) => ({
        _id: sh._id,
        name: sh.name,
        periods: (sh.periods || [])
          .filter((pd) => !pd.type || pd.type === "Class")
          .map((pd) => ({ _id: pd._id, label: pd.label, startTime: pd.startTime, endTime: pd.endTime })),
      }))
      .filter((sh) => sh.periods.length > 0);

    const tree = departments.map((d) => {
      const classes = [];
      (d.batches || []).forEach((b) =>
        (b.sections || []).forEach((sec) =>
          (sec.classes || []).forEach((c) => {
            if (c.status === "Inactive" || !c.label) return;
            const parts = [d.name, b.label].filter(Boolean);
            if (c.yearNumber) parts.push(`Y${c.yearNumber}`);
            if (sec.label) parts.push(sec.label);
            classes.push({
              _id: c._id,
              label: c.label,
              display: `${c.label} (${parts.join(", ")})`,
            });
          })
        )
      );
      classes.sort((a, b) => a.display.localeCompare(b.display));
      return { _id: d._id, name: d.name, subjects: subjectNames(d.courseId), classes };
    }).filter((d) => d.classes.length > 0);

    return res.status(200).json({
      subjectsTaught: teacher.subjectsTaught || [],
      shifts,
      departments: tree,
    });
  } catch (error) {
    console.error("GET CLASS OPTIONS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

async function notifySubstitute(userId, text) {
  try {
    const actingUser = await User.findById(userId);
    if (actingUser) await notifyMasters({ actingUser, message: `${actingUser.name} ${text}` });
  } catch (e) {
    console.error("notifySubstitute error:", e.message);
  }
}

// PATCH /api/teacher-attendance/:teacherId/period/:periodId/class
// Body: { departmentId, classId, subject, isSubstitute?, note? }
// Changes subject/class of one of TODAY's periods. Allowed any time until the
// teacher has saved student attendance for that period.
export const setPeriodClass = async (req, res) => {
  try {
    const { teacherId, periodId } = req.params;
    const { departmentId, classId, subject, isSubstitute, note } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!departmentId || !classId) {
      return res.status(400).json({ message: "Please choose department and class." });
    }
    if (!subject?.trim()) return res.status(400).json({ message: "Please choose the subject." });

    const { teacher, branch } = await loadTeacherBranch(teacherId, res);
    if (!teacher) return;

    const path = findClassInDepartment(branch, departmentId, classId);
    if (!path) return res.status(404).json({ message: "That class was not found in your campus." });

    const doc = await findOrCreateAttendanceDoc(teacherId, teacher);
    const now = new Date();
    const dayNode = findOrCreateDay(doc, teacher, now);
    const period = dayNode.periods.id(periodId);
    if (!period) return res.status(404).json({ message: "Period not found" });

    const dateStr = now.toISOString().slice(0, 10);
    if (await isAttendanceMarked(period, dateStr)) {
      return res.status(409).json({ message: "Attendance for this class has already been marked, so the class can no longer be changed." });
    }

    const wasSubstitute = Boolean(period.isSubstitute);
    period.departmentId = departmentId;
    period.batchId = path.batch._id;
    period.sectionId = path.section._id;
    period.classId = classId;
    period.subject = subject.trim();
    period.subjectId = await resolveSubjectId(path.dept, path.cls, subject);
    period.room = path.cls.label;
    period.classChanged = true;
    if (typeof isSubstitute === "boolean") period.isSubstitute = isSubstitute;
    period.specialClassNote = note?.trim() || null;
    // Marks the period as "touched" so the timetable refresh in
    // findOrCreateDay doesn't overwrite the teacher's choice.
    period.lastEditedBy = userId;
    period.lastEditedAt = now;

    await doc.save();

    await notifyPeriodChange({
      title: period.isSubstitute ? "Substitute class" : "Period changed",
      message: `${await teacherDisplayName(teacher)}: ${period.period} changed to ${period.subject} (${path.cls.label}) on ${dateStr}${period.isSubstitute ? " as a substitute class" : ""}.`,
      teacherIds: [teacherId],
      actingUserId: userId,
    });

    if (period.isSubstitute && !wasSubstitute) {
      await notifySubstitute(userId, `marked ${period.period} (${period.subject}) as a substitute class on ${dateStr}.`);
    }
    return res.status(200).json({ period });
  } catch (error) {
    console.error("SET PERIOD CLASS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teacher-attendance/:teacherId/period/adhoc
// Body: { shiftId, periodDefId, departmentId, classId, subject, isSubstitute?, note? }
// Adds a period to TODAY that is not on the timetable. The time slot comes
// from the branch's shift definition; batch/section are derived from the class.
export const addAdhocPeriod = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const { shiftId, periodDefId, departmentId, classId, subject, isSubstitute, note } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!shiftId || !periodDefId) return res.status(400).json({ message: "Please choose a period." });
    if (!departmentId || !classId) return res.status(400).json({ message: "Please choose department and class." });
    if (!subject?.trim()) return res.status(400).json({ message: "Please choose the subject." });

    const { teacher, branch } = await loadTeacherBranch(teacherId, res);
    if (!teacher) return;

    const shift = branch.shifts.id(shiftId);
    const def = shift?.periods.id(periodDefId);
    if (!def) return res.status(404).json({ message: "That period does not exist in your campus schedule." });

    const path = findClassInDepartment(branch, departmentId, classId);
    if (!path) return res.status(404).json({ message: "That class was not found in your campus." });

    const doc = await findOrCreateAttendanceDoc(teacherId, teacher);
    const now = new Date();
    const dayNode = findOrCreateDay(doc, teacher, now);

    // One class per period slot (timetable-linked or added earlier).
    const activeEntry = (teacher.timetableHistory || []).find((e) => e.isActive);
    const taken = dayNode.periods.find((p) => {
      if (p.shiftId && p.periodDefId) {
        return String(p.shiftId) === String(shiftId) && String(p.periodDefId) === String(periodDefId);
      }
      const slot = p.timetableSlotId ? activeEntry?.slots.id(p.timetableSlotId) : null;
      return slot && String(slot.shiftId) === String(shiftId) && String(slot.periodId) === String(periodDefId);
    });
    if (taken) {
      return res.status(409).json({
        message: `You already have a class in ${def.label}. Use "Change class / subject" on that period instead.`,
        periodId: taken._id,
      });
    }

    const substitute = Boolean(isSubstitute);
    dayNode.periods.push({
      period: def.label,
      subject: subject.trim(),
      subjectId: await resolveSubjectId(path.dept, path.cls, subject),
      departmentId,
      batchId: path.batch._id,
      sectionId: path.section._id,
      classId,
      room: path.cls.label,
      shiftId,
      periodDefId,
      isSpecialClass: false,
      isSubstitute: substitute,
      specialClassNote: note?.trim() || null,
      classChanged: true,
      status: "Upcoming",
      lastEditedBy: userId,
      lastEditedAt: now,
    });

    await doc.save();
    const created = dayNode.periods[dayNode.periods.length - 1];

    await notifyPeriodChange({
      title: substitute ? "Substitute class" : "Extra period added",
      message: `${await teacherDisplayName(teacher)}: ${def.label} (${created.subject}, ${path.cls.label}) added on ${now.toISOString().slice(0, 10)}${substitute ? " as a substitute class" : ""}.`,
      teacherIds: [teacherId],
      actingUserId: userId,
    });

    if (substitute) {
      await notifySubstitute(userId, `added a substitute class "${def.label}" (${created.subject}) on ${now.toISOString().slice(0, 10)}.`);
    }
    return res.status(201).json({ period: created });
  } catch (error) {
    console.error("ADD ADHOC PERIOD ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};