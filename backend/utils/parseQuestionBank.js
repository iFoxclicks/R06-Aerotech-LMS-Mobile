// utils/parseQuestionBank.js

const ONES = ["zero","one","two","three","four","five","six","seven","eight","nine"];
const TEENS = ["ten","eleven","twelve","thirteen","fourteen","fifteen","sixteen","seventeen","eighteen","nineteen"];
const TENS = ["zero","ten","twenty","thirty","forty","fifty"];

function buildNumberWordMap(ceiling = 50) {
  const map = new Map();
  for (let i = 0; i <= 19 && i <= ceiling; i++) {
    map.set(i < 10 ? ONES[i] : TEENS[i - 10], i);
  }
  for (let tens = 2; tens * 10 <= ceiling; tens++) {
    map.set(`${TENS[tens]}`, tens * 10);
    for (let ones = 1; ones <= 9 && tens * 10 + ones <= ceiling; ones++) {
      map.set(`${TENS[tens]}-${ONES[ones]}`, tens * 10 + ones);
      map.set(`${TENS[tens]} ${ONES[ones]}`, tens * 10 + ones);
    }
  }
  return map;
}

const NUMBER_WORD_MAP = buildNumberWordMap(50);
const NUMBER_WORDS_SORTED = [...NUMBER_WORD_MAP.keys()].sort((a, b) => b.length - a.length);
const NUMBER_WORD_PATTERN = NUMBER_WORDS_SORTED.map((w) => w.replace(" ", "[\\s-]")).join("|");

const HEADING_REGEX = new RegExp(
  `^\\s*(?:(\\d+)|(${NUMBER_WORD_PATTERN}))\\s*-?\\s*m(?:ark)?s?\\b(?:\\s+Questions?)?\\s*:?\\s*$`,
  "im"
);
const PART_HEADING_REGEX = /^\s*part\s*[-:]?\s*([A-Za-z])\s*:?\s*$/im;
const LIST_ITEM_REGEX = /^\s*\d+[.)]\s+/;

// Matches "a) text", "b) text", etc. — used to detect MCQ shape within a question block.
const OPTION_LINE_REGEX = /^\s*([a-dA-D])\)\s*(.+)$/;
// Matches "Answer: b) To facilitate..." or "Answer: b" — captures just the letter.
const ANSWER_LINE_REGEX = /^\s*Answer\s*:\s*([a-dA-D])\)/i;

function wordToNumber(numWord) {
  if (!numWord) return null;
  const normalized = numWord.trim().toLowerCase().replace(/\s+/g, " ");
  if (NUMBER_WORD_MAP.has(normalized)) return NUMBER_WORD_MAP.get(normalized);
  const withHyphen = normalized.replace(" ", "-");
  const withSpace = normalized.replace("-", " ");
  return NUMBER_WORD_MAP.get(withHyphen) ?? NUMBER_WORD_MAP.get(withSpace) ?? null;
}

// Given the raw lines that made up ONE list item (already split from the
// numbered marker), detect whether it's an MCQ: does it contain option
// lines (a)/b)/c)/d)) and an "Answer: x)" line? If so, split out the
// question stem, the options, which one is correct, and return a
// structured MCQ shape. Otherwise return null (caller keeps it as plain Written text).
function tryParseAsMcq(itemLines) {
  const optionStartIdx = itemLines.findIndex((l) => OPTION_LINE_REGEX.test(l));
  if (optionStartIdx === -1) return null;

  const stem = itemLines.slice(0, optionStartIdx).join(" ").trim();
  const options = [];
  let answerLetter = null;
  let answerText = null;

  for (let i = optionStartIdx; i < itemLines.length; i++) {
    const line = itemLines[i];
    const ansMatch = line.match(ANSWER_LINE_REGEX);
    if (ansMatch) {
      answerLetter = ansMatch[1].toLowerCase();
      continue;
    }
    const optMatch = line.match(OPTION_LINE_REGEX);
    if (optMatch) {
      options.push({ letter: optMatch[1].toLowerCase(), text: optMatch[2].trim() });
    }
  }

  if (options.length < 2 || !answerLetter) return null; // not enough to call it MCQ confidently

  return {
    stem,
    options: options.map((o) => ({
      text: o.text,
      isCorrect: o.letter === answerLetter,
    })),
  };
}

