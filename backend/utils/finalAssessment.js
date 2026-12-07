// utils/finalAssessment.js
// Everything the Final (subject-level) assessment needs:
//   - readiness check (every unit has a question-bank file AND extracted questions)
//   - syncing all unit questions into the Final's own pool (tagged with unitId)
//   - balanced random drawing that covers every unit
//   - building the two university exam sets (A / B)
import Course from "../models/courseModel.js";
import Assessment from "../models/assessmentModel.js";

const sid = (v) => String(v);

export function shuffle(arr) {
  const a = [...arr];
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a;
}

export async function findSubjectContext(subjectId) {
  const course = await Course.findOne({ "years.semesters.subjects._id": subjectId });
  if (!course) return null;
  for (let yi = 0; yi < course.years.length; yi++) {
    const year = course.years[yi];
    for (let si = 0; si < year.semesters.length; si++) {
      const subject = year.semesters[si].subjects.id(subjectId);
      if (subject) return { course, year, semester: year.semesters[si], subject, yearNumber: yi + 1, semesterNumber: si + 1 };
    }
  }
  return null;
}

/* ---------------------------------------------------------------- */
/* Readiness                                                         */
/* ---------------------------------------------------------------- */
// status per unit: "missing_files" | "not_extracted" | "ready"
export async function computeReadiness(subjectId) {
  const ctx = await findSubjectContext(subjectId);
  if (!ctx) return null;

  const unitAssessments = await Assessment.find({ subjectId, type: "Unit" });
  const byUnit = new Map(unitAssessments.map((a) => [sid(a.unitId), a]));

  const marksPool = {};
  let totalQuestions = 0;

  const units = ctx.subject.units.map((u, idx) => {
    const ua = byUnit.get(sid(u._id));
    const questionCount = ua?.questions?.length || 0;
    const files = u.questionBank?.length || 0;
    const marksCounts = {};
    for (const q of ua?.questions || []) {
      marksCounts[q.marks] = (marksCounts[q.marks] || 0) + 1;
      marksPool[q.marks] = (marksPool[q.marks] || 0) + 1;
    }
    totalQuestions += questionCount;
    return {
      unitId: u._id,
      order: idx + 1,
      name: u.name,
      files,
      questionCount,
      marksCounts,
      unitAssessmentId: ua?._id || null,
      status: files === 0 ? "missing_files" : questionCount === 0 ? "not_extracted" : "ready",
    };
  });

  const final = await Assessment.findOne({ subjectId, type: "Final" });

  return {
    ctx,
    subject: { _id: ctx.subject._id, code: ctx.subject.code, name: ctx.subject.name },
    units,
    allReady: units.length > 0 && units.every((u) => u.status === "ready"),
    totalQuestions,
    marksPool,
    final,
  };
}

/* ---------------------------------------------------------------- */
/* Pool sync: copy every unit question into the Final assessment      */
/* ---------------------------------------------------------------- */
function copyQuestion(q, unitId) {
  return {
    type: q.type,
    prompt: q.prompt,
    options: (q.options || []).map((o) => ({ _id: o._id, text: o.text, isCorrect: !!o.isCorrect })),
    correctAnswerText: q.correctAnswerText,
    caseSensitive: q.caseSensitive,
    marks: q.marks,
    topic: q.topic,
    explanation: q.explanation,
    userId: q.userId,
    generatedAnswer: q.generatedAnswer ?? null,
    generatedAnswerMeta: q.generatedAnswerMeta ? q.generatedAnswerMeta.toObject?.() ?? q.generatedAnswerMeta : undefined,
    unitId,
    retired: false,
  };
}

