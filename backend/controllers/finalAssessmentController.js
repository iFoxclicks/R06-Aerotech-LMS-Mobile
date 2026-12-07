// controllers/finalAssessmentController.js
import Assessment from "../models/assessmentModel.js";
import {
  computeReadiness, syncFinalPool, buildUniversitySets, hydrateSets, tiersOf,
} from "../utils/finalAssessment.js";

function requireMaster(req, res) {
  if (req.authUser?.role !== "master") {
    res.status(403).json({ message: "Only the master admin can manage final assessments" });
    return null;
  }
  return req.authUser.userId;
}

const summarize = (a) =>
  a && {
    _id: a._id,
    status: a.status,
    title: a.title,
    passPercentage: a.passPercentage,
    passMarks: a.passMarks,
    marksBreakdown: a.marksBreakdown,
    maxAttempts: a.maxAttempts,
    timeLimitMinutes: a.timeLimitMinutes,
    poolSize: a.questions.filter((q) => !q.retired).length,
    papersVersion: a.universityPapers?.version || 0,
    papersGeneratedAt: a.universityPapers?.generatedAt || null,
  };

// GET /api/assessments/final/readiness?subjectId=
// Tells the UI, unit by unit, whether a question-bank file exists and whether
// questions were actually extracted from it. The Final can only be configured
// once every unit is "ready".
export const getFinalReadiness = async (req, res) => {
  try {
    if (!requireMaster(req, res)) return;
    const { subjectId } = req.query;
    if (!subjectId) return res.status(400).json({ message: "subjectId is required" });
    const r = await computeReadiness(subjectId);
    if (!r) return res.status(404).json({ message: "Subject not found" });
    return res.status(200).json({
      subject: r.subject,
      units: r.units,
      allReady: r.allReady,
      totalQuestions: r.totalQuestions,
      marksPool: r.marksPool,
      final: summarize(r.final),
    });
  } catch (error) {
    console.error("FINAL READINESS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/assessments/final/setup
// Body: { subjectId, marksBreakdown:[{marks,count}], passPercentage, passMarks?,
//         maxAttempts?, timeLimitMinutes?, publish? }
// Creates or updates the subject's Final assessment, pulls every unit question
// into its pool, and (re)builds the university Set A / Set B.
export const setupFinalAssessment = async (req, res) => {
  try {
    const userId = requireMaster(req, res);
    if (!userId) return;

    const { subjectId, marksBreakdown, passPercentage, passMarks, maxAttempts, timeLimitMinutes, publish } = req.body;
    if (!subjectId) return res.status(400).json({ message: "subjectId is required" });

    const tiers = Array.isArray(marksBreakdown)
      ? marksBreakdown.map((t) => ({ marks: Number(t.marks), count: Number(t.count) }))
      : [];
    if (tiers.length === 0) return res.status(400).json({ message: "Add at least one marks tier (e.g. 4 questions × 2 marks)" });
    if (tiers.some((t) => !Number.isFinite(t.marks) || t.marks <= 0 || !Number.isInteger(t.count) || t.count < 1)) {
      return res.status(400).json({ message: "Every tier needs marks > 0 and a whole number of questions ≥ 1" });
    }
    if (new Set(tiers.map((t) => t.marks)).size !== tiers.length) {
      return res.status(400).json({ message: "Each marks value can appear only once — merge duplicate tiers" });
    }
    const pct = passPercentage == null ? 80 : Number(passPercentage);
    if (!Number.isFinite(pct) || pct < 0 || pct > 100) return res.status(400).json({ message: "Pass percentage must be 0–100" });

    const r = await computeReadiness(subjectId);
    if (!r) return res.status(404).json({ message: "Subject not found" });
    if (!r.allReady) {
      const blockers = r.units.filter((u) => u.status !== "ready").map((u) => u.name);
      return res.status(409).json({
        message: `Every unit needs a question bank with extracted questions first. Pending: ${blockers.join(", ")}`,
      });
    }
    for (const t of tiers) {
      const have = r.marksPool[t.marks] || 0;
      if (have < t.count) {
        return res.status(409).json({
          message: `Only ${have} question(s) worth ${t.marks} marks exist across all units, but ${t.count} are required.`,
        });
      }
    }

    let final = r.final;
    const before = JSON.stringify(tiersOf(final || { marksBreakdown: [] }));
    if (!final) {
      final = new Assessment({
        type: "Final",
        courseId: r.ctx.course._id,
        yearNumber: r.ctx.yearNumber,
        semesterNumber: r.ctx.semesterNumber,
        subjectId,
        unitId: null,
        title: `${r.subject.name} — Final Assessment`,
        userId,
      });
    }
    final.marksBreakdown = tiers;
    final.passPercentage = pct;
    final.passMarks = passMarks == null || passMarks === "" ? null : Number(passMarks);
    final.maxAttempts = maxAttempts == null || maxAttempts === "" ? null : Number(maxAttempts);
    final.timeLimitMinutes = timeLimitMinutes == null || timeLimitMinutes === "" ? null : Number(timeLimitMinutes);

    await syncFinalPool(final);

    const structureChanged = before !== JSON.stringify(tiersOf(final));
    if (!final.universityPapers?.sets?.length || structureChanged) {
      final.universityPapers = buildUniversitySets(final, userId);
    }
    if (publish === true) final.status = "Published";

    await final.save();
    return res.status(200).json({
      final: summarize(final),
      papersRegenerated: structureChanged || !r.final?.universityPapers?.sets?.length,
    });
  } catch (error) {
    if (error.statusCode) return res.status(error.statusCode).json({ message: error.message });
    console.error("SETUP FINAL ASSESSMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/assessments/final/:assessmentId/university-papers
export const getUniversityPapers = async (req, res) => {
  try {
    if (!requireMaster(req, res)) return;
    const final = await Assessment.findById(req.params.assessmentId);
    if (!final || final.type !== "Final") return res.status(404).json({ message: "Final assessment not found" });

    const r = await computeReadiness(final.subjectId);
    if (!r) return res.status(404).json({ message: "Subject not found" });

    const sync = await syncFinalPool(final);
    if (sync.changed) await final.save();

    const papers = hydrateSets(final, r.units);
    return res.status(200).json({
      subject: r.subject,
      title: final.title,
      timeLimitMinutes: final.timeLimitMinutes,
      marksBreakdown: tiersOf(final),
      papers, // null until sets exist
    });
  } catch (error) {
    console.error("GET UNIVERSITY PAPERS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/assessments/final/:assessmentId/university-papers/regenerate
// Re-shuffles BOTH sets. The UI asks for confirmation first.
export const regenerateUniversityPapers = async (req, res) => {
  try {
    const userId = requireMaster(req, res);
    if (!userId) return;
    const final = await Assessment.findById(req.params.assessmentId);
    if (!final || final.type !== "Final") return res.status(404).json({ message: "Final assessment not found" });

    const r = await computeReadiness(final.subjectId);
    if (!r) return res.status(404).json({ message: "Subject not found" });
    if (!r.allReady) {
      return res.status(409).json({ message: "Every unit needs extracted questions before sets can be generated." });
    }

    await syncFinalPool(final);
    final.universityPapers = buildUniversitySets(final, userId);
    await final.save();

    return res.status(200).json({
      subject: r.subject,
      title: final.title,
      timeLimitMinutes: final.timeLimitMinutes,
      marksBreakdown: tiersOf(final),
      papers: hydrateSets(final, r.units),
    });
  } catch (error) {
    if (error.statusCode) return res.status(error.statusCode).json({ message: error.message });
    console.error("REGENERATE UNIVERSITY PAPERS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};
