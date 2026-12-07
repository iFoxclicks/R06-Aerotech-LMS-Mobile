// utils/textSimilarity.js — small local text tools (no API calls).
export const tokenize = (s) =>
  String(s || "").toLowerCase().replace(/[^a-z0-9\u0B80-\u0BFF\s]/g, " ").split(/\s+/).filter(Boolean);

const shingles = (tokens, n = 3) => {
  const set = new Set();
  for (let i = 0; i + n <= tokens.length; i++) set.add(tokens.slice(i, i + n).join(" "));
  return set;
};
const bigramVec = (tokens) => {
  const m = new Map();
  for (let i = 0; i + 2 <= tokens.length; i++) {
    const k = tokens[i] + " " + tokens[i + 1];
    m.set(k, (m.get(k) || 0) + 1);
  }
  return m;
};
const cosine = (a, b) => {
  let dot = 0, na = 0, nb = 0;
  for (const [, v] of a) na += v * v;
  for (const [, v] of b) nb += v * v;
  const [small, big] = a.size < b.size ? [a, b] : [b, a];
  for (const [k, v] of small) if (big.has(k)) dot += v * big.get(k);
  return na && nb ? dot / Math.sqrt(na * nb) : 0;
};

// 0-100, or null when either text is too short to compare meaningfully.
// Blends 3-word-phrase overlap (catches copying, survives small OCR slips) with
// bigram cosine. Independent answers on the same topic land far below ~25.
export function textSimilarity(tokensA, tokensB, minWords = 30) {
  if (tokensA.length < minWords || tokensB.length < minWords) return null;
  const sa = shingles(tokensA), sb = shingles(tokensB);
  let overlap = 0;
  const [small, big] = sa.size < sb.size ? [sa, sb] : [sb, sa];
  for (const k of small) if (big.has(k)) overlap++;
  const containment = small.size ? overlap / small.size : 0;
  return Math.round(100 * (0.6 * containment + 0.4 * cosine(bigramVec(tokensA), bigramVec(tokensB))));
}

// Splits lines into ~`words`-word chunks.
export function chunkLines(lines, words = 80) {
  const out = [];
  let buf = [], count = 0;
  for (const line of lines) {
    const w = String(line).split(/\s+/).filter(Boolean).length;
    if (!w) continue;
    buf.push(line); count += w;
    if (count >= words) { out.push(buf.join(" ")); buf = []; count = 0; }
  }
  if (count >= 15) out.push(buf.join(" "));
  return out;
}

// Ranks reference chunks by how many of their rare terms the student's text mentions.
// Each chunk: { text, tokens:Set }. Returns chunks with `score` (absolute) and `ratio` (0-1).
export function rankChunks(studentTokens, chunks) {
  const student = new Set(studentTokens);
  const df = new Map();
  for (const c of chunks) for (const t of c.tokens) df.set(t, (df.get(t) || 0) + 1);
  const N = chunks.length || 1;
  const idf = (t) => Math.log(1 + N / (df.get(t) || 1));
  return chunks.map((c) => {
    let hit = 0, total = 0;
    for (const t of c.tokens) {
      if (t.length < 3) continue;
      const w = idf(t);
      total += w;
      if (student.has(t)) hit += w;
    }
    return { ...c, score: total ? hit / Math.sqrt(total) : 0, ratio: total ? hit / total : 0 };
  });
}
