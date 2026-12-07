    import mongoose from "mongoose";
    import Teacher from "../models/teacherModel.js";
    import College from "../models/collegeModel.js";
    import Course from "../models/courseModel.js";
    import Student from "../models/studentModel.js";
    import ClassTimetable from "../models/classTimetableModel.js";
    import StudentAttendance from "../models/studentAttendanceModel.js";
    import StudentLeave from "../models/studentLeaveModel.js";
    import StudentAssignment from "../models/studentAssignmentModel.js";
    import Assessment from "../models/assessmentModel.js";
    import StudentSubjectProgress from "../models/studentProgressModel.js";
    import { addLiveClient } from "../utils/liveEvents.js";
    import { resolveTeacher } from "../utils/teacherPlacements.js";

    // ---------------------------------------------------------------------------
    // helpers
    // ---------------------------------------------------------------------------
    const norm = (s) => (s || "").toString().trim().toLowerCase().replace(/\s+/g, " ");
    const DAY_MS = 86400000;

    // Attendance days are stored at UTC midnight of the *local* calendar date
    // (see startOfDay in studentAttendanceController) - mirror that exactly.
    const utcDay = (d = new Date()) => new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));

    const safe = async (fn, fallback) => {
      try {
        return await fn();
      } catch (err) {
        console.error("TEACHER DASHBOARD SECTION ERROR:", err);
        return fallback;
      }
    };

    const nameOfStudent = (s) => s?.userId?.name || "Student";

    // A resolved attempt "passes" if the teacher's explicit call says so, else the
    // computed flag. Attempts still waiting on teacher approval never count as a
    // pass OR a fail - they are reported separately as "in review".
    function attemptPassed(at) {
      if (at.status === "PendingApproval") return false;
      if (at.passOverride !== null && at.passOverride !== undefined) return at.passOverride;
      return at.passed === true;
    }

    function attemptPct(at) {
      if (at.scorePercentage != null) return at.scorePercentage;
      const total = at.totalMarks ?? 0;
      if (!total) return 0;
      const earned = at.earnedMarks ?? (at.answers || []).reduce((s, x) => s + (x.marksAwarded || 0), 0);
      return Math.round((earned / total) * 100);
    }

    // How much a teacher's result is worth by the attempt on which the student
    // finally passed. Easy to tune in one place.
    const ATTEMPT_WEIGHTS = { first: 100, second: 75, third: 50, fourthPlus: 30, notPassed: 0 };

    function perfLabel(score) {
      if (score == null) return "No data";
      if (score >= 85) return "Outstanding";
      if (score >= 70) return "Strong";
      if (score >= 55) return "Steady";
      return "Needs focus";
    }

    const emptyBuckets = () => ({ first: 0, second: 0, third: 0, fourthPlus: 0, notPassed: 0, inReview: 0, notAttempted: 0 });

    function scoreFromBuckets(b) {
      const resolved = b.first + b.second + b.third + b.fourthPlus + b.notPassed;
      if (!resolved) return { score: null, resolved: 0 };
      const pts =
        b.first * ATTEMPT_WEIGHTS.first +
        b.second * ATTEMPT_WEIGHTS.second +
        b.third * ATTEMPT_WEIGHTS.third +
        b.fourthPlus * ATTEMPT_WEIGHTS.fourthPlus;
      return { score: Math.round(pts / resolved), resolved };
    }

    function findClassPath(college, branchId, deptId, batchId, sectionId, classId) {
      const branch = college?.branches?.id(branchId);
      const dept = branch?.departments?.id(deptId);
      const batch = dept?.batches?.id(batchId);
      const section = batch?.sections?.id(sectionId);
      const cls = section?.classes?.id(classId);
      return { branch, dept, batch, section, cls };
    }

    // ---------------------------------------------------------------------------
    // CLASS TEACHER BLOCK
    // ---------------------------------------------------------------------------
    async function buildClassTeacher(teacher, college) {
      const timetables = await ClassTimetable.find({
        collegeId: teacher.collegeId,
        timetableHistory: { $elemMatch: { isActive: true, classTeacherId: teacher._id } },
      });
      if (!timetables.length) return { isClassTeacher: false, classes: [], leaves: { pending: [], pendingCount: 0 }, birthdays: [] };

      const today = utcDay();
      const year = today.getUTCFullYear();
      const month = today.getUTCMonth() + 1;
      const prev = new Date(Date.UTC(year, month - 2, 1));
      const prevYear = prev.getUTCFullYear();
      const prevMonth = prev.getUTCMonth() + 1;

      const classes = [];
      const allPendingLeaves = [];
      const allBirthdays = [];
      let pendingCount = 0;

      for (const tt of timetables) {
        const { dept, batch, section, cls } = findClassPath(college, tt.branchId, tt.departmentId, tt.batchId, tt.sectionId, tt.classId);
        const classLabel = [dept?.name, batch?.label, section?.label, cls?.label].filter(Boolean).join(" · ") || "My class";
        const shortLabel = [dept?.name, section?.label].filter(Boolean).join(" · ") || classLabel;

        const students = await Student.find({
          departmentId: tt.departmentId,
          batchId: tt.batchId,
          sectionId: tt.sectionId,
          currentClassId: tt.classId,
          status: { $ne: "Inactive" },
        }).populate("userId", "name");

        const ids = students.map((s) => s._id);
        const byId = new Map(students.map((s) => [String(s._id), s]));

        // ---- attendance: current + previous month's days, trimmed in the DB ----
        const monthDays = (y, m) => ({
          $let: {
            vars: {
              yr: { $arrayElemAt: [{ $filter: { input: "$years", as: "y", cond: { $eq: ["$$y.year", y] } } }, 0] },
            },
            in: {
              $let: {
                vars: {
                  mo: { $arrayElemAt: [{ $filter: { input: { $ifNull: ["$$yr.months", []] }, as: "m", cond: { $eq: ["$$m.month", m] } } }, 0] },
                },
                in: {
                  $map: {
                    input: { $ifNull: ["$$mo.days", []] },
                    as: "d",
                    in: {
                      date: "$$d.date",
                      dayStatus: "$$d.dayStatus",
                      totalPeriods: "$$d.totalPeriods",
                      lateCount: {
                        $size: { $filter: { input: { $ifNull: ["$$d.periods", []] }, as: "p", cond: { $eq: ["$$p.status", "Late"] } } },
                      },
                    },
                  },
                },
              },
            },
          },
        });

        const attDocs = ids.length
          ? await StudentAttendance.aggregate([
              { $match: { studentId: { $in: ids } } },
              { $project: { studentId: 1, cur: monthDays(year, month), prev: monthDays(prevYear, prevMonth) } },
            ])
          : [];

        const daysByStudent = new Map(); // studentId -> Map(dateISO -> day)
        for (const doc of attDocs) {
          const m = new Map();
          [...(doc.prev || []), ...(doc.cur || [])].forEach((d) => m.set(new Date(d.date).toISOString().slice(0, 10), d));
          daysByStudent.set(String(doc.studentId), m);
        }

        // ---- approved leave covering today (covers students not yet marked) ----
        const leaveToday = await StudentLeave.find({
          classTeacherId: teacher._id,
          classId: tt.classId,
          status: "Approved",
          fromDate: { $lte: today },
          toDate: { $gte: today },
        }).select("studentId");
        const leaveTodayIds = new Set(leaveToday.map((l) => String(l.studentId)));

        const todayKey = today.toISOString().slice(0, 10);
        const counts = { present: 0, late: 0, halfDay: 0, absent: 0, onLeave: 0, notMarked: 0, off: 0 };
        const absentees = [];
        const lateList = [];
        const roster = []; // per-student today status (powers the live roll strip)

        for (const s of students) {
          const sid = String(s._id);
          const day = daysByStudent.get(sid)?.get(todayKey);
          let status;
          if (!day) status = "notMarked";
          else if (day.dayStatus === "Holiday" || day.dayStatus === "Week Off") status = "off";
          else if (day.dayStatus === "Present") status = day.lateCount > 0 ? "late" : "present";
          else if (day.dayStatus === "Half Day") status = "halfDay";
          else if (day.dayStatus === "Paid Leave" || day.dayStatus === "Unpaid Leave") status = "onLeave";
          else if (day.dayStatus === "Absent" && (day.totalPeriods || 0) === 0) status = "notMarked"; // default value, nothing marked yet
          else status = "absent";

          if (status === "notMarked" && leaveTodayIds.has(sid)) status = "onLeave";
          counts[status]++;
          roster.push({ id: sid, name: nameOfStudent(s), roll: s.roll, status });
          if (status === "absent") absentees.push({ id: sid, name: nameOfStudent(s), roll: s.roll });
          if (status === "late") lateList.push({ id: sid, name: nameOfStudent(s), roll: s.roll });
        }

        const total = students.length;
        const marked = total - counts.notMarked - counts.off;
        const attended = counts.present + counts.late + counts.halfDay;
        const presentRate = marked > 0 ? Math.round((attended / marked) * 100) : null;

        // ---- 7-day trend ----
        const trend = [];
        for (let i = 6; i >= 0; i--) {
          const d = new Date(today.getTime() - i * DAY_MS);
          const key = d.toISOString().slice(0, 10);
          let p = 0, n = 0;
          for (const m of daysByStudent.values()) {
            const day = m.get(key);
            if (!day || day.dayStatus === "Holiday" || day.dayStatus === "Week Off") continue;
            if (day.dayStatus === "Absent" && (day.totalPeriods || 0) === 0) continue;
            n++;
            if (["Present", "Half Day", "Paid Leave"].includes(day.dayStatus)) p++;
          }
          trend.push({ date: key, label: d.toLocaleDateString("en-GB", { weekday: "short", timeZone: "UTC" }), pct: n ? Math.round((p / n) * 100) : null, present: p, total: n });
        }

        // ---- attendance watch-list (this month) ----
        const watch = [];
        for (const s of students) {
          const m = daysByStudent.get(String(s._id));
          if (!m) continue;
          let score = 0, n = 0;
          for (const [key, day] of m) {
            if (!key.startsWith(todayKey.slice(0, 7))) continue; // current month only
            if (day.dayStatus === "Holiday" || day.dayStatus === "Week Off") continue;
            if (day.dayStatus === "Absent" && (day.totalPeriods || 0) === 0) continue;
            n++;
            if (day.dayStatus === "Present" || day.dayStatus === "Paid Leave") score += 1;
            else if (day.dayStatus === "Half Day") score += 0.5;
          }
          if (n >= 3) {
            const pct = Math.round((score / n) * 100);
            if (pct < 75) watch.push({ id: String(s._id), name: nameOfStudent(s), roll: s.roll, pct, days: n });
          }
        }
        watch.sort((a, b) => a.pct - b.pct);

        // ---- birthdays: next 30 days (today included) ----
        for (const s of students) {
          if (!s.dateOfBirth) continue;
          const dob = new Date(s.dateOfBirth);
          let next = new Date(Date.UTC(today.getUTCFullYear(), dob.getUTCMonth(), dob.getUTCDate()));
          if (next < today) next = new Date(Date.UTC(today.getUTCFullYear() + 1, dob.getUTCMonth(), dob.getUTCDate()));
          const daysAway = Math.round((next - today) / DAY_MS);
          if (daysAway <= 30) {
            allBirthdays.push({
              id: String(s._id), name: nameOfStudent(s), roll: s.roll, className: shortLabel,
              date: next.toISOString().slice(0, 10), daysAway, turning: next.getUTCFullYear() - dob.getUTCFullYear(),
            });
          }
        }

        // ---- pending leave requests ----
        const pendingLeaves = await StudentLeave.find({ classTeacherId: teacher._id, classId: tt.classId, status: "Pending" })
          .sort({ createdAt: -1 })
          .limit(8)
          .populate({ path: "studentId", select: "roll userId", populate: { path: "userId", select: "name" } });
        pendingCount += await StudentLeave.countDocuments({ classTeacherId: teacher._id, classId: tt.classId, status: "Pending" });
        pendingLeaves.forEach((l) =>
          allPendingLeaves.push({
            id: String(l._id), studentId: String(l.studentId?._id || ""), name: nameOfStudent(l.studentId), roll: l.studentId?.roll,
            leaveType: l.leaveType, from: l.fromDate, to: l.toDate, days: l.totalDays, isHalfDay: l.isHalfDay,
            reason: l.reason, createdAt: l.createdAt, className: shortLabel,
          })
        );

        classes.push({
          classId: String(tt.classId), label: classLabel, shortLabel, total, counts, presentRate,
          absentees: absentees.slice(0, 10), late: lateList.slice(0, 10), roster, trend, watchlist: watch.slice(0, 6),
        });
      }

      allPendingLeaves.sort((a, b) => new Date(b.createdAt) - new Date(a.createdAt));
      allBirthdays.sort((a, b) => a.daysAway - b.daysAway);

      return {
        isClassTeacher: true,
        classes,
        leaves: { pending: allPendingLeaves.slice(0, 8), pendingCount },
        birthdays: allBirthdays.slice(0, 10),
      };
    }

    // ---------------------------------------------------------------------------
    // TEACHING PERFORMANCE BLOCK  (pass-attempt distribution per subject + overall)
    // ---------------------------------------------------------------------------
    async function buildPerformance(teacher, college, activeEntry) {
      const branch = college?.branches?.id(teacher.branchId);
      const empty = { hasData: false, overall: null, subjects: [], trend: [], weakTopics: [], atRisk: [], pendingReview: 0, malpractice: 0 };
      if (!activeEntry || !branch) return empty;

      // unique (subject, class) combos this teacher takes
      const combos = new Map();
      for (const s of activeEntry.slots || []) {
        if (!s.subject || !s.classId) continue;
        const key = `${norm(s.subject)}__${s.classId}`;
        if (!combos.has(key)) combos.set(key, s);
      }

      const courseCache = new Map();
      const subjectMap = new Map(); // norm(subject) -> aggregate
      const trendMap = new Map(); // YYYY-MM -> { sum, n }
      const topicMap = new Map();
      const atRisk = [];
      let pendingReview = 0;
      let malpractice = 0;
      const sixMonthsAgo = new Date(Date.now() - 183 * DAY_MS);
      const thirtyDaysAgo = new Date(Date.now() - 30 * DAY_MS);

      for (const slot of combos.values()) {
        const { dept, batch, section, cls } = findClassPath(college, teacher.branchId, slot.departmentId, slot.batchId, slot.sectionId, slot.classId);
        if (!dept || !cls) continue;

        const courseId = String(dept.courseId?._id ?? dept.courseId);
        if (!courseCache.has(courseId)) courseCache.set(courseId, await Course.findById(courseId));
        const course = courseCache.get(courseId);
        const semDoc = course?.years?.[cls.yearNumber - 1]?.semesters?.[cls.semesterNumber - 1];
        const subject = (semDoc?.subjects || []).find((sub) => norm(sub.name) === norm(slot.subject));
        if (!subject) continue;

        const students = await Student.find({
          batchId: slot.batchId, sectionId: slot.sectionId, departmentId: slot.departmentId,
          currentYearNumber: cls.yearNumber, currentSemesterNumber: cls.semesterNumber,
        }).populate("userId", "name");
        if (!students.length) continue;

        const progresses = await StudentSubjectProgress.find({ studentId: { $in: students.map((s) => s._id) }, subjectId: subject._id });
        const progByStudent = new Map(progresses.map((p) => [String(p.studentId), p]));
        const assessments = await Assessment.find({ subjectId: subject._id, status: "Published" });

        const key = norm(subject.name);
        if (!subjectMap.has(key)) {
          subjectMap.set(key, { key, name: subject.name, code: subject.code || "", classes: new Set(), buckets: emptyBuckets(), scoreSum: 0, scoreN: 0, assessments: 0 });
        }
        const agg = subjectMap.get(key);
        agg.classes.add([dept.name, section?.label].filter(Boolean).join(" · "));

        for (const a of assessments) {
          agg.assessments++;
          for (const s of students) {
            const p = progByStudent.get(String(s._id));
            const list = a.type === "Final"
              ? p?.finalAssessment?.attempts || []
              : p?.units?.find((u) => String(u.unitId) === String(a.unitId))?.attempts || [];
            const attempts = list
              .filter((at) => String(at.assessmentId) === String(a._id) && at.status !== "InProgress")
              .sort((x, y) => (x.attemptNumber || 0) - (y.attemptNumber || 0));

            if (!attempts.length) { agg.buckets.notAttempted++; continue; }

            // bookkeeping that applies to every submitted attempt
            for (const at of attempts) {
              if (at.status === "PendingApproval") pendingReview++;
              const when = at.submittedAt ? new Date(at.submittedAt) : null;
              if (at.exitReason === "integrity" && when && when >= thirtyDaysAgo) malpractice++;
              if (when && when >= sixMonthsAgo) {
                const k = `${when.getFullYear()}-${String(when.getMonth() + 1).padStart(2, "0")}`;
                const t = trendMap.get(k) || { sum: 0, n: 0 };
                t.sum += attemptPct(at); t.n++;
                trendMap.set(k, t);
              }
              for (const ans of at.answers || []) {
                if (!ans.topic || ans.isCorrect == null) continue;
                const t = topicMap.get(ans.topic) || { topic: ans.topic, answered: 0, wrong: 0 };
                t.answered++; if (ans.isCorrect === false) t.wrong++;
                topicMap.set(ans.topic, t);
              }
            }

            const best = Math.max(...attempts.map(attemptPct));
            agg.scoreSum += best; agg.scoreN++;

            const idx = attempts.findIndex(attemptPassed);
            if (idx >= 0) {
              const n = attempts[idx].attemptNumber || idx + 1;
              if (n === 1) agg.buckets.first++;
              else if (n === 2) agg.buckets.second++;
              else if (n === 3) agg.buckets.third++;
              else agg.buckets.fourthPlus++;
            } else if (attempts.some((at) => at.status === "PendingApproval")) {
              agg.buckets.inReview++;
            } else {
              agg.buckets.notPassed++;
              if (attempts.length >= 2) {
                atRisk.push({ id: String(s._id), name: nameOfStudent(s), roll: s.roll, subject: subject.name, attempts: attempts.length, best });
              }
            }
          }
        }
      }

      const subjects = [...subjectMap.values()].map((a) => {
        const { score, resolved } = scoreFromBuckets(a.buckets);
        const passed = a.buckets.first + a.buckets.second + a.buckets.third + a.buckets.fourthPlus;
        return {
          key: a.key, name: a.name, code: a.code, classes: [...a.classes], assessments: a.assessments,
          buckets: a.buckets, score, label: perfLabel(score), sample: resolved,
          passRate: resolved ? Math.round((passed / resolved) * 100) : null,
          firstAttemptRate: resolved ? Math.round((a.buckets.first / resolved) * 100) : null,
          avgScore: a.scoreN ? Math.round(a.scoreSum / a.scoreN) : null,
        };
      }).sort((x, y) => (y.sample || 0) - (x.sample || 0));

      const overallBuckets = emptyBuckets();
      subjects.forEach((s) => Object.keys(overallBuckets).forEach((k) => (overallBuckets[k] += s.buckets[k])));
      const { score: overallScore, resolved: overallResolved } = scoreFromBuckets(overallBuckets);
      const overallPassed = overallBuckets.first + overallBuckets.second + overallBuckets.third + overallBuckets.fourthPlus;
      const hasData = overallResolved > 0 || overallBuckets.inReview > 0;

      const trend = [...trendMap.entries()].sort(([a], [b]) => a.localeCompare(b)).map(([k, v]) => {
        const [y, m] = k.split("-").map(Number);
        return { month: new Date(y, m - 1, 1).toLocaleDateString("en-GB", { month: "short" }), avgScore: Math.round(v.sum / v.n), attempts: v.n };
      });

      const weakTopics = [...topicMap.values()]
        .filter((t) => t.answered >= 5)
        .map((t) => ({ topic: t.topic, answered: t.answered, wrongRate: Math.round((t.wrong / t.answered) * 100) }))
        .sort((a, b) => b.wrongRate - a.wrongRate)
        .slice(0, 5);

      atRisk.sort((a, b) => b.attempts - a.attempts || a.best - b.best);

      return {
        hasData,
        overall: hasData
          ? {
              score: overallScore, label: perfLabel(overallScore), buckets: overallBuckets, sample: overallResolved,
              passRate: overallResolved ? Math.round((overallPassed / overallResolved) * 100) : null,
              firstAttemptRate: overallResolved ? Math.round((overallBuckets.first / overallResolved) * 100) : null,
            }
          : null,
        subjects, trend, weakTopics, atRisk: atRisk.slice(0, 6), pendingReview, malpractice,
      };
    }

    // ---------------------------------------------------------------------------
    // ASSIGNMENTS BLOCK  (real review queue - replaces the hard-coded table)
    // ---------------------------------------------------------------------------
    async function buildAssignments(userId) {
      const base = { teacherUserIds: userId, submittedAt: { $ne: null } };
      const PENDING = ["Submitted", "Evaluated"];

      const [pendingDocs, byStatus, awaitingStudents, reviewedWeek] = await Promise.all([
        StudentAssignment.find({ ...base, status: { $in: PENDING } })
          .sort({ submittedAt: 1 })
          .limit(50)
          .populate({ path: "studentId", select: "roll userId", populate: { path: "userId", select: "name" } }),
        StudentAssignment.aggregate([{ $match: { teacherUserIds: new mongoose.Types.ObjectId(String(userId)), submittedAt: { $ne: null } } }, { $group: { _id: "$status", n: { $sum: 1 } } }]),
        StudentAssignment.countDocuments({ teacherUserIds: userId, unlocked: true, submittedAt: null }),
        StudentAssignment.countDocuments({ reviewedBy: userId, reviewedAt: { $gte: new Date(Date.now() - 7 * DAY_MS) } }),
      ]);

      const now = Date.now();
      const items = pendingDocs.map((a) => {
        const ageHours = a.submittedAt ? Math.max(0, Math.round((now - new Date(a.submittedAt).getTime()) / 3600000)) : 0;
        return {
          id: String(a._id), studentName: nameOfStudent(a.studentId), roll: a.studentId?.roll, subject: a.subjectName || "Subject",
          submittedAt: a.submittedAt, ageHours, pageCount: a.pageCount || 0, blankPages: (a.blankPageNumbers || []).length,
          status: a.status, overdue: ageHours > 48,
        };
      });

      const statusCounts = Object.fromEntries((byStatus || []).map((r) => [r._id, r.n]));
      return {
        pending: items.length,
        overdue: items.filter((i) => i.overdue).length,
        approved: (statusCounts.Approved || 0) + (statusCounts.Published || 0),
        sentBack: (statusCounts["Correction Requested"] || 0) + (statusCounts.Rejected || 0),
        awaitingStudents,
        reviewedThisWeek: reviewedWeek,
        items: items.slice(0, 6),
      };
    }

    // ---------------------------------------------------------------------------
    // GET /api/teacher-dashboard/summary
    // ---------------------------------------------------------------------------
    export const getTeacherDashboard = async (req, res) => {
      try {
        const teacher = await resolveTeacher(req.authUser.userId, req);
        if (!teacher) return res.status(404).json({ message: "Teacher not found" });

        const college = await College.findById(teacher.collegeId);
        const activeEntry = (teacher.timetableHistory || []).find((e) => e.isActive);

        const [classTeacher, performance, assignments] = await Promise.all([
          safe(() => buildClassTeacher(teacher, college), { isClassTeacher: false, classes: [], leaves: { pending: [], pendingCount: 0 }, birthdays: [] }),
          safe(() => buildPerformance(teacher, college, activeEntry), { hasData: false, overall: null, subjects: [], trend: [], weakTopics: [], atRisk: [], pendingReview: 0, malpractice: 0 }),
          safe(() => buildAssignments(req.authUser.userId), { pending: 0, overdue: 0, approved: 0, sentBack: 0, awaitingStudents: 0, reviewedThisWeek: 0, items: [] }),
        ]);

        return res.status(200).json({ generatedAt: new Date().toISOString(), classTeacher, performance, assignments });
      } catch (error) {
        console.error("GET TEACHER DASHBOARD ERROR:", error);
        return res.status(500).json({ message: "Something went wrong", error: error.message });
      }
    };

    // ---------------------------------------------------------------------------
    // GET /api/teacher-dashboard/stream   (Server-Sent Events)
    // ---------------------------------------------------------------------------
    export const streamTeacherDashboard = (req, res) => {
      res.writeHead(200, {
        "Content-Type": "text/event-stream",
        "Cache-Control": "no-cache, no-transform",
        Connection: "keep-alive",
        "X-Accel-Buffering": "no",
      });
      res.write(`retry: 3000\n`);
      res.write(`data: ${JSON.stringify({ type: "hello", at: Date.now() })}\n\n`);

      const remove = addLiveClient(res, req.authUser.userId);
      req.on("close", remove);
    };

    // ---------------------------------------------------------------------------
    // GET /api/teacher-dashboard/student-performance
    // Every student the teacher handles (across all their subject/class combos),
    // with score, attendance, monthly trends, per-subject + per-unit results and
    // weak topics. Powers the Student Performance page.
    // ---------------------------------------------------------------------------
    const monthKey = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}`;
    const monthLabel = (k) => {
      const [y, m] = k.split("-").map(Number);
      return new Date(y, m - 1, 1).toLocaleDateString("en-GB", { month: "short" });
    };
    const lastMonthKeys = (n = 6) => {
      const out = [];
      const now = new Date();
      for (let i = n - 1; i >= 0; i--) out.push(monthKey(new Date(now.getFullYear(), now.getMonth() - i, 1)));
      return out;
    };

    function attendanceStats(doc, keys) {
      const overall = { score: 0, n: 0 };
      const byMonth = new Map(keys.map((k) => [k, { score: 0, n: 0 }]));
      for (const y of doc?.years || []) {
        for (const m of y.months || []) {
          const k = `${y.year}-${String(m.month).padStart(2, "0")}`;
          for (const day of m.days || []) {
            const st = day.dayStatus;
            if (st === "Holiday" || st === "Week Off") continue;
            if (st === "Absent" && (day.totalPeriods || 0) === 0) continue; // default value, nothing marked
            const pts = st === "Present" || st === "Paid Leave" ? 1 : st === "Half Day" ? 0.5 : 0;
            overall.score += pts; overall.n++;
            if (byMonth.has(k)) { const t = byMonth.get(k); t.score += pts; t.n++; }
          }
        }
      }
      return {
        pct: overall.n ? Math.round((overall.score / overall.n) * 100) : null,
        trend: keys.map((k) => ({ month: monthLabel(k), pct: byMonth.get(k).n ? Math.round((byMonth.get(k).score / byMonth.get(k).n) * 100) : null })),
      };
    }

    function studentStatus(score, attendance) {
      if (score == null) return "No data";
      if (score < 55 || (attendance != null && attendance < 65)) return "At Risk";
      if (score < 70 || (attendance != null && attendance < 75)) return "Needs Attention";
      if (score >= 85) return "Excelling";
      return "On Track";
    }

    export const getTeacherStudentPerformance = async (req, res) => {
      try {
        const teacher = await resolveTeacher(req.authUser.userId, req);
        if (!teacher) return res.status(404).json({ message: "Teacher not found" });

        const college = await College.findById(teacher.collegeId);
        const activeEntry = (teacher.timetableHistory || []).find((e) => e.isActive);
        const empty = { generatedAt: new Date().toISOString(), hasData: false, subjects: [], classes: [], students: [] };
        if (!activeEntry || !college) return res.status(200).json(empty);

        const keys = lastMonthKeys(6);
        const combos = new Map();
        for (const s of activeEntry.slots || []) {
          if (!s.subject || !s.classId) continue;
          const k = `${norm(s.subject)}__${s.classId}`;
          if (!combos.has(k)) combos.set(k, s);
        }

        const courseCache = new Map();
        const studentMap = new Map(); // id -> record
        const subjectList = new Map();
        const classList = new Map();

        for (const slot of combos.values()) {
          const { dept, section, cls } = findClassPath(college, teacher.branchId, slot.departmentId, slot.batchId, slot.sectionId, slot.classId);
          if (!dept || !cls) continue;

          const courseId = String(dept.courseId?._id ?? dept.courseId);
          if (!courseCache.has(courseId)) courseCache.set(courseId, await Course.findById(courseId));
          const course = courseCache.get(courseId);
          const semDoc = course?.years?.[cls.yearNumber - 1]?.semesters?.[cls.semesterNumber - 1];
          const subject = (semDoc?.subjects || []).find((sub) => norm(sub.name) === norm(slot.subject));
          if (!subject) continue;

          const className = [dept.name, section?.label].filter(Boolean).join(" · ");
          classList.set(String(slot.classId), { id: String(slot.classId), label: className });
          subjectList.set(String(subject._id), { id: String(subject._id), name: subject.name, code: subject.code || "" });

          const students = await Student.find({
            batchId: slot.batchId, sectionId: slot.sectionId, departmentId: slot.departmentId,
            currentYearNumber: cls.yearNumber, currentSemesterNumber: cls.semesterNumber,
            status: { $ne: "Inactive" },
          }).populate("userId", "name");
          if (!students.length) continue;

          const progresses = await StudentSubjectProgress.find({ studentId: { $in: students.map((s) => s._id) }, subjectId: subject._id });
          const progBy = new Map(progresses.map((p) => [String(p.studentId), p]));
          const assessments = await Assessment.find({ subjectId: subject._id, status: "Published" }).select("_id unitId type");
          const unitAssessmentIds = new Map(); // unitId -> Set(assessmentId)
          assessments.filter((a) => a.type !== "Final").forEach((a) => {
            const k = String(a.unitId);
            if (!unitAssessmentIds.has(k)) unitAssessmentIds.set(k, new Set());
            unitAssessmentIds.get(k).add(String(a._id));
          });
          const finalIds = new Set(assessments.filter((a) => a.type === "Final").map((a) => String(a._id)));

          for (const s of students) {
            const sid = String(s._id);
            if (!studentMap.has(sid)) {
              studentMap.set(sid, {
                id: sid, name: nameOfStudent(s), roll: s.roll, photo: s.studentProfile || null, className,
                subjects: [], bests: [], trend: new Map(), topics: new Map(),
                passed: 0, failed: 0, inReview: 0, firstTry: 0, resolved: 0, attemptsTotal: 0, lastActive: null,
              });
            }
            const rec = studentMap.get(sid);
            const p = progBy.get(sid);

            const submitted = (list, ids) =>
              (list || []).filter((at) => at.status !== "InProgress" && (!ids || ids.has(String(at.assessmentId))));

            const processAttempts = (attempts) => {
              if (!attempts.length) return null;
              attempts.sort((a, b) => (a.attemptNumber || 0) - (b.attemptNumber || 0));
              rec.attemptsTotal += attempts.length;
              for (const at of attempts) {
                const when = at.submittedAt ? new Date(at.submittedAt) : null;
                if (when && (!rec.lastActive || when > rec.lastActive)) rec.lastActive = when;
                if (when && at.status !== "PendingApproval") {
                  const k = monthKey(when);
                  const t = rec.trend.get(k) || { sum: 0, n: 0 };
                  t.sum += attemptPct(at); t.n++;
                  rec.trend.set(k, t);
                }
                for (const ans of at.answers || []) {
                  if (!ans.topic || ans.isCorrect == null) continue;
                  const t = rec.topics.get(ans.topic) || { topic: ans.topic, answered: 0, wrong: 0 };
                  t.answered++; if (ans.isCorrect === false) t.wrong++;
                  rec.topics.set(ans.topic, t);
                }
              }
              const graded = attempts.filter((at) => at.status !== "PendingApproval");
              const pending = attempts.some((at) => at.status === "PendingApproval");
              if (!graded.length) { rec.inReview++; return { best: null, attempts: attempts.length, passed: false, inReview: true }; }
              const best = Math.max(...graded.map(attemptPct));
              const idx = graded.findIndex(attemptPassed);
              rec.resolved++;
              if (idx >= 0) { rec.passed++; if ((graded[idx].attemptNumber || idx + 1) === 1) rec.firstTry++; } else rec.failed++;
              if (pending) rec.inReview++;
              rec.bests.push(best);
              return { best, attempts: attempts.length, passed: idx >= 0, inReview: pending };
            };

            const units = (p?.units || []).slice().sort((a, b) => a.unitOrder - b.unitOrder).map((u) => {
              const r = processAttempts(submitted(u.attempts, unitAssessmentIds.get(String(u.unitId))));
              return { order: u.unitOrder, best: r?.best ?? null, attempts: r?.attempts || 0, passed: !!r?.passed, unlocked: !!u.unlocked, completed: !!u.completed };
            });
            const fr = processAttempts(submitted(p?.finalAssessment?.attempts, finalIds.size ? finalIds : null));

            const scored = [...units.map((u) => u.best), fr?.best].filter((v) => v != null);
            rec.subjects.push({
              id: String(subject._id), name: subject.name, code: subject.code || "",
              score: scored.length ? Math.round(scored.reduce((a, b) => a + b, 0) / scored.length) : null,
              completion: p?.completionPercentage || 0,
              units,
              final: fr ? { best: fr.best, attempts: fr.attempts, passed: fr.passed } : null,
            });
          }
        }

        if (!studentMap.size) return res.status(200)
          .json({ ...empty, subjects: [...subjectList.values()], classes: [...classList.values()] });

        const ids = [...studentMap.keys()].map((i) => new mongoose.Types.ObjectId(i));
        const attDocs = await StudentAttendance.find({ studentId: { $in: ids } }).select("studentId years").lean();
        const attBy = new Map(attDocs.map((d) => [String(d.studentId), attendanceStats(d, keys)]));

        const students = [...studentMap.values()].map((r) => {
          const score = r.bests.length ? Math.round(r.bests.reduce((a, b) => a + b, 0) / r.bests.length) : null;
          const att = attBy.get(r.id) || { pct: null, trend: keys.map((k) => ({ month: monthLabel(k), pct: null })) };
          const weak = [...r.topics.values()].filter((t) => t.answered >= 3)
            .map((t) => ({ topic: t.topic, answered: t.answered, wrongRate: Math.round((t.wrong / t.answered) * 100) }));
          return {
            id: r.id, name: r.name, roll: r.roll, photo: r.photo, className: r.className,
            score, attendance: att.pct, status: studentStatus(score, att.pct),
            passed: r.passed, failed: r.failed, inReview: r.inReview, assessments: r.resolved, attempts: r.attemptsTotal,
            firstAttemptRate: r.resolved ? Math.round((r.firstTry / r.resolved) * 100) : null,
            lastActive: r.lastActive,
            trend: keys.map((k) => { const t = r.trend.get(k); return { month: monthLabel(k), score: t ? Math.round(t.sum / t.n) : null }; }),
            attTrend: att.trend,
            subjects: r.subjects,
            weakTopics: weak.sort((a, b) => b.wrongRate - a.wrongRate).slice(0, 5),
            strongTopics: weak.filter((t) => t.wrongRate <= 15).sort((a, b) => a.wrongRate - b.wrongRate).slice(0, 3),
          };
        }).sort((a, b) => (b.score ?? -1) - (a.score ?? -1) || a.name.localeCompare(b.name));

        students.forEach((s, i) => { s.rank = s.score == null ? null : i + 1; });

        return res.status(200).json({
          generatedAt: new Date().toISOString(),
          hasData: students.some((s) => s.score != null),
          subjects: [...subjectList.values()],
          classes: [...classList.values()],
          students,
        });
      } catch (error) {
        console.error("GET TEACHER STUDENT PERFORMANCE ERROR:", error);
        return res.status(500).json({ message: "Something went wrong", error: error.message });
      }
    };
