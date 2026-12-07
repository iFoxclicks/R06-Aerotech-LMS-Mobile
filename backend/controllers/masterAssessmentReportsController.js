import College from "../models/collegeModel.js";
import Course from "../models/courseModel.js";
import Student from "../models/studentModel.js";
import Assessment from "../models/assessmentModel.js";
import StudentSubjectProgress from "../models/studentProgressModel.js";

/* ------------------------------------------------------------------ */
/*  Master Console → Assessment Reports                                */
/*                                                                     */
/*  GET /api/master-dashboard/assessment-reports        (list payload) */
/*  GET /api/master-dashboard/assessment-reports/:id    (one report)   */
/*                                                                     */
/*  Both read the permanent attempt history stored on                  */
/*  StudentSubjectProgress (units[].attempts + finalAssessment.attempts)*/
/*  and never mutate anything. The page does its own filtering and     */
/*  roll-ups in the browser, so changing a filter is instant.          */
/* ------------------------------------------------------------------ */

const ROW_CAP = 8000;
const idStr = (v) => (v ? String(v) : "");

// Same rule the student-stats roll-up uses, so every page agrees on "passed".
// "r" = submitted but still waiting for teacher approval (neither pass nor fail).
const outcomeOf = (at) => {
  if (at.status === "PendingApproval") return "r";
  if (at.passOverride !== null && at.passOverride !== undefined) return at.passOverride ? "p" : "f";
  return at.passed === true ? "p" : "f";
};
const pctOf = (at) => {
  if (at.scorePercentage != null) return Math.round(at.scorePercentage);
  const total = at.totalMarks ?? 0;
  return total ? Math.round(((at.earnedMarks ?? 0) / total) * 100) : 0;
};
const minutesTaken = (at) => {
  if (!at.startedAt || !at.submittedAt) return null;
  const m = (new Date(at.submittedAt) - new Date(at.startedAt)) / 60000;
  return Number.isFinite(m) && m >= 0 && m < 24 * 60 ? Math.round(m * 10) / 10 : null;
};
const totalMarksOf = (a) => {
  if (a.marksBreakdown?.length) return a.marksBreakdown.reduce((s, t) => s + t.marks * t.count, 0);
  if (a.marksPerQuestion != null && a.questionCount != null) return a.marksPerQuestion * a.questionCount;
  return null;
};

async function loadStructure() {
  const colleges = await College.find().select("name branches.departments._id branches.departments.name").lean();
  const deptName = new Map();
  const out = colleges.map((c) => {
    const depts = [];
    for (const b of c.branches || []) {
      for (const d of b.departments || []) {
        deptName.set(idStr(d._id), d.name);
        depts.push({ id: idStr(d._id), name: d.name });
      }
    }
    return { id: idStr(c._id), name: c.name, depts };
  });
  return { colleges: out, deptName };
}

// subjectId -> { name, code, course } and unitId -> name, from the course tree.
async function loadCourseNames(courseIds) {
  const subject = new Map();
  const unit = new Map();
  if (!courseIds.length) return { subject, unit };
  const courses = await Course.find({ _id: { $in: courseIds } })
    .select("name years.semesters.subjects._id years.semesters.subjects.name years.semesters.subjects.code years.semesters.subjects.units._id years.semesters.subjects.units.name")
    .lean();
  for (const c of courses) {
    for (const y of c.years || []) {
      for (const sem of y.semesters || []) {
        for (const sub of sem.subjects || []) {
          subject.set(idStr(sub._id), { name: sub.name, code: sub.code || "", course: c.name });
          for (const u of sub.units || []) unit.set(idStr(u._id), u.name);
        }
      }
    }
  }
  return { subject, unit };
}

async function loadStudents(ids, deptName) {
  if (!ids.size) return [];
  const rows = await Student.find({ _id: { $in: [...ids] } })
    .select("userId collegeId departmentId roll currentYearNumber")
    .populate("userId", "name")
    .lean();
  return rows.map((s) => ({
    i: idStr(s._id),
    n: s.userId?.name || "Student",
    r: s.roll || "",
    c: idStr(s.collegeId),
    d: idStr(s.departmentId),
    dn: deptName.get(idStr(s.departmentId)) || "",
    y: s.currentYearNumber || 1,
  }));
}

