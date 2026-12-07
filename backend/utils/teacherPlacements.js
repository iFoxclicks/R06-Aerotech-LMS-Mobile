// Multi-college teaching ("placements").
//
// A person is ONE User. Every college they teach in has its OWN Teacher document (own employee ID,
// branch, departments, timetable, attendance, payroll). Rules enforced across the API:
//   * Only people who hold the MASTER role may have Teacher documents in more than one college.
//   * Everyone else has exactly one Teacher document (unchanged behaviour).
// A teacher-portal request says which college it is working in with the `x-teaching-college` header
// (set by the front-end college switcher). Without the header we fall back to the first Active
// placement, which for single-college teachers is exactly the one Teacher document they always had.
import Teacher from "../models/teacherModel.js";
import College from "../models/collegeModel.js";
import { hasRole } from "./userRoles.js";

export const TEACHING_COLLEGE_HEADER = "x-teaching-college";

const isObjectIdLike = (v) => typeof v === "string" && /^[a-f\d]{24}$/i.test(v);

// Header (or ?teachingCollegeId=) -> college id string, or null.
export function teachingCollegeHint(req) {
  const raw = req?.headers?.[TEACHING_COLLEGE_HEADER] || req?.query?.teachingCollegeId || null;
  const v = Array.isArray(raw) ? raw[0] : raw;
  return isObjectIdLike(String(v || "")) ? String(v) : null;
}

// All Teacher documents of one person, oldest first (so single-college people behave as before).
export async function listTeacherDocs(userId) {
  return Teacher.find({ userId }).sort({ createdAt: 1, _id: 1 });
}

function choose(docs, collegeId) {
  if (!docs.length) return null;
  if (collegeId) {
    const exact = docs.find((d) => String(d.collegeId) === String(collegeId));
    if (exact) return exact;
  }
  return docs.find((d) => d.status === "Active") || docs[0];
}

// The Teacher document a teacher-portal request should act on.
// `populate` mirrors the old `Teacher.findOne({ userId }).populate(...)` calls.
export async function resolveTeacher(userId, req, populate) {
  if (!userId) return null;
  let q = Teacher.find({ userId }).sort({ createdAt: 1, _id: 1 });
  if (populate) q = q.populate(...(Array.isArray(populate) ? populate : [populate]));
  const docs = await q;
  return choose(docs, teachingCollegeHint(req));
}

// Same, but also tells you whether the person has other placements.
export async function resolveTeacherWithSiblings(userId, req) {
  const docs = await listTeacherDocs(userId);
  return { teacher: choose(docs, teachingCollegeHint(req)), all: docs };
}

// Can this user be given a Teacher document in `collegeId`?
// -> { ok: true } | { ok: false, status, code, message }
export async function checkCanTeachInCollege(user, collegeId) {
  const docs = await listTeacherDocs(user._id);
  if (docs.length === 0) return { ok: true, docs };
  if (docs.some((d) => String(d.collegeId) === String(collegeId))) {
    return { ok: false, status: 409, code: "ALREADY_IN_COLLEGE", message: `${user.name} already teaches in this college.`, docs };
  }
  if (!hasRole(user, "master")) {
    return {
      ok: false,
      status: 409,
      code: "ONE_COLLEGE_ONLY",
      message: `${user.name} is not a master account, so they can teach in only one college. Only masters can be assigned to more than one college.`,
      docs,
    };
  }
  return { ok: true, docs };
}

// ---- Time-clash detection across a person's colleges ---------------------------------------
const toMin = (t) => {
  const m = /^(\d{1,2}):(\d{2})/.exec(String(t || "").trim());
  return m ? Number(m[1]) * 60 + Number(m[2]) : NaN;
};

// A master teaching in two colleges can't be in two classrooms at once. Looks at the person's OTHER
// Teacher documents (active timetable only). Returns a human message, or null when there is no clash.
export async function crossCollegeClash(teacher, { day, startTime, endTime }) {
  const s = toMin(startTime), e = toMin(endTime);
  if (!teacher?.userId || !day || Number.isNaN(s) || Number.isNaN(e)) return null;
  const uid = teacher.userId?._id || teacher.userId;
  const siblings = await Teacher.find({ userId: uid, _id: { $ne: teacher._id } }).select("collegeId timetableHistory");
  if (!siblings.length) return null;

  for (const sib of siblings) {
    const entry = (sib.timetableHistory || []).find((h) => h.isActive);
    for (const slot of entry?.slots || []) {
      if (slot.day !== day || (!slot.classId && !slot.subject)) continue;
      const ss = toMin(slot.startTime), se = toMin(slot.endTime);
      if (Number.isNaN(ss) || Number.isNaN(se)) continue;
      if (s < se && ss < e) {
        const col = await College.findById(sib.collegeId).select("name");
        return `Already teaching at ${col?.name || "another college"} on ${day} (${slot.startTime}–${slot.endTime}${slot.subject ? `, ${slot.subject}` : ""}). A teacher can't be in two colleges at the same time.`;
      }
    }
  }
  return null;
}

// Short list for the college switcher / teacher-management UI.
export async function describePlacements(userId) {
  const docs = await listTeacherDocs(userId);
  if (!docs.length) return [];
  const colleges = await College.find({ _id: { $in: docs.map((d) => d.collegeId) } }).select("name branches._id branches.label");
  const byId = new Map(colleges.map((c) => [String(c._id), c]));
  return docs.map((d) => {
    const c = byId.get(String(d.collegeId));
    const b = c?.branches?.find((x) => String(x._id) === String(d.branchId));
    return {
      teacherId: d._id,
      collegeId: d.collegeId,
      collegeName: c?.name || "College",
      branchId: d.branchId,
      branchLabel: b?.label || "",
      employeeId: d.employeeId,
      designation: d.designation,
      status: d.status,
    };
  });
}
