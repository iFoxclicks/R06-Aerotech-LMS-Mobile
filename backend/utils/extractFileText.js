// import fs from "fs";
// import mammoth from "mammoth";
// import * as pdfParseModule from "pdf-parse";
// const pdfParse = pdfParseModule.default || pdfParseModule;

// export async function extractFileText(filePath, fileType) {
//   if (fileType === "Document") {
//     const { value } = await mammoth.extractRawText({ path: filePath });
//     return value;
//   }
//   if (fileType === "PDF") {
//     const buffer = fs.readFileSync(filePath);
//     const { text } = await pdfParse(buffer);
//     return text;
//   }
//   throw new Error(`Unsupported file type for extraction: ${fileType}`);
// }

import fs from "fs";
import mammoth from "mammoth";
import { createRequire } from "module";

const require = createRequire(import.meta.url);
const { PDFParse } = require("pdf-parse");

export async function extractFileText(filePath, fileType) {
  if (fileType === "Document") {
    const { value } = await mammoth.extractRawText({ path: filePath });
    return value;
  }
  if (fileType === "PDF") {
    const buffer = fs.readFileSync(filePath);
    const parser = new PDFParse({ data: buffer });
    const result = await parser.getText();
    return result.text;
  }
  throw new Error(`Unsupported file type for extraction: ${fileType}`);
}