const ATTEMPT_FIELDS = [
  "attemptNumber", "assessmentId", "status", "scorePercentage", "passed", "passOverride",
  "totalMarks", "earnedMarks", "startedAt", "submittedAt", "autoSubmitted",
];

/* ---------------- LIST ---------------- */

export const getAssessmentReports = async (req, res) => {
  try {
    const { colleges, deptName } = await loadStructure();

    const assessmentDocs = await Assessment.find()
      .select("-questions -universityPapers -questionSourcing")
      .lean();

    if (!assessmentDocs.length) {
      return res.status(200).json({ generatedAt: new Date().toISOString(), hasData: false, colleges, assessments: [], attempts: [], students: [] });
    }

    const { subject, unit } = await loadCourseNames([...new Set(assessmentDocs.map((a) => idStr(a.courseId)))]);

    const assessments = assessmentDocs.map((a) => ({
      id: idStr(a._id),
      title: a.title,
      type: a.type, // "Unit" | "Final"
      subjectId: idStr(a.subjectId),
      subject: subject.get(idStr(a.subjectId))?.name || "Subject",
      code: subject.get(idStr(a.subjectId))?.code || "",
      course: subject.get(idStr(a.subjectId))?.course || "",
      unit: a.unitId ? unit.get(idStr(a.unitId)) || "" : "",
      year: a.yearNumber,
      sem: a.semesterNumber,
      passPct: a.passMarks != null ? null : a.passPercentage ?? 80,
      maxAttempts: a.maxAttempts ?? null,
      timeLimit: a.timeLimitMinutes ?? null,
      status: a.status,
      totalMarks: totalMarksOf(a),
    }));
    const known = new Set(assessments.map((a) => a.id));

    const select = [
      "studentId",
      ...ATTEMPT_FIELDS.map((f) => `units.attempts.${f}`),
      ...ATTEMPT_FIELDS.map((f) => `finalAssessment.attempts.${f}`),
    ].join(" ");
    const progress = await StudentSubjectProgress.find().select(select).lean();

    const attempts = [];
    const studentIds = new Set();
    const push = (sid, list) => {
      for (const at of list || []) {
        if (at.status === "InProgress" || !at.submittedAt) continue;
        const aid = idStr(at.assessmentId);
        if (!known.has(aid)) continue;
        attempts.push({
          a: aid,
          s: sid,
          no: at.attemptNumber || 1,
          pct: pctOf(at),
          ex: at.earnedMarks ?? null,
          tm: at.totalMarks ?? null,
          o: outcomeOf(at),
          at: new Date(at.submittedAt).toISOString(),
          mt: minutesTaken(at),
          au: at.autoSubmitted ? 1 : 0,
        });
        studentIds.add(sid);
      }
    };
    for (const p of progress) {
      const sid = idStr(p.studentId);
      for (const u of p.units || []) push(sid, u.attempts);
      push(sid, p.finalAssessment?.attempts);
    }

    attempts.sort((x, y) => (x.at < y.at ? 1 : -1));
    const truncated = attempts.length > ROW_CAP;
    const rows = truncated ? attempts.slice(0, ROW_CAP) : attempts;

    const usedStudents = new Set(rows.map((r) => r.s));
    const students = await loadStudents(usedStudents, deptName);

    return res.status(200).json({
      generatedAt: new Date().toISOString(),
      hasData: rows.length > 0,
      truncated,
      totalAttempts: attempts.length,
      colleges,
      assessments,
      attempts: rows,
      students,
    });
  } catch (err) {
    console.error("MASTER ASSESSMENT REPORTS ERROR:", err);
    return res.status(500).json({ message: "Could not load assessment reports" });
  }
};

/* ---------------- DETAIL ---------------- */

