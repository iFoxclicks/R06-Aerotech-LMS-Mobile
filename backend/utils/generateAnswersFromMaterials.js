// utils/generateAnswersFromMaterials.js
//
// Orchestrates: for each question in a preview batch, search ALL of a
// unit's materials (PDF/PPT/Document — PPT is stored as converted PDF),
// extract a candidate answer from each material that has a matching
// section, and pick/merge the best one. When multiple materials produce
// a similar answer for the same question, that agreement is surfaced as
// `corroboratedBy` so a teacher reviewing the preview can see the answer
// wasn't sourced from a single possibly-wrong document.
//
// CHANGED (v2):
//   1. Candidate selection now prefers a within-bounds (correct line
//      count for the question's marks) match over a higher-raw-score
//      out-of-bounds one, instead of always taking the single highest
//      score regardless of length. A short, fragment-y top-scorer
//      (e.g. one bold-heading line was itself picked up as the "answer"
//      because it butts against the next heading immediately) is a
//      strong signal of a bad window even when its topical match score
//      looks fine.
//   2. After all questions in the batch are matched, results are
//      cross-checked for DUPLICATE generated answers (same normalized
//      text reused across two or more different questions). This is
//      flagged via `duplicateOf` on each affected result so the preview
//      UI can warn a teacher — reusing identical source text for two
//      different questions is a strong signal at least one of them
//      matched the wrong section, even if both individually look
//      "matched" with reasonable scores.
//
// Fully local/free — no LLM API calls anywhere in this file or its
// dependencies (extractMaterialContent.js, matchQuestionToAnswer.js).

import path from "path";
import stringSimilarity from "string-similarity";
import { extractMaterialContent } from "./extractMaterialContent.js";
import { matchQuestionToAnswer, answerLineBounds } from "./matchQuestionToAnswer.js";

const CORROBORATION_SIMILARITY = 0.35;

// Two results are treated as "duplicate answers" if their normalized
// text similarity clears this (deliberately high) bar — this should
// only catch near-identical or identical text reused across questions,
// not merely-related answers on the same broad topic.
const DUPLICATE_ANSWER_SIMILARITY = 0.85;

function normalizeForCompare(text) {
  return text.toLowerCase().replace(/[^a-z0-9\s]/g, " ").replace(/\s+/g, " ").trim();
}

async function buildMaterialLineCache(materials) {
  const cache = [];
  for (const material of materials) {
    if (!material.fileUrl) continue;
    const absPath = path.join(process.cwd(), material.fileUrl.replace(/^\/+/, ""));
    try {
      const { lines, warnings } = await extractMaterialContent(absPath, material.type);
      cache.push({ materialId: material._id, materialName: material.name, materialType: material.type, lines, warnings });
    } catch (err) {
      cache.push({
        materialId: material._id,
        materialName: material.name,
        materialType: material.type,
        lines: [],
        warnings: [`Extraction failed: ${err.message}`],
      });
    }
  }
  return cache;
}

function matchAcrossMaterials(questionPrompt, marks, materialCache) {
  const perMaterial = [];
  for (const entry of materialCache) {
    if (entry.lines.length === 0) continue;
    const result = matchQuestionToAnswer(questionPrompt, marks, entry.lines);
    if (!result.matched || !result.answerText) continue;
    perMaterial.push({
      materialId: entry.materialId,
      materialName: entry.materialName,
      materialType: entry.materialType,
      ...result,
    });
  }

  const { min, max } = answerLineBounds(marks);
  const isWithinBounds = (c) => c.answerLineCount >= min && c.answerLineCount <= max;

  // Prefer within-bounds candidates over out-of-bounds ones regardless
  // of raw score; within each group, sort by score descending. A short
  // fragment that happens to score well topically is still a bad answer
  // to hand a teacher if it's e.g. 1 line long for a 16-mark question.
  perMaterial.sort((a, b) => {
    const aOk = isWithinBounds(a);
    const bOk = isWithinBounds(b);
    if (aOk !== bOk) return aOk ? -1 : 1;
    return b.score - a.score;
  });

  return perMaterial;
}

