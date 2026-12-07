import ClassTimetable from "../models/classTimetableModel.js";
import Student from "../models/studentModel.js";
import StudentAttendance from "../models/studentAttendanceModel.js";
import Teacher from "../models/teacherModel.js";
import Notification from "../models/notificationModel.js";
import { notifyMastersInApp } from "./attendanceAlerts.js";

// "Class not taken" alert for masters.
//
// Every few minutes: for each class, look at today's timetable periods that ended a while ago. If the
// class had attendance recorded in another period today but nothing for this one, tell the masters
// the period looks missed. Needing at least one marked period that day keeps holidays and closed days
// from raising false alarms. Each period is reported once per day.

const IST_OFFSET_MS = 5.5 * 60 * 60 * 1000;
const DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
const GRACE_MIN = 20;     // wait this long after the period ends before calling it missed
const LOOKBACK_MIN = 120; // never report periods older than this (e.g. after a server restart)
const MARKED = ["Present", "Absent", "Late", "Half Day", "Permission", "Leave", "Paid Leave"];
const CHECK_EVERY_MS = 10 * 60 * 1000;

const toMinutes = (hhmm) => {
  const m = /^(\d{1,2}):(\d{2})/.exec(String(hhmm || ""));
  return m ? Number(m[1]) * 60 + Number(m[2]) : null;
};

async function periodsMarkedToday(classId, dateKey) {
  const sample = await Student.findOne({ currentClassId: classId, status: "Active" }).select("_id");
  if (!sample) return null;
  const doc = await StudentAttendance.findOne({ studentId: sample._id }).select("years").lean();
  if (!doc) return null;
  const y = Number(dateKey.slice(0, 4));
  const mo = Number(dateKey.slice(5, 7));
  const month = (doc.years || []).find((x) => x.year === y)?.months?.find((m) => m.month === mo);
  const day = (month?.days || []).find((d) => new Date(d.date).toISOString().slice(0, 10) === dateKey);
  if (!day || day.isHoliday || day.isWeekOff) return null;
  return (day.periods || [])
    .filter((p) => String(p.classId) === String(classId) && MARKED.includes(p.status))
    .map((p) => String(p.period || "").trim().toLowerCase());
}

export async function runMissedClassCheck() {
  try {
    const ist = new Date(Date.now() + IST_OFFSET_MS);
    const dateKey = ist.toISOString().slice(0, 10);
    const dayName = DAYS[ist.getUTCDay()];
    const nowMin = ist.getUTCHours() * 60 + ist.getUTCMinutes();

    const timetables = await ClassTimetable.find({ "timetableHistory.isActive": true }).lean();
    for (const tt of timetables) {
      const entry = (tt.timetableHistory || []).find((h) => h.isActive);
      const slots = (entry?.slots || []).filter((s) => {
        if (s.day !== dayName || !s.subject || !s.teacherId) return false;
        const end = toMinutes(s.endTime);
        return end != null && nowMin >= end + GRACE_MIN && nowMin <= end + LOOKBACK_MIN;
      });
      if (!slots.length) continue;

      const marked = await periodsMarkedToday(tt.classId, dateKey);
      if (!marked || !marked.length) continue; // nothing taken today -> likely a non-teaching day

      for (const s of slots) {
        const label = String(s.periodLabel || "").trim().toLowerCase();
        if (!label || marked.includes(label)) continue;

        const teacher = await Teacher.findById(s.teacherId).populate("userId", "name").lean();
        const who = teacher?.userId?.name || "the teacher";
        const message = `${s.periodLabel} (${s.subject}, ${s.startTime || ""}-${s.endTime || ""}) was not taken by ${who} on ${dateKey}: no attendance marked.`;

        const already = await Notification.exists({ type: "class_not_taken", refId: s._id, message });
        if (already) continue;

        await notifyMastersInApp({
          type: "class_not_taken",
          title: "Class not taken",
          message,
          refType: "period",
          refId: s._id,
        });
      }
    }
  } catch (err) {
    console.error("MISSED CLASS CHECK FAILED:", err.message);
  }
}

export function startMissedClassCheck() {
  setTimeout(runMissedClassCheck, 60 * 1000).unref();
  setInterval(runMissedClassCheck, CHECK_EVERY_MS).unref();
}