// Keeps the same _id as the source question, so every existing consumer
// (scoring, teacher review, certificates) works unchanged via
// `assessment.questions.id(qid)`. Questions that disappeared from their unit
// are flagged `retired` (never deleted) so old attempts/papers still resolve.
// Returns { added, updated, retired, changed }. Caller saves.
export async function syncFinalPool(final) {
  const unitAssessments = await Assessment.find({ subjectId: final.subjectId, type: "Unit" });
  const live = new Map();
  for (const ua of unitAssessments) for (const q of ua.questions) live.set(sid(q._id), { q, unitId: ua.unitId });

  const existing = new Map(final.questions.map((q) => [sid(q._id), q]));
  let added = 0, updated = 0, retired = 0;

  for (const [id, { q, unitId }] of live) {
    const e = existing.get(id);
    if (!e) {
      final.questions.push({ _id: q._id, ...copyQuestion(q, unitId) });
      added++;
    } else {
      const next = copyQuestion(q, unitId);
      const same =
        e.prompt === next.prompt && e.marks === next.marks && e.type === next.type &&
        !e.retired && (e.generatedAnswer ?? null) === (next.generatedAnswer ?? null) &&
        JSON.stringify((e.options || []).map((o) => [sid(o._id), o.text, !!o.isCorrect])) ===
          JSON.stringify(next.options.map((o) => [sid(o._id), o.text, o.isCorrect]));
      if (!same) { e.set(next); updated++; }
    }
  }
  for (const [id, e] of existing) {
    if (!live.has(id) && !e.retired) { e.retired = true; retired++; }
  }
  return { added, updated, retired, changed: added + updated + retired > 0 };
}

/* ---------------------------------------------------------------- */
/* Balanced draw                                                     */
/* ---------------------------------------------------------------- */
// Draws `tiers` ([{marks,count}]) from `pool`, always taking the next
// question from the unit that has been used LEAST so far (random tie-break),
// with usage carried across tiers. So 4 x 2-mark questions over 5 units hit
// 4 different units, and the 5-mark tier then starts with the uncovered unit.
function drawOnce(pool, tiers, unitIds, avoid) {
  const usage = new Map(unitIds.map((u) => [u, 0]));
  const picked = [];
  const taken = new Set();

  for (const tier of tiers) {
    const byUnit = new Map();
    for (const q of pool) {
      if (q.marks !== tier.marks || taken.has(sid(q._id))) continue;
      const u = sid(q.unitId);
      if (!byUnit.has(u)) byUnit.set(u, []);
      byUnit.get(u).push(q);
    }
    for (const [u, list] of byUnit) {
      const s = shuffle(list);
      // questions in `avoid` go to the back so they are only used when needed
      s.sort((a, b) => (avoid?.has(sid(a._id)) ? 1 : 0) - (avoid?.has(sid(b._id)) ? 1 : 0));
      byUnit.set(u, s);
    }
    const available = [...byUnit.values()].reduce((n, l) => n + l.length, 0);
    if (available < tier.count) {
      const err = new Error(
        `Across all units there are only ${available} question(s) worth ${tier.marks} marks, but ${tier.count} are required.`
      );
      err.statusCode = 409;
      throw err;
    }
    for (let i = 0; i < tier.count; i++) {
      const cands = [...byUnit.entries()].filter(([, l]) => l.length > 0);
      const minUse = Math.min(...cands.map(([u]) => usage.get(u) ?? 0));
      const best = cands.filter(([u]) => (usage.get(u) ?? 0) === minUse);
      const [u, list] = best[Math.floor(Math.random() * best.length)];
      const q = list.shift();
      usage.set(u, (usage.get(u) ?? 0) + 1);
      taken.add(sid(q._id));
      picked.push(q);
    }
  }
  const covered = [...usage.values()].filter((n) => n > 0).length;
  const spread = Math.max(...usage.values()) - Math.min(...usage.values());
  return { picked, usage, covered, spread };
}

// Runs several random draws and keeps the best (most units covered, then most even).
export function drawBalanced(pool, tiers, { tries = 30, avoid = null } = {}) {
  const unitIds = [...new Set(pool.map((q) => sid(q.unitId)))];
  let best = null;
  for (let i = 0; i < tries; i++) {
    const r = drawOnce(pool, tiers, unitIds, avoid);
    if (!best || r.covered > best.covered || (r.covered === best.covered && r.spread < best.spread)) best = r;
    if (best.covered === Math.min(unitIds.length, best.picked.length) && best.spread <= 1) break;
  }
  return best;
}

