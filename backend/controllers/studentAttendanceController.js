import StudentAttendance from "../models/studentAttendanceModel.js";
import Student from "../models/studentModel.js";
import Teacher from "../models/teacherModel.js";
import User from "../models/userModel.js";
import SecurityAlert from "../models/securityAlertModel.js";
import { notifyStudentsAbsent } from "../utils/attendanceAlerts.js";
import { getPeriodEndStatus } from "./teacherAttendanceController.js";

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

function startOfDay(dateInput) {
  // If it's already a Date object, extract Y/M/D directly (avoids re-parsing shifts)
  if (dateInput instanceof Date) {
    return new Date(Date.UTC(dateInput.getFullYear(), dateInput.getMonth(), dateInput.getDate()));
  }

  // If it's a "YYYY-MM-DD" string, parse the components manually —
  // never let the JS Date constructor apply local/UTC conversion here.
  const match = /^(\d{4})-(\d{2})-(\d{2})/.exec(dateInput);
  if (match) {
    const [, y, m, d] = match;
    return new Date(Date.UTC(Number(y), Number(m) - 1, Number(d)));
  }

  // Fallback for any other format
  const d = new Date(dateInput);
  return new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
}

function sameDay(a, b) {
  return startOfDay(a).getTime() === startOfDay(b).getTime();
}

// A day nobody has marked: the default "Absent" with no periods recorded.
// It must not count as an absence in percentages or be listed as absent.
function isUnmarkedDay(d) {
  return d.dayStatus === "Absent" && (d.totalPeriods || 0) === 0 && (d.periods?.length || 0) === 0;
}

// Recompute a day's rollup (dayStatus, totalPeriods, presentPeriods) from
// its periods array. Called after any period is marked/edited.
function recomputeDayRollup(day) {
  const scored = day.periods.filter((p) =>
    ["Present", "Absent", "Late", "Half Day", "Permission", "Leave", "Paid Leave"].includes(p.status)
  );
  day.totalPeriods = scored.length;
  day.presentPeriods = scored.filter((p) => ["Present", "Late", "Half Day"].includes(p.status)).length;

  if (day.isHoliday) {
    day.dayStatus = "Holiday";
  } else if (day.isWeekOff) {
    day.dayStatus = "Week Off";
  } else if (day.totalPeriods === 0) {
    day.dayStatus = "Absent";
  } else if (day.presentPeriods === 0) {
    const allLeave = scored.every((p) => p.status === "Leave" || p.status === "Paid Leave");
    day.dayStatus = allLeave ? "Paid Leave" : "Absent";
  } else if (day.presentPeriods === day.totalPeriods) {
    day.dayStatus = "Present";
  } else {
    // Present in at least one period but not all — day counts as present
    // overall (per your rule: any 1 period present => present that day),
    // surfaced distinctly as Half Day so period-level gaps stay visible.
    day.dayStatus = "Half Day";
  }
}

async function getOrCreateAttendanceDoc(studentId) {
  let doc = await StudentAttendance.findOne({ studentId });
  if (doc) return doc;

  const student = await Student.findById(studentId);
  if (!student) return null;

  const department = await Student.db.model("College").findOne(
    { _id: student.collegeId, "branches._id": student.branchId },
    { "branches.$": 1 }
  );
  const dept = department?.branches?.[0]?.departments?.find(
    (d) => String(d._id) === String(student.departmentId)
  );

  doc = await StudentAttendance.create({
    studentId: student._id,
    collegeId: student.collegeId,
    branchId: student.branchId,
    departmentId: student.departmentId,
    courseId: dept?.courseId || null,
    batchId: student.batchId,
    sectionId: student.sectionId,
    years: [],
  });
  return doc;
}