function findCorroboration(topCandidate, allCandidates) {
  const topNorm = normalizeForCompare(topCandidate.answerText);
  const corroboratedBy = [];
  for (const candidate of allCandidates) {
    if (candidate.materialId === topCandidate.materialId) continue;
    const sim = stringSimilarity.compareTwoStrings(topNorm, normalizeForCompare(candidate.answerText));
    if (sim >= CORROBORATION_SIMILARITY) {
      corroboratedBy.push({ materialId: candidate.materialId, materialName: candidate.materialName, similarity: Number(sim.toFixed(3)) });
    }
  }
  return corroboratedBy;
}

// Scans the finished results list for questions that ended up with
// near-identical generated answers — a strong "at least one of these is
// wrong" signal, since two genuinely different questions should very
// rarely resolve to the same source text unless the matcher anchored
// both to the same (wrong, for at least one of them) section.
function flagDuplicateAnswers(results) {
  const matchedResults = results.filter((r) => r.matched && r.generatedAnswer);
  for (let i = 0; i < matchedResults.length; i++) {
    for (let j = i + 1; j < matchedResults.length; j++) {
      const a = matchedResults[i];
      const b = matchedResults[j];
      const sim = stringSimilarity.compareTwoStrings(
        normalizeForCompare(a.generatedAnswer),
        normalizeForCompare(b.generatedAnswer)
      );
      if (sim >= DUPLICATE_ANSWER_SIMILARITY) {
        a.duplicateOf = a.duplicateOf || [];
        b.duplicateOf = b.duplicateOf || [];
        a.duplicateOf.push({ questionId: b.questionId, prompt: b.prompt, similarity: Number(sim.toFixed(3)) });
        b.duplicateOf.push({ questionId: a.questionId, prompt: a.prompt, similarity: Number(sim.toFixed(3)) });
      }
    }
  }
}

export async function generateAnswersFromMaterials(questions, materials) {
  const warnings = [];
  if (!materials || materials.length === 0) {
    warnings.push("This unit has no materials uploaded — nothing to generate answers from.");
    return { results: questions.map((q) => emptyResult(q)), warnings };
  }

  const materialCache = await buildMaterialLineCache(materials);
  materialCache.forEach((entry) => entry.warnings.forEach((w) => warnings.push(`${entry.materialName}: ${w}`)));

  if (materialCache.every((entry) => entry.lines.length === 0)) {
    warnings.push("Could not extract any readable content from this unit's materials.");
    return { results: questions.map((q) => emptyResult(q)), warnings };
  }

  const results = [];
  for (const q of questions) {
    const { min, max } = answerLineBounds(q.marks);
    const candidates = matchAcrossMaterials(q.prompt, q.marks, materialCache);

    if (candidates.length === 0) {
      results.push(emptyResult(q));
      continue;
    }

    const top = candidates[0];
    const corroboratedBy = findCorroboration(top, candidates);

    results.push({
      questionId: q._id || null,
      prompt: q.prompt,
      marks: q.marks,
      generatedAnswer: top.answerText,
      answerLineCount: top.answerLineCount,
      lineBounds: { min, max },
      withinBounds: top.answerLineCount >= min && top.answerLineCount <= max,
      confidence: top.score,
      sourceRefs: [
        {
          materialId: top.materialId,
          materialName: top.materialName,
          materialType: top.materialType,
          page: top.sourceRef.page,
          sourceKind: top.sourceRef.sourceKind,
          headingText: top.headingText,
        },
        ...candidates.slice(1, 4).map((c) => ({
          materialId: c.materialId,
          materialName: c.materialName,
          materialType: c.materialType,
          page: c.sourceRef.page,
          sourceKind: c.sourceRef.sourceKind,
          headingText: c.headingText,
        })),
      ],
      corroboratedBy,
      matched: true,
    });
  }

  flagDuplicateAnswers(results);

  return { results, warnings };
}

function emptyResult(q) {
  const { min, max } = answerLineBounds(q.marks);
  return {
    questionId: q._id || null,
    prompt: q.prompt,
    marks: q.marks,
    generatedAnswer: "",
    answerLineCount: 0,
    lineBounds: { min, max },
    withinBounds: false,
    confidence: 0,
    sourceRefs: [],
    corroboratedBy: [],
    matched: false,
  };
}

export default generateAnswersFromMaterials;