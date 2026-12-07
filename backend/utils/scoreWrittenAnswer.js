// utils/scoreWrittenAnswer.js
//
// Lightweight, dependency-free keyword-overlap scorer for Written/OpenBook
// questions. Compares the student's submitted answer against the model
// answer stored on the question (question.generatedAnswer, set by the
// "Generate Q&A from materials" flow, or a manually authored one).
//
// This is NOT meant to replace teacher review — it only produces a
// provisional score/confidence so:
//   - teachers see a pre-filled suggested mark instead of a blank one
//   - obviously very-low-overlap answers can be flagged
//   - (optionally) very-high-confidence matches can be marked isApproved
//     automatically, if you want that — see AUTO_APPROVE_THRESHOLD below.
//
// Nothing here is exact-match; it's intentionally forgiving since student
// phrasing will never match the source material verbatim.

const STOPWORDS = new Set([
    "a", "an", "the", "is", "are", "was", "were", "be", "been", "being",
    "and", "or", "but", "if", "then", "than", "so", "to", "of", "in", "on",
    "for", "with", "as", "by", "at", "from", "this", "that", "these", "those",
    "it", "its", "their", "they", "them", "his", "her", "he", "she", "we",
    "you", "your", "i", "can", "could", "will", "would", "should", "may",
    "might", "must", "also", "about", "into", "such", "which", "what", "how",
    "not", "no", "do", "does", "did", "have", "has", "had", "there", "here",
  ]);
  
  // Turn free text into a set of normalized, meaningful tokens.
  function tokenize(text) {
    if (!text) return new Set();
    return new Set(
      text
        .toLowerCase()
        .replace(/[^a-z0-9\s]/g, " ")
        .split(/\s+/)
        .filter((w) => w.length > 2 && !STOPWORDS.has(w))
    );
  }
  
  // Jaccard-style overlap between two token sets, weighted toward
  // "how much of the model answer's key content did the student cover"
  // rather than raw symmetric overlap (a short correct answer shouldn't
  // be punished for not repeating every filler word in a long model answer).
  function overlapScore(studentTokens, modelTokens) {
    if (modelTokens.size === 0) return { coverage: 0, precision: 0, matched: 0 };
  
    let matched = 0;
    for (const t of modelTokens) {
      if (studentTokens.has(t)) matched += 1;
    }
  
    const coverage = matched / modelTokens.size; // how much of the expected content is present
    const precision = studentTokens.size > 0 ? matched / studentTokens.size : 0; // how much of the student's answer is relevant
  
    return { coverage, precision, matched };
  }
  
  // Optional: pull out explicit key phrases from the model answer (numbered
  // lists, short lines) to weight more heavily than prose paragraphs — useful
  // for "list the six factors" type questions where each item matters.
  function extractKeyPhrases(modelAnswer) {
    if (!modelAnswer) return [];
    return modelAnswer
      .split("\n")
      .map((line) => line.replace(/^[\d.\-•\s]+/, "").trim())
      .filter((line) => line.length > 2 && line.length < 80); // short line-items only
  }
  
  /**
   * Score a student's written/open-book answer against the question's
   * stored model answer (question.generatedAnswer).
   *
   * @param {Object} question - the Mongoose question subdocument
   * @param {String} studentAnswer - what the student submitted
   * @returns {{
   *   marksAwarded: number,      // provisional marks, 0..question.marks
   *   confidence: number,        // 0..1, how sure the auto-scorer is
   *   coverage: number,          // 0..1, fraction of model-answer keywords matched
   *   isLikelyCorrect: boolean,  // coverage above a "probably fine" bar
   *   autoApproved: boolean,     // true if confident enough to skip manual review
   *   breakdown: { keyPhraseHits, totalKeyPhrases }
   * }}
   */
  function scoreWrittenAnswer(question, studentAnswer) {
    const modelAnswer = question.generatedAnswer || "";
    const marks = question.marks || 0;
  
    // No model answer on file — can't auto-score, must go to manual review.
    if (!modelAnswer.trim()) {
      return {
        marksAwarded: 0,
        confidence: 0,
        coverage: 0,
        isLikelyCorrect: false,
        autoApproved: false,
        breakdown: { keyPhraseHits: 0, totalKeyPhrases: 0 },
      };
    }
  
    const studentTokens = tokenize(studentAnswer);
    const modelTokens = tokenize(modelAnswer);
  
    if (studentTokens.size === 0) {
      return {
        marksAwarded: 0,
        confidence: 1, // confidently wrong — nothing was written
        coverage: 0,
        isLikelyCorrect: false,
        autoApproved: false,
        breakdown: { keyPhraseHits: 0, totalKeyPhrases: 0 },
      };
    }
  
    const { coverage, precision } = overlapScore(studentTokens, modelTokens);
  
    // Key-phrase bonus: for list-style answers, reward hitting the distinct
    // line items (e.g. each of the "six factors") rather than just bag-of-words.
    const keyPhrases = extractKeyPhrases(modelAnswer);
    let keyPhraseHits = 0;
    for (const phrase of keyPhrases) {
      const phraseTokens = tokenize(phrase);
      if (phraseTokens.size === 0) continue;
      const hitCount = [...phraseTokens].filter((t) => studentTokens.has(t)).length;
      if (hitCount / phraseTokens.size >= 0.5) keyPhraseHits += 1; // "mostly" mentioned this phrase
    }
    const keyPhraseRatio = keyPhrases.length > 0 ? keyPhraseHits / keyPhrases.length : null;
  
    // Blend coverage (did they mention the key ideas) with precision (did
    // they pad with irrelevant text) and, if available, key-phrase ratio.
    const blended =
      keyPhraseRatio != null
        ? coverage * 0.5 + precision * 0.2 + keyPhraseRatio * 0.3
        : coverage * 0.7 + precision * 0.3;
  
    const confidence = Math.min(1, Math.max(0, blended));
  
    // Map confidence to marks proportionally, rounded to nearest 0.5.
    const rawMarks = confidence * marks;
    const marksAwarded = Math.round(rawMarks * 2) / 2;
  
    const isLikelyCorrect = confidence >= 0.6;
  
    // Tune this — set to null/Infinity to disable auto-approval entirely
    // and always require a teacher to sign off (recommended to start).
    const AUTO_APPROVE_THRESHOLD = null; // e.g. 0.85 to enable
    const autoApproved = AUTO_APPROVE_THRESHOLD != null && confidence >= AUTO_APPROVE_THRESHOLD;
  
    return {
      marksAwarded,
      confidence: Math.round(confidence * 1000) / 1000,
      coverage: Math.round(coverage * 1000) / 1000,
      isLikelyCorrect,
      autoApproved,
      breakdown: { keyPhraseHits, totalKeyPhrases: keyPhrases.length },
    };
  }
  
  export { scoreWrittenAnswer };