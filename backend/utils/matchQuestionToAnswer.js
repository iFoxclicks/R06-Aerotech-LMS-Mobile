// utils/matchQuestionToAnswer.js
//
// Pure functions: given a question prompt + marks, and the extracted
// `lines` from one or more unit materials (see extractMaterialContent.js),
// find the best-matching heading/section and window the answer to a
// mark-appropriate line count. No I/O — safe to unit test.
//
// CHANGED (v2):
//   1. Heading candidates now prefer lines with isBoldHeading === true
//      (real formatting signal from the source doc — see
//      extractMaterialContent.js). The old shape-based heuristic is kept
//      ONLY as a fallback for materials with no formatting info (PDF
//      text layer, PPTX-fallback body lines). Once ANY bold headings
//      exist in a document, only those are considered as candidates —
//      mixing in shape-guessed headings alongside real ones let a
//      false-positive short line outrank a genuine heading on scoring
//      noise alone.
//   2. Scoring is keyword-recall-PRIMARY with IDF (inverse document
//      frequency) weighting across THIS document's own headings, not
//      whole-string Dice similarity. Two problems this fixes:
//        a) Short clean headings ("Political Factors:") score poorly
//           against long instructional questions ("State any two
//           political factors affecting the airline industry.") under
//           plain Dice similarity, since Dice measures bigram overlap
//           over the FULL string length and the question is much
//           longer than the heading — recall of the question's content
//           words against the heading is the signal that actually
//           matters here.
//        b) Generic words that appear in MANY headings in the same
//           document (e.g. "airline", "industry" show up in nearly
//           every section title) were previously worth as much as rare,
//           topically-decisive words (e.g. "political"), letting a
//           heading that only shares generic words with the question
//           outscore the one genuine topical match. IDF weighting
//           down-weights a keyword in proportion to how many headings
//           in THIS document already contain it, so rare/specific words
//           dominate the score and generic words barely move it.

import stringSimilarity from "string-similarity";

const MIN_MATCH_SCORE = 0.32;
const STOPWORDS = new Set([
  "the","a","an","of","in","on","for","and","or","to","is","are","what","define",
  "explain","discuss","describe","list","state","mention","any","two","three",
  "with","suitable","examples","example","meant","by","affecting","affect",
]);

/* ------------------------------------------------------------------ */
/* Marks -> min/max answer line count                                  */
/* ------------------------------------------------------------------ */
export function answerLineBounds(marks) {
  const min = Math.max(2, Math.round(marks));
  const max = Math.max(min, Math.round(marks * 9));
  return { min, max };
}

/* ------------------------------------------------------------------ */
/* Heading detection — fallback shape heuristic (no formatting info)   */
/* ------------------------------------------------------------------ */
function looksLikeHeadingByShape(text) {
  const t = text.trim();
  if (!t) return false;
  if (t.length < 3 || t.length > 90) return false;
  if (/[.?!]$/.test(t)) return false;
  if (/^\d+[.)]\s/.test(t)) return false;
  const wordCount = t.split(/\s+/).length;
  if (wordCount > 10) return false;
  return true;
}

// Decide which lines are candidate headings for this document. If the
// document has ANY real bold-heading signal, trust ONLY that.
function chooseHeadingCandidates(lines) {
  const boldIndices = [];
  lines.forEach((line, idx) => {
    if (line.isBoldHeading) boldIndices.push(idx);
  });
  if (boldIndices.length > 0) return boldIndices;

  const shapeIndices = [];
  lines.forEach((line, idx) => {
    if (looksLikeHeadingByShape(line.text)) shapeIndices.push(idx);
  });
  return shapeIndices;
}