// Navigate (or create) year -> month -> day sub-docs for a given date.
function locateOrCreateDay(attendanceDoc, date, { yearNumber, semesterLabel }) {
  const d = startOfDay(date);
  const calYear = d.getFullYear();
  const calMonth = d.getMonth() + 1;

  let yearEntry = attendanceDoc.years.find((y) => y.year === calYear);
  if (!yearEntry) {
    attendanceDoc.years.push({ year: calYear, months: [] });
    yearEntry = attendanceDoc.years[attendanceDoc.years.length - 1];
  }

  let monthEntry = yearEntry.months.find((m) => m.month === calMonth);
  if (!monthEntry) {
    yearEntry.months.push({ month: calMonth, days: [] });
    monthEntry = yearEntry.months[yearEntry.months.length - 1];
  }

  let dayEntry = monthEntry.days.find((day) => sameDay(day.date, d));
  if (!dayEntry) {
    monthEntry.days.push({
      date: d,
      yearNumber,
      semesterLabel: semesterLabel || null,
      periods: [],
      totalPeriods: 0,
      presentPeriods: 0,
      dayStatus: "Absent",
    });
    dayEntry = monthEntry.days[monthEntry.days.length - 1];
  }

  return dayEntry;
}

function shapeAttendanceDoc(doc) {
  return {
    _id: doc._id,
    studentId: doc.studentId,
    collegeId: doc.collegeId,
    branchId: doc.branchId,
    departmentId: doc.departmentId,
    courseId: doc.courseId,
    batchId: doc.batchId,
    sectionId: doc.sectionId,
    years: doc.years,
  };
}

