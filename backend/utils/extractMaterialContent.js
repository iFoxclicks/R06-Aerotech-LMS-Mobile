// utils/extractMaterialContent.js
//
// Produces a STRUCTURED, line-indexed extraction of a unit material file
// (PDF / Document(.docx) / PPT — PPT is stored as a converted PDF on
// upload, see addMaterial in courseController.js, so at read time it is
// always either a .pdf or a .docx on disk).
//
// Unlike the existing extractFileText() (flat string, used only for the
// question-bank extract-preview flow), this keeps track of WHICH LINE
// text came from. It also runs OCR over embedded DOCX images (via
// mammoth's image callback) and any images inside a raw .pptx fallback,
// splicing that OCR text back into the line sequence at the right spot.
//
// PDF PAGE-IMAGE OCR IS CURRENTLY DISABLED — see the note above
// extractFromPdf() below for why. PDFs currently only get text-layer
// extraction (pdf-parse); diagram/screenshot-only content inside a PDF
// will not be picked up until that's revisited.
//
// Free / local: pdf-parse (existing dep) + tesseract.js (OCR) + mammoth
// (existing dep, image callback) + adm-zip (pptx media extraction
// fallback). No API keys, no network calls, no per-request cost.
//
// Output shape:
//   {
//     lines: [{ text: string, page: number|null, source: "text"|"ocr" }],
//     warnings: string[],
//   }
//
// `lines` is the unit of granularity used everywhere downstream
// (heading matching in matchQuestionToAnswer.js). Blank lines are kept
// (as empty-string entries) so line-count windows (min/max per mark)
// count the same way a human would count lines in the source doc.

import fs from "fs";
import path from "path";
import mammoth from "mammoth";
import * as pdfParseModule from "pdf-parse";
import { createWorker } from "tesseract.js";
import AdmZip from "adm-zip";

// pdf-parse had a breaking rewrite between v1 and v2:
//   v1: default export is a callable function — pdfParse(buffer) -> {text}
//   v2: named export `PDFParse` is a class — new PDFParse({data: buffer}).getText() -> {text}
// Support both so this keeps working regardless of which is installed
// (and regardless of what your existing utils/extractFileText.js uses).
async function parsePdfBuffer(buffer) {
  if (pdfParseModule.PDFParse) {
    // v2
    const parser = new pdfParseModule.PDFParse({ data: buffer });
    try {
      const result = await parser.getText();
      return { text: result.text };
    } finally {
      // NOTE: intentionally NOT calling parser.destroy() here. Depending
      // on the exact pdf-parse/pdfjs-dist version pairing installed,
      // destroy() can throw ("this.doc.destroy is not a function") due
      // to a pdf-parse-internal API mismatch with pdfjs-dist — this is a
      // bug in that pairing, not something fixable from the caller side.
      // Skipping destroy() just means we rely on normal GC to reclaim
      // the parser instead of an explicit early release; for the size of
      // documents this app handles that's a non-issue. If you upgrade
      // pdf-parse/pdfjs-dist later and confirm destroy() works cleanly,
      // it's safe to re-add behind a try/catch.
    }
  }
  // v1
  const fn = pdfParseModule.default || pdfParseModule;
  if (typeof fn !== "function") {
    throw new Error(
      "Installed pdf-parse version exposes neither a v1-style default function nor a v2 PDFParse class — check `npm ls pdf-parse`."
    );
  }
  return fn(buffer);
}

// Reused across a single extraction call so Tesseract only spins up once
// per file, not once per page/image.
async function withOcrWorker(fn) {
  const worker = await createWorker("eng");
  try {
    return await fn(worker);
  } finally {
    await worker.terminate();
  }
}

async function ocrImageBuffer(worker, buffer) {
  try {
    const { data } = await worker.recognize(buffer);
    return (data?.text || "").trim();
  } catch (err) {
    console.error("OCR failed for an embedded image:", err.message);
    return "";
  }
}

function splitIntoLines(text) {
  return text.replace(/\r\n/g, "\n").split("\n");
}