function normalize(text) {
  return text
    .toLowerCase()
    .replace(/[^a-z0-9\s]/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function keywords(text) {
  return normalize(text)
    .split(" ")
    .filter((w) => w.length > 2 && !STOPWORDS.has(w));
}

// Builds a per-document IDF table from this document's own heading set:
// weight(word) = 1 / (number of headings containing word). A word that
// appears in only one heading gets full weight (1.0); a word appearing
// in every heading (e.g. "airline" if every section title mentions it)
// gets a small weight — it can't discriminate between sections, so it
// shouldn't be able to win a match on its own.
function buildHeadingIdf(headingIndices, lines) {
  const headingKeywordSets = headingIndices.map((idx) => new Set(keywords(lines[idx].text)));
  const cache = new Map();
  return function idfWeight(word) {
    if (cache.has(word)) return cache.get(word);
    const df = headingKeywordSets.filter((s) => s.has(word)).length;
    const weight = df === 0 ? 1 : 1 / df;
    cache.set(word, weight);
    return weight;
  };
}

// Recall-primary, IDF-weighted score: of the question's own content
// keywords, what fraction (weighted by rarity across this document's
// headings) appear in the candidate heading — plus a small whole-string
// Dice-similarity term as a tiebreaker only.
function scoreHeadingAgainstQuestion(headingText, questionPrompt, idfWeight) {
  const qWords = keywords(questionPrompt);
  const hWords = new Set(keywords(headingText));
  if (qWords.length === 0) return 0;

  let weightedHits = 0;
  let totalWeight = 0;
  for (const w of qWords) {
    const weight = idfWeight(w);
    totalWeight += weight;
    if (hWords.has(w)) weightedHits += weight;
  }
  const recall = totalWeight > 0 ? weightedHits / totalWeight : 0;

  const diceTiebreak = stringSimilarity.compareTwoStrings(normalize(headingText), normalize(questionPrompt));

  return recall * 0.85 + diceTiebreak * 0.15;
}

/* ------------------------------------------------------------------ */
/* Core matcher                                                        */
/* ------------------------------------------------------------------ */
// lines: [{ text, page, source, isBoldHeading }] as produced by extractMaterialContent
export function matchQuestionToAnswer(questionPrompt, marks, lines) {
  const { min, max } = answerLineBounds(marks);

  const headingIndices = chooseHeadingCandidates(lines);
  const idfWeight = buildHeadingIdf(headingIndices, lines);

  let best = { score: 0, index: -1 };
  for (const idx of headingIndices) {
    const score = scoreHeadingAgainstQuestion(lines[idx].text, questionPrompt, idfWeight);
    if (score > best.score) best = { score, index: idx };
  }

  if (best.index === -1 || best.score < MIN_MATCH_SCORE) {
    return fallbackSlidingWindowMatch(questionPrompt, marks, lines, min, max);
  }

  const headingLine = lines[best.index];
  const window = collectAnswerWindow(lines, best.index + 1, new Set(headingIndices), min, max);

  return {
    matched: true,
    score: Number(best.score.toFixed(3)),
    headingText: headingLine.text.trim(),
    headingLineIndex: best.index,
    answerText: window.text,
    answerLineCount: window.lineCount,
    sourceRef: window.sourceRef,
  };
}

function collectAnswerWindow(lines, startIdx, headingSet, min, max) {
  const collected = [];
  let sawOcr = false;
  let sawText = false;
  let page = null;

  for (let i = startIdx; i < lines.length && collected.length < max; i++) {
    if (headingSet.has(i) && collected.length > 0) break;
    const line = lines[i];
    const trimmed = line.text.trim();
    if (!trimmed) continue;
    if (/^\[.*OCR\]$/.test(trimmed)) continue;

    collected.push(trimmed);
    if (line.source === "ocr") sawOcr = true;
    if (line.source === "text") sawText = true;
    if (page === null && line.page != null) page = line.page;
  }

  return {
    text: collected.join("\n"),
    lineCount: collected.length,
    sourceRef: {
      page,
      sourceKind: sawOcr && sawText ? "mixed" : sawOcr ? "ocr" : "text",
    },
  };
}

// Used when no heading scores above MIN_MATCH_SCORE — slides a window of
// `min` lines across the whole document and scores each window's text
// against the question, picking the best. More expensive, only runs as
// a fallback.
function fallbackSlidingWindowMatch(questionPrompt, marks, lines, min, max) {
  const plainLines = lines
    .map((l) => l.text.trim())
    .filter((t) => t && !/^\[.*OCR\]$/.test(t));

  if (plainLines.length === 0) {
    return {
      matched: false,
      score: 0,
      headingText: null,
      headingLineIndex: null,
      answerText: "",
      answerLineCount: 0,
      sourceRef: { page: null, sourceKind: "text" },
    };
  }

  // No document-heading IDF table applies here (no headings at all in
  // this fallback path) — fall back to unweighted recall, same as
  // scoreHeadingAgainstQuestion would produce with idfWeight always 1.
  const flatIdf = () => 1;

  const windowSize = Math.min(min, plainLines.length);
  let best = { score: 0, startIdx: 0 };

  for (let i = 0; i <= plainLines.length - windowSize; i++) {
    const windowText = plainLines.slice(i, i + windowSize).join(" ");
    const score = scoreHeadingAgainstQuestion(windowText, questionPrompt, flatIdf);
    if (score > best.score) best = { score, startIdx: i };
  }

  const answerLines = plainLines.slice(best.startIdx, best.startIdx + max);

  return {
    matched: best.score >= MIN_MATCH_SCORE,
    score: Number(best.score.toFixed(3)),
    headingText: null,
    headingLineIndex: null,
    answerText: answerLines.join("\n"),
    answerLineCount: answerLines.length,
    sourceRef: { page: null, sourceKind: "text" },
  };
}

export default matchQuestionToAnswer;