// -----------------------------------------------------------------------
// POST /api/student-attendance/:studentId/mark
// Body: {
//   date, yearNumber, semesterLabel,
//   period, subjectId, subjectName,
//   collegeId, branchId, departmentId, batchId, sectionId, classId, shiftId, room,
//   status, markedById (teacher), isSpecialClass, specialClassNote, isSubstitute,
//   remarks, userId (acting user)
// }
// Marks (or updates) ONE period's attendance for ONE student on ONE date.
// -----------------------------------------------------------------------
export const markPeriodAttendance = async (req, res) => {
  try {
    const { studentId } = req.params;
    const {
      date, yearNumber, semesterLabel,
      period, subjectId, subjectName,
      collegeId, branchId, departmentId, batchId, sectionId, classId, shiftId, room,
      status, markedById, isSpecialClass, specialClassNote, isSubstitute,
      remarks,
    } = req.body;

    const actingUserId = requireUser(req, res);
    if (!actingUserId) return;

    if (!date) return res.status(400).json({ message: "date is required" });
    if (!yearNumber) return res.status(400).json({ message: "yearNumber is required" });
    if (!period?.trim()) return res.status(400).json({ message: "period is required" });
    if (!status) return res.status(400).json({ message: "status is required" });
    if (!classId) return res.status(400).json({ message: "classId is required" });

    const actingUser = await loadActingUser(actingUserId, res);
    if (!actingUser) return;

    const student = await Student.findById(studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    let markedByName = null;
    if (markedById) {
      const teacher = await Teacher.findById(markedById);
      markedByName = teacher?.name || null;
    }

    const attendanceDoc = await getOrCreateAttendanceDoc(studentId);
    if (!attendanceDoc) return res.status(404).json({ message: "Could not resolve student attendance record" });

    const day = locateOrCreateDay(attendanceDoc, date, { yearNumber, semesterLabel });

    const existingPeriod = day.periods.find(
      (p) => p.period === period && String(p.classId) === String(classId)
    );

    const periodPayload = {
      period: period.trim(),
      subjectId: subjectId || null,
      subjectName: subjectName || null,
      collegeId: collegeId || student.collegeId,
      branchId: branchId || student.branchId,
      departmentId: departmentId || student.departmentId,
      batchId: batchId || student.batchId,
      sectionId: sectionId || student.sectionId,
      classId,
      shiftId: shiftId || null,
      room: room || null,
      isSpecialClass: Boolean(isSpecialClass),
      specialClassNote: specialClassNote || null,
      isSubstitute: Boolean(isSubstitute),
      status,
      markedBy: markedById || null,
      markedByName,
      markedAt: new Date(),
      remarks: remarks || "",
      lastEditedBy: actingUserId,
      lastEditedAt: new Date(),
    };

    if (existingPeriod) {
      Object.assign(existingPeriod, periodPayload);
    } else {
      day.periods.push(periodPayload);
    }

    recomputeDayRollup(day);
    await attendanceDoc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} marked ${student.userId?.name} (Roll ${student.roll}) as "${status}" for ${period} on ${new Date(date).toDateString()}.`,
    });

    if (status === "Absent") {
      await notifyStudentsAbsent({ studentIds: [studentId], period: period.trim(), subjectName, date, actingUserId });
    }

    return res.status(200).json(shapeAttendanceDoc(attendanceDoc));
  } catch (error) {
    console.error("MARK PERIOD ATTENDANCE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// -----------------------------------------------------------------------
// POST /api/student-attendance/bulk-mark
// Body: { classId, date, yearNumber, semesterLabel, period, subjectId, subjectName,
//         collegeId, branchId, departmentId, batchId, sectionId, shiftId, room,
//         markedById, entries: [{ studentId, status, remarks }], userId }
// Marks the same period for an entire class in one call — the common
// "take attendance for this period" flow.
// -----------------------------------------------------------------------
export const bulkMarkPeriodAttendance = async (req, res) => {
  try {
    const {
      classId, date, yearNumber, semesterLabel,
      period, subjectId, subjectName,
      collegeId, branchId, departmentId, batchId, sectionId, shiftId, room,
      markedById, entries,
    } = req.body;

    const actingUserId = requireUser(req, res);
    if (!actingUserId) return;
    if (!Array.isArray(entries) || entries.length === 0) {
      return res.status(400).json({ message: "entries[] is required" });
    }
    if (!classId) return res.status(400).json({ message: "classId is required" });
    if (!period?.trim()) return res.status(400).json({ message: "period is required" });
    if (!date) return res.status(400).json({ message: "date is required" });
    if (!yearNumber) return res.status(400).json({ message: "yearNumber is required" });

    const actingUser = await loadActingUser(actingUserId, res);
    if (!actingUser) return;

    // Teachers must enter student attendance before the period ends.
    if (markedById) {
      const { ended } = await getPeriodEndStatus(markedById, classId, period.trim());
      if (ended) {
        return res.status(403).json({
          message: "This period has ended. Student attendance must be entered before the period ends.",
        });
      }
    }

    let markedByName = null;
    if (markedById) {
      const teacher = await Teacher.findById(markedById);
      markedByName = teacher?.name || null;
    }

    const results = [];
    const failures = [];

    for (const entry of entries) {
      try {
        const attendanceDoc = await getOrCreateAttendanceDoc(entry.studentId);
        if (!attendanceDoc) {
          failures.push({ studentId: entry.studentId, message: "Student not found" });
          continue;
        }

        const day = locateOrCreateDay(attendanceDoc, date, { yearNumber, semesterLabel });
        const existingPeriod = day.periods.find(
          (p) => p.period === period && String(p.classId) === String(classId)
        );

        const periodPayload = {
          period: period.trim(),
          subjectId: subjectId || null,
          subjectName: subjectName || null,
          collegeId: collegeId || attendanceDoc.collegeId,
          branchId: branchId || attendanceDoc.branchId,
          departmentId: departmentId || attendanceDoc.departmentId,
          batchId: batchId || attendanceDoc.batchId,
          sectionId: sectionId || attendanceDoc.sectionId,
          classId,
          shiftId: shiftId || null,
          room: room || null,
          status: entry.status,
          markedBy: markedById || null,
          markedByName,
          markedAt: new Date(),
          remarks: entry.remarks || "",
          lastEditedBy: actingUserId,
          lastEditedAt: new Date(),
        };

        if (existingPeriod) {
          Object.assign(existingPeriod, periodPayload);
        } else {
          day.periods.push(periodPayload);
        }

        recomputeDayRollup(day);
        await attendanceDoc.save();
        results.push(entry.studentId);
      } catch (err) {
        failures.push({ studentId: entry.studentId, message: err.message });
      }
    }

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} marked attendance for ${period} on ${new Date(date).toDateString()} — ${results.length} student(s) updated${failures.length ? `, ${failures.length} failed` : ""}.`,
    });

    const absentIds = entries.filter((e) => e.status === "Absent" && results.includes(e.studentId)).map((e) => e.studentId);
    if (absentIds.length) {
      await notifyStudentsAbsent({ studentIds: absentIds, period: period.trim(), subjectName, date, actingUserId });
    }

    return res.status(200).json({ updated: results.length, failed: failures });
  } catch (error) {
    console.error("BULK MARK ATTENDANCE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// -----------------------------------------------------------------------
// GET /api/student-attendance/:studentId
// Full attendance document for one student.
// -----------------------------------------------------------------------
export const getStudentAttendance = async (req, res) => {
  try {
    const doc = await StudentAttendance.findOne({ studentId: req.params.studentId });
    if (!doc) return res.status(200).json(null); // no attendance recorded yet — not an error
    return res.status(200).json(shapeAttendanceDoc(doc));
  } catch (error) {
    console.error("GET STUDENT ATTENDANCE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// -----------------------------------------------------------------------
// GET /api/student-attendance/:studentId/day?date=2026-08-26
// One day's periods for a student.
// -----------------------------------------------------------------------
export const getStudentDayAttendance = async (req, res) => {
  try {
    const { date } = req.query;
    if (!date) return res.status(400).json({ message: "date query param is required" });

    const doc = await StudentAttendance.findOne({ studentId: req.params.studentId });
    if (!doc) return res.status(200).json(null);

    const d = startOfDay(date);
    const yearEntry = doc.years.find((y) => y.year === d.getFullYear());
    const monthEntry = yearEntry?.months.find((m) => m.month === d.getMonth() + 1);
    const dayEntry = monthEntry?.days.find((day) => sameDay(day.date, d));

    return res.status(200).json(dayEntry || null);
  } catch (error) {
    console.error("GET STUDENT DAY ATTENDANCE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// -----------------------------------------------------------------------
// GET /api/student-attendance/:studentId/month?year=2026&month=8
// A month's days (for calendar views) for a student.
// -----------------------------------------------------------------------
export const getStudentMonthAttendance = async (req, res) => {
  try {
    const { year, month } = req.query;
    if (!year || !month) return res.status(400).json({ message: "year and month query params are required" });

    const student = await Student.findById(req.params.studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const attendanceDoc = await StudentAttendance.findOne({ studentId: req.params.studentId });

    const y = Number(year);
    const m = Number(month);
    const yearEntry = attendanceDoc?.years.find((y2) => y2.year === y);
    const monthEntry = yearEntry?.months.find((mm) => mm.month === m);

    return res.status(200).json({ days: (monthEntry?.days || []).filter((d) => !isUnmarkedDay(d)) });
  } catch (error) {
    console.error("GET STUDENT MONTH ATTENDANCE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// -----------------------------------------------------------------------
// GET /api/student-attendance/:studentId/summary?year=2026
// Attendance percentage summary — overall and per month — for a student,
// optionally scoped to a calendar year.
// -----------------------------------------------------------------------
export const getStudentAttendanceSummary = async (req, res) => {
  try {
    const { year } = req.query;

    const doc = await StudentAttendance.findOne({ studentId: req.params.studentId });
    if (!doc) {
      return res.status(200).json({ overallPct: 0, monthPct: 0, todayStatus: "Not marked" });
    }

    const yearsToScan = year ? doc.years.filter((y) => y.year === Number(year)) : doc.years;

    let totalDays = 0;
    let presentDays = 0;
    const monthBreakdown = [];

    yearsToScan.forEach((y) => {
      y.months.forEach((m) => {
        const scoredDays = m.days.filter((d) =>
          !["Week Off", "Holiday"].includes(d.dayStatus) && !isUnmarkedDay(d)
        );
        const presentInMonth = scoredDays.filter((d) =>
          ["Present", "Half Day", "Paid Leave"].includes(d.dayStatus)
        ).length;

        totalDays += scoredDays.length;
        presentDays += presentInMonth;

        monthBreakdown.push({
          year: y.year,
          month: m.month,
          totalDays: scoredDays.length,
          presentDays: presentInMonth,
          pct: scoredDays.length ? Math.round((presentInMonth / scoredDays.length) * 100) : 0,
        });
      });
    });

    const overallPct = totalDays ? Math.round((presentDays / totalDays) * 100) : 0;

    // Today's status, if recorded.
    const today = startOfDay(new Date());
    const todayYear = doc.years.find((y) => y.year === today.getFullYear());
    const todayMonth = todayYear?.months.find((m) => m.month === today.getMonth() + 1);
    const todayEntry = todayMonth?.days.find((d) => sameDay(d.date, today));

    const currentCalMonth = today.getMonth() + 1;
    const currentCalYear = today.getFullYear();
    const thisMonthEntry = monthBreakdown.find((m) => m.year === currentCalYear && m.month === currentCalMonth);

    return res.status(200).json({
      overallPct,
      monthPct: thisMonthEntry?.pct ?? 0,
      todayStatus: todayEntry && !isUnmarkedDay(todayEntry) ? todayEntry.dayStatus : "Not marked",
      monthBreakdown,
    });
  } catch (error) {
    console.error("GET STUDENT ATTENDANCE SUMMARY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// -----------------------------------------------------------------------
// GET /api/student-attendance/summary-bulk?studentIds=id1,id2,id3
// Batched summary for many students at once (e.g. a class roster table),
// mirroring the shape getStudentAttendanceSummary returns per student,
// keyed by studentId.
// -----------------------------------------------------------------------
export const getBulkAttendanceSummary = async (req, res) => {
  try {
    const { studentIds } = req.query;
    if (!studentIds) return res.status(400).json({ message: "studentIds query param is required" });

    const ids = studentIds.split(",").filter(Boolean);
    const docs = await StudentAttendance.find({ studentId: { $in: ids } });

    const today = startOfDay(new Date());
    const result = {};

    docs.forEach((doc) => {
      let totalDays = 0;
      let presentDays = 0;

      doc.years.forEach((y) => {
        y.months.forEach((m) => {
          const scoredDays = m.days.filter((d) => !["Week Off", "Holiday"].includes(d.dayStatus) && !isUnmarkedDay(d));
          totalDays += scoredDays.length;
          presentDays += scoredDays.filter((d) => ["Present", "Half Day", "Paid Leave"].includes(d.dayStatus)).length;
        });
      });

      const todayYear = doc.years.find((y) => y.year === today.getFullYear());
      const todayMonthEntry = todayYear?.months.find((m) => m.month === today.getMonth() + 1);
      const todayEntry = todayMonthEntry?.days.find((d) => sameDay(d.date, today));

      result[String(doc.studentId)] = {
        overallPct: totalDays ? Math.round((presentDays / totalDays) * 100) : 0,
        todayStatus: todayEntry && !isUnmarkedDay(todayEntry) ? todayEntry.dayStatus : "Not marked",
      };
    });

    return res.status(200).json(result);
  } catch (error) {
    console.error("GET BULK ATTENDANCE SUMMARY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// -----------------------------------------------------------------------
// PATCH /api/student-attendance/:studentId/override
// Body: { date, period, classId, status, note, userId }
// Manual override by a master/director/HOD after the fact.
// -----------------------------------------------------------------------
export const overridePeriodAttendance = async (req, res) => {
  try {
    const {
      date, period, classId, status, note,
      subjectId, subjectName, collegeId, branchId, departmentId,
      batchId, sectionId, shiftId, room,
    } = req.body;
    const actingUserId = requireUser(req, res);
    if (!actingUserId) return;
    if (!date || !period?.trim() || !classId || !status) {
      return res.status(400).json({ message: "date, period, classId and status are required" });
    }

    const actingUser = await loadActingUser(actingUserId, res);
    if (!actingUser) return;

    const student = await Student.findById(req.params.studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    const attendanceDoc = await getOrCreateAttendanceDoc(req.params.studentId);
    if (!attendanceDoc) return res.status(404).json({ message: "Could not resolve student attendance record" });

    const dayEntry = locateOrCreateDay(attendanceDoc, date, {
      yearNumber: student.currentYearNumber,
      semesterLabel: null,
    });

    let periodEntry = dayEntry.periods.find(
      (p) => p.period === period.trim() && String(p.classId) === String(classId)
    );

    if (!periodEntry) {
      dayEntry.periods.push({
        period: period.trim(),
        subjectId: subjectId || null,
        subjectName: subjectName || null,
        collegeId: collegeId || student.collegeId,
        branchId: branchId || student.branchId,
        departmentId: departmentId || student.departmentId,
        batchId: batchId || student.batchId,
        sectionId: sectionId || student.sectionId,
        classId,
        shiftId: shiftId || null,
        room: room || null,
        status,
      });
      periodEntry = dayEntry.periods[dayEntry.periods.length - 1];
    }

    periodEntry.override = {
      status,
      note: note || null,
      editedBy: actingUserId,
      editedAt: new Date(),
    };
    periodEntry.status = status;
    periodEntry.lastEditedBy = actingUserId;
    periodEntry.lastEditedAt = new Date();

    recomputeDayRollup(dayEntry);
    await attendanceDoc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} overrode ${period} attendance to "${status}" for ${new Date(date).toDateString()}.`,
    });

    if (status === "Absent") {
      await notifyStudentsAbsent({ studentIds: [req.params.studentId], period: period.trim(), subjectName, date, actingUserId });
    }

    return res.status(200).json(dayEntry);
  } catch (error) {
    console.error("OVERRIDE ATTENDANCE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/**
 * Add these two exports to studentAttendanceController.js, alongside the
 * existing ones. They mirror teacherAttendanceController's markDayStatus
 * and bulkMarkMonthPresent, adapted to the student/period-based schema.
 */

// -----------------------------------------------------------------------
// PATCH /api/student-attendance/:studentId/day
// Body: { date, dayStatus, classId, yearNumber, semesterLabel, note, userId }
// Sets the WHOLE day's status directly (used by "Mark Day"), without
// touching individual periods — mirrors teacherController's
// markDayStatus. If periods already exist for that day, dayStatus is
// simply overwritten; recomputeDayRollup is skipped since this is an
// explicit manual override of the whole day, not a period-driven rollup.
// -----------------------------------------------------------------------
export const markStudentDayStatus = async (req, res) => {
  try {
    const { date, dayStatus, classId, yearNumber, semesterLabel, note, leaveTypeId } = req.body;
    const actingUserId = requireUser(req, res);
    if (!actingUserId) return;

    if (!date) return res.status(400).json({ message: "date is required" });
    if (!dayStatus) return res.status(400).json({ message: "dayStatus is required" });
    if (!yearNumber) return res.status(400).json({ message: "yearNumber is required" });

    const validStatuses = ["Present", "Absent", "Half Day", "Paid Leave", "Unpaid Leave", "Week Off", "Holiday"];
    if (!validStatuses.includes(dayStatus)) {
      return res.status(400).json({ message: `dayStatus must be one of: ${validStatuses.join(", ")}` });
    }

    const actingUser = await loadActingUser(actingUserId, res);
    if (!actingUser) return;

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    const attendanceDoc = await getOrCreateAttendanceDoc(req.params.studentId);
    if (!attendanceDoc) return res.status(404).json({ message: "Could not resolve student attendance record" });

    const day = locateOrCreateDay(attendanceDoc, date, { yearNumber, semesterLabel });

    day.dayStatus = dayStatus;
    day.isWeekOff = dayStatus === "Week Off";
    day.isHoliday = dayStatus === "Holiday";
    if (leaveTypeId !== undefined) day.leaveTypeId = leaveTypeId || null;
    if (note !== undefined) day.remarks = note;

    // If the day already has scored periods, bring them in line with the
    // manual override so period-level views don't contradict the day
    // status shown on the calendar.
    if (day.periods.length > 0) {
      const periodStatusMap = {
        Present: "Present", Absent: "Absent", "Half Day": "Half Day",
        "Paid Leave": "Paid Leave", "Unpaid Leave": "Leave",
        "Week Off": "Upcoming", Holiday: "Upcoming",
      };
      const mapped = periodStatusMap[dayStatus];
      if (mapped) {
        day.periods.forEach((p) => {
          p.status = mapped;
          p.lastEditedBy = actingUserId;
          p.lastEditedAt = new Date();
        });
        day.totalPeriods = day.periods.length;
        day.presentPeriods = ["Present", "Half Day"].includes(dayStatus) ? day.periods.length : 0;
      }
    }

    await attendanceDoc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} marked ${student.userId?.name} (Roll ${student.roll}) as "${dayStatus}" for the whole day on ${new Date(date).toDateString()}.`,
    });

    if (dayStatus === "Absent") {
      await notifyStudentsAbsent({ studentIds: [req.params.studentId], date, wholeDay: true, actingUserId });
    }

    return res.status(200).json(day);
  } catch (error) {
    console.error("MARK STUDENT DAY STATUS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// -----------------------------------------------------------------------
// POST /api/student-attendance/:studentId/bulk-mark-month-present
// Body: { year, month, userId }
// Marks every currently-Absent day in the given calendar month as
// Present for this one student — mirrors teacherController's
// bulkMarkMonthPresent.
// -----------------------------------------------------------------------
export const bulkMarkMonthPresentForStudent = async (req, res) => {
  try {
    const { year, month } = req.body;
    const actingUserId = requireUser(req, res);
    if (!actingUserId) return;
    if (!year || !month) return res.status(400).json({ message: "year and month are required" });

    const actingUser = await loadActingUser(actingUserId, res);
    if (!actingUser) return;

    const student = await Student.findById(req.params.studentId).populate("userId", "name");
    if (!student) return res.status(404).json({ message: "Student not found" });

    const doc = await StudentAttendance.findOne({ studentId: req.params.studentId });
    if (!doc) return res.status(200).json({ updated: 0 });

    const yearEntry = doc.years.find((y) => y.year === Number(year));
    const monthEntry = yearEntry?.months.find((m) => m.month === Number(month));
    if (!monthEntry) return res.status(200).json({ updated: 0 });

    let updated = 0;
    monthEntry.days.forEach((day) => {
      if (day.dayStatus === "Absent") {
        day.dayStatus = "Present";
        day.periods.forEach((p) => {
          if (p.status === "Absent") {
            p.status = "Present";
            p.lastEditedBy = actingUserId;
            p.lastEditedAt = new Date();
          }
        });
        day.presentPeriods = day.totalPeriods;
        updated++;
      }
    });

    if (updated > 0) await doc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} marked ${updated} absent day(s) as Present for ${student.userId?.name} (Roll ${student.roll}) in ${month}/${year}.`,
    });

    return res.status(200).json({ updated });
  } catch (error) {
    console.error("BULK MARK MONTH PRESENT (STUDENT) ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};