// Running footers ("... | Page 2 of 5") and pdf-parse page separators ("-- 2 of 5 --")
// sit between questions in extracted text; without this they get glued onto the
// last question of every page.
const PAGE_NOISE_REGEX = /^\s*--\s*\d+\s+of\s+\d+\s*--\s*$|^.{0,90}\bPage\s+\d+\s+of\s+\d+\s*$/i;
const isPageNoise = (line) => PAGE_NOISE_REGEX.test(line);

export function parseQuestionBank(rawText) {
  const warnings = [];
  const parsedQuestions = [];

  if (!rawText || !rawText.trim()) {
    return { parsedQuestions, warnings: ["File appears to be empty or text could not be extracted."] };
  }

  const lines = rawText.replace(/\r\n/g, "\n").split("\n").filter((l) => !isPageNoise(l));

  const segments = [];
  let current = null;

  for (const line of lines) {
    const marksMatch = line.match(HEADING_REGEX);
    const partMatch = !marksMatch ? line.match(PART_HEADING_REGEX) : null;

    if (marksMatch) {
      const marks = marksMatch[1] != null ? parseInt(marksMatch[1], 10) : wordToNumber(marksMatch[2]);
      if (marks == null) {
        warnings.push(`Could not resolve a mark value from heading: "${line.trim()}"`);
        continue;
      }
      current = { marks, partLabel: null, bodyLines: [] };
      segments.push(current);
    } else if (partMatch) {
      current = { marks: null, partLabel: `Part ${partMatch[1].toUpperCase()}`, bodyLines: [] };
      segments.push(current);
    } else if (current) {
      current.bodyLines.push(line);
    }
  }

  if (segments.length === 0) {
    warnings.push("No mark-value or \"Part A/B/C\" headings were found in this file.");
    return { parsedQuestions, warnings };
  }

  for (const segment of segments) {
    const segLines = segment.bodyLines.map((l) => l.trim()).filter(Boolean);
    const hasNumbering = segLines.some((l) => LIST_ITEM_REGEX.test(l));

    // Group into raw per-question line arrays first (needed so tryParseAsMcq
    // can look across multiple lines of one question, not just one string).
    let itemLineGroups = [];

    if (hasNumbering) {
      let currentGroup = null;
      for (const line of segment.bodyLines) {
        if (LIST_ITEM_REGEX.test(line)) {
          if (currentGroup) itemLineGroups.push(currentGroup);
          currentGroup = [line.replace(LIST_ITEM_REGEX, "").trim()];
        } else if (currentGroup) {
          const trimmed = line.trim();
          if (trimmed) currentGroup.push(trimmed);
        }
      }
      if (currentGroup) itemLineGroups.push(currentGroup);
    } else {
      itemLineGroups = segLines.map((l) => [l]);
    }

    if (itemLineGroups.length === 0) {
      const label = segment.partLabel || `${segment.marks}-mark heading`;
      warnings.push(`No questions found under the ${label}.`);
      continue;
    }

    for (const itemLines of itemLineGroups) {
      const mcq = tryParseAsMcq(itemLines);

      if (mcq) {
        parsedQuestions.push({
          type: "MCQ",
          marks: segment.marks,
          prompt: mcq.stem,
          options: mcq.options,
          ...(segment.partLabel ? { partLabel: segment.partLabel } : {}),
        });
      } else {
        const prompt = itemLines.join(" ").trim();
        if (!prompt) continue;
        parsedQuestions.push({
          type: "Written",
          marks: segment.marks,
          prompt,
          options: [],
          ...(segment.partLabel ? { partLabel: segment.partLabel } : {}),
        });
      }
    }
  }

  if (parsedQuestions.some((q) => q.marks == null)) {
    warnings.push("Some questions have no mark value assigned (grouped by \"Part\" heading instead) — please set marks manually before publishing.");
  }
  if (parsedQuestions.some((q) => q.type === "MCQ" && !q.options.some((o) => o.isCorrect))) {
    warnings.push("Some MCQ questions could not be matched to a confident correct answer — please review their options.");
  }

  return { parsedQuestions, warnings };
}

export default parseQuestionBank;