export const activePool = (final) => final.questions.filter((q) => !q.retired && q.unitId);

export function tiersOf(config) {
  return [...(config.marksBreakdown || [])]
    .map((t) => ({ marks: Number(t.marks), count: Number(t.count) }))
    .sort((a, b) => a.marks - b.marks);
}

// Student attempt: balanced across units, then shuffled so mark-value isn't a visible pattern.
export function drawFinalForStudent(final, marksBreakdown) {
  const pool = activePool(final);
  if (pool.length === 0) {
    const err = new Error("The final assessment question pool is empty.");
    err.statusCode = 409;
    throw err;
  }
  const tiers = tiersOf({ marksBreakdown });
  if (tiers.length === 0) return shuffle(pool);
  return shuffle(drawBalanced(pool, tiers).picked);
}

/* ---------------------------------------------------------------- */
/* University sets A / B                                              */
/* ---------------------------------------------------------------- */
// Builds two sets that each follow the configured marks breakdown and cover
// every unit. Set B avoids Set A's questions whenever the bank is large
// enough; otherwise it reuses as few as possible and flags `overlap`.
export function buildUniversitySets(final, userId) {
  const tiers = tiersOf(final);
  if (tiers.length === 0) {
    const err = new Error("Set the marks breakdown for the final assessment first.");
    err.statusCode = 400;
    throw err;
  }
  const pool = activePool(final);
  const A = drawBalanced(pool, tiers, { tries: 60 });
  const aIds = new Set(A.picked.map((q) => sid(q._id)));

  let B, overlap = false;
  try {
    B = drawBalanced(pool.filter((q) => !aIds.has(sid(q._id))), tiers, { tries: 60 });
  } catch {
    B = drawBalanced(pool, tiers, { tries: 60, avoid: aIds });
    overlap = B.picked.some((q) => aIds.has(sid(q._id)));
  }

  // Sections ascending by marks, like a printed paper.
  const ordered = (r) => [...r.picked].sort((a, b) => a.marks - b.marks);
  const mk = (label, r) => ({
    label,
    questionIds: ordered(r).map((q) => q._id),
    totalMarks: r.picked.reduce((s, q) => s + q.marks, 0),
  });

  return {
    version: (final.universityPapers?.version || 0) + 1,
    generatedAt: new Date(),
    generatedBy: userId || null,
    overlap,
    sets: [mk("A", A), mk("B", B)],
  };
}

// Hydrates a stored set into a printable/preview-friendly shape.
export function hydrateSets(final, units) {
  const papers = final.universityPapers;
  if (!papers?.sets?.length) return null;
  const unitName = new Map(units.map((u) => [sid(u.unitId), { name: u.name, order: u.order }]));

  let stale = false;
  const sets = papers.sets.map((s) => {
    const questions = s.questionIds
      .map((qid, i) => {
        const q = final.questions.id(qid);
        if (!q) { stale = true; return null; }
        if (q.retired) stale = true;
        const u = unitName.get(sid(q.unitId));
        const correct = (q.options || []).filter((o) => o.isCorrect).map((o) => o.text);
        return {
          number: i + 1,
          questionId: q._id,
          type: q.type,
          prompt: q.prompt,
          marks: q.marks,
          unitId: q.unitId,
          unitName: u?.name || "Unit",
          unitOrder: u?.order || 0,
          options: (q.options || []).map((o) => ({ text: o.text })),
          answer:
            q.type === "FillInTheBlank" ? q.correctAnswerText || null
            : correct.length ? correct.join(" | ")
            : q.generatedAnswer || null,
        };
      })
      .filter(Boolean)
      .map((q, i) => ({ ...q, number: i + 1 }));

    const coverage = units.map((u) => ({
      unitId: u.unitId, name: u.name, order: u.order,
      count: questions.filter((q) => sid(q.unitId) === sid(u.unitId)).length,
    }));
    return { label: s.label, totalMarks: s.totalMarks, questionCount: questions.length, questions, coverage };
  });

  return { version: papers.version, generatedAt: papers.generatedAt, overlap: papers.overlap, stale, sets };
}