/* ------------------------------------------------------------------ */
/* PDF                                                                  */
/* ------------------------------------------------------------------ */
// Strategy: pdf-parse gives us real selectable text (fast, accurate for
// typed content).
//
// NOTE — PDF page-image OCR is currently DISABLED. The original design
// rasterized each page (via pdf-to-img) and OCR'd it to catch text that
// only exists inside embedded diagrams/screenshots. That path hit a bug
// in pdf-to-img@7 ("this.doc.destroy is not a function") after pinning
// pdfjs-dist to resolve a version conflict with pdf-parse@2's bundled
// copy, and the alternative (calling pdfjs-dist directly) needs the
// `canvas` package, whose native bindings are a real risk to install
// cleanly on Windows. Decision: ship text-only extraction now, revisit
// PDF image OCR later behind its own opt-in. DOCX embedded-image OCR
// below is unaffected (pure JS via mammoth, already verified working).
async function extractFromPdf(filePath) {
  const warnings = [];
  const buffer = fs.readFileSync(filePath);

  const { text: fullText } = await parsePdfBuffer(buffer);
  const lines = splitIntoLines(fullText).map((text) => ({ text, page: null, source: "text" }));

  return { lines, warnings };
}


/* ------------------------------------------------------------------ */
/* Document (.docx)                                                    */
/* ------------------------------------------------------------------ */
// mammoth gives clean paragraph text. For embedded images, mammoth's
// convertImage callback hands us each image's buffer as it walks the
// document — we OCR each one and splice the result in immediately after
// the paragraph text, preserving reading order well enough for
// heading-proximity matching.
async function extractFromDocx(filePath) {
  const warnings = [];
  const lines = [];

  await withOcrWorker(async (worker) => {
    const imageOcrChunks = [];

    const result = await mammoth.extractRawText({
      path: filePath,
      convertImage: mammoth.images.imgElement(async (image) => {
        try {
          const buffer = await image.readAsBuffer();
          const ocrText = await ocrImageBuffer(worker, buffer);
          if (ocrText) imageOcrChunks.push(ocrText);
        } catch (err) {
          warnings.push(`Could not OCR an embedded image: ${err.message}`);
        }
        return {}; // no-op for raw text extraction; we only need the side-effect above
      }),
    });

    splitIntoLines(result.value).forEach((text) => lines.push({ text, page: null, source: "text" }));

    imageOcrChunks.forEach((chunk, idx) => {
      lines.push({ text: `[Embedded image ${idx + 1} text — OCR]`, page: null, source: "ocr" });
      splitIntoLines(chunk).forEach((t) => lines.push({ text: t, page: null, source: "ocr" }));
    });
  });

  return { lines, warnings };
}