export const getAssessmentReportDetail = async (req, res) => {
  try {
    const { id } = req.params;
    if (!/^[a-f\d]{24}$/i.test(id)) return res.status(400).json({ message: "Invalid assessment id" });

    const a = await Assessment.findById(id).lean();
    if (!a) return res.status(404).json({ message: "Assessment not found" });

    const { deptName, colleges } = await loadStructure();
    const { subject, unit } = await loadCourseNames([idStr(a.courseId)]);

    const questionMeta = new Map();
    for (const q of a.questions || []) {
      questionMeta.set(idStr(q._id), {
        id: idStr(q._id),
        prompt: String(q.prompt || "").slice(0, 400),
        type: q.type,
        options: (q.options || []).map((o) => ({ t: String(o.text || ""), c: !!o.isCorrect })),
        answer: String(q.correctAnswerText || q.generatedAnswer || "").slice(0, 1200),
        explanation: String(q.explanation || "").slice(0, 600),
        marks: q.marks,
        topic: q.topic || "",
        a: 0,
        w: 0,
      });
    }
    const topicMap = new Map();

    const select = [
      "studentId",
      ...ATTEMPT_FIELDS.map((f) => `units.attempts.${f}`),
      ...ATTEMPT_FIELDS.map((f) => `finalAssessment.attempts.${f}`),
      "units.attempts.answers.questionId",
      "units.attempts.answers.isCorrect",
      "units.attempts.answers.topic",
      "finalAssessment.attempts.answers.questionId",
      "finalAssessment.attempts.answers.isCorrect",
      "finalAssessment.attempts.answers.topic",
    ].join(" ");
    const progress = await StudentSubjectProgress.find({ subjectId: a.subjectId }).select(select).lean();

    const attempts = [];
    const studentIds = new Set();
    const take = (sid, list) => {
      for (const at of list || []) {
        if (idStr(at.assessmentId) !== id) continue;
        if (at.status === "InProgress" || !at.submittedAt) continue;
        attempts.push({
          s: sid,
          no: at.attemptNumber || 1,
          pct: pctOf(at),
          ex: at.earnedMarks ?? null,
          tm: at.totalMarks ?? null,
          o: outcomeOf(at),
          at: new Date(at.submittedAt).toISOString(),
          mt: minutesTaken(at),
          au: at.autoSubmitted ? 1 : 0,
        });
        studentIds.add(sid);
        for (const ans of at.answers || []) {
          if (ans.isCorrect === null || ans.isCorrect === undefined) continue;
          const qm = questionMeta.get(idStr(ans.questionId));
          if (qm) {
            qm.a += 1;
            if (ans.isCorrect === false) qm.w += 1;
          }
          const topic = ans.topic || qm?.topic;
          if (topic) {
            const t = topicMap.get(topic) || { t: topic, a: 0, w: 0 };
            t.a += 1;
            if (ans.isCorrect === false) t.w += 1;
            topicMap.set(topic, t);
          }
        }
      }
    };
    for (const p of progress) {
      const sid = idStr(p.studentId);
      for (const u of p.units || []) take(sid, u.attempts);
      take(sid, p.finalAssessment?.attempts);
    }

    attempts.sort((x, y) => (x.at < y.at ? 1 : -1));
    const students = await loadStudents(studentIds, deptName);

    const hardQuestions = [...questionMeta.values()]
      .filter((q) => q.a >= 3)
      .sort((x, y) => y.w / y.a - x.w / x.a || y.a - x.a)
      .slice(0, 8);
    const topics = [...topicMap.values()]
      .filter((t) => t.a >= 3)
      .sort((x, y) => y.w / y.a - x.w / x.a || y.a - x.a)
      .slice(0, 10);

    const sub = subject.get(idStr(a.subjectId));
    return res.status(200).json({
      generatedAt: new Date().toISOString(),
      colleges,
      assessment: {
        id,
        title: a.title,
        type: a.type,
        subject: sub?.name || "Subject",
        code: sub?.code || "",
        course: sub?.course || "",
        unit: a.unitId ? unit.get(idStr(a.unitId)) || "" : "",
        year: a.yearNumber,
        sem: a.semesterNumber,
        passPct: a.passMarks != null ? null : a.passPercentage ?? 80,
        passMarks: a.passMarks ?? null,
        maxAttempts: a.maxAttempts ?? null,
        timeLimit: a.timeLimitMinutes ?? null,
        status: a.status,
        totalMarks: totalMarksOf(a),
        questionCount: (a.questions || []).length,
        createdAt: a.createdAt,
      },
      attempts,
      students,
      hardQuestions,
      topics,
    });
  } catch (err) {
    console.error("MASTER ASSESSMENT REPORT DETAIL ERROR:", err);
    return res.status(500).json({ message: "Could not load this assessment report" });
  }
};