/* ------------------------------------------------------------------ */
/* PPT — stored as a converted PDF at upload time (see addMaterial),   */
/* so in practice this just delegates to the PDF path. Kept as a       */
/* named branch in case a raw .pptx ever ends up on disk (e.g. an      */
/* older upload from before the PDF-conversion step existed) —        */
/* falls back to reading pptx XML + media via adm-zip.                */
/* ------------------------------------------------------------------ */
async function extractFromPptxFallback(filePath) {
  const warnings = ["PPT file was not a converted PDF as expected — using raw .pptx fallback extraction."];
  const lines = [];
  const zip = new AdmZip(filePath);
  const entries = zip.getEntries();

  const slideEntries = entries
    .filter((e) => /^ppt\/slides\/slide\d+\.xml$/.test(e.entryName))
    .sort((a, b) => {
      const na = parseInt(a.entryName.match(/slide(\d+)\.xml/)[1], 10);
      const nb = parseInt(b.entryName.match(/slide(\d+)\.xml/)[1], 10);
      return na - nb;
    });

  for (const entry of slideEntries) {
    const xml = entry.getData().toString("utf8");
    // Pull text out of <a:t>...</a:t> runs — good enough without a full XML parser dependency.
    const matches = [...xml.matchAll(/<a:t>([^<]*)<\/a:t>/g)].map((m) => m[1]);
    if (matches.length === 0) continue;
    const slideNum = entry.entryName.match(/slide(\d+)\.xml/)[1];
    lines.push({ text: `[Slide ${slideNum}]`, page: Number(slideNum), source: "text" });
    matches.forEach((t) => lines.push({ text: t, page: Number(slideNum), source: "text" }));
  }

  const mediaEntries = entries.filter((e) => /^ppt\/media\//.test(e.entryName) && /\.(png|jpe?g)$/i.test(e.entryName));
  if (mediaEntries.length > 0) {
    await withOcrWorker(async (worker) => {
      for (const media of mediaEntries) {
        const ocrText = await ocrImageBuffer(worker, media.getData());
        if (!ocrText) continue;
        lines.push({ text: `[${media.entryName} — OCR]`, page: null, source: "ocr" });
        splitIntoLines(ocrText).forEach((t) => lines.push({ text: t, page: null, source: "ocr" }));
      }
    });
  }

  return { lines, warnings };
}

/* ------------------------------------------------------------------ */
/* File-signature sniffing (magic bytes)                               */
/* ------------------------------------------------------------------ */
// Routing by materialType string alone is fragile — DB values can drift
// ("ppt" vs "PPT" vs "pptx"), and fileUrl extensions can be wrong/missing.
// Both PDF and every Office Open XML format (.docx/.pptx/.xlsx) have
// unambiguous magic bytes, so we sniff the actual file instead of
// trusting either the DB type string or the URL extension. This is what
// actually decides which extractor runs; materialType/extension are only
// used for warning messages now.
function sniffFileKind(filePath) {
  const fd = fs.openSync(filePath, "r");
  const buf = Buffer.alloc(8);
  fs.readSync(fd, buf, 0, 8, 0);
  fs.closeSync(fd);

  // PDF: starts with "%PDF-"
  if (buf.slice(0, 5).toString("ascii") === "%PDF-") return "pdf";

  // Zip-based (docx/pptx/xlsx all share the PK\x03\x04 zip signature) —
  // need to peek inside to tell them apart.
  if (buf[0] === 0x50 && buf[1] === 0x4b && (buf[2] === 0x03 || buf[2] === 0x05 || buf[2] === 0x07)) {
    try {
      const zip = new AdmZip(filePath);
      const names = zip.getEntries().map((e) => e.entryName);
      if (names.some((n) => n.startsWith("word/"))) return "docx";
      if (names.some((n) => n.startsWith("ppt/"))) return "pptx";
      if (names.some((n) => n.startsWith("xl/"))) return "xlsx";
      return "zip-unknown";
    } catch {
      return "zip-unknown";
    }
  }

  return "unknown";
}

/* ------------------------------------------------------------------ */
/* Entry point                                                         */
/* ------------------------------------------------------------------ */
// materialType: "PDF" | "Document" | "PPT" (Unit.materials[].type) — used
// only for warning/logging context now; actual routing is by sniffed
// file signature (see sniffFileKind above), which can't be fooled by a
// stale extension or an inconsistently-cased DB value.
export async function extractMaterialContent(filePath, materialType) {
  if (!fs.existsSync(filePath)) {
    return { lines: [], warnings: [`File not found on disk: ${filePath}`] };
  }

  const kind = sniffFileKind(filePath);
  console.log(`[extractMaterialContent] ${path.basename(filePath)} — declared type="${materialType}", sniffed kind="${kind}"`);

  if (kind === "pdf") return extractFromPdf(filePath);
  if (kind === "docx") return extractFromDocx(filePath);
  if (kind === "pptx") return extractFromPptxFallback(filePath);

  if (kind === "xlsx") {
    return { lines: [], warnings: [`${path.basename(filePath)} is an Excel file — not a supported material type for answer extraction.`] };
  }

  return {
    lines: [],
    warnings: [
      `Could not identify ${path.basename(filePath)} as a PDF, Word, or PowerPoint file (declared type was "${materialType}"). ` +
        `The file may be corrupted, or the stored fileUrl may be pointing at the wrong file.`,
    ],
  };
}

export default extractMaterialContent;