// utils/generateCertificate.js
import { PDFDocument, rgb, StandardFonts, degrees } from "pdf-lib";
import fs from "fs/promises";
import path from "path";
import { fileURLToPath } from "url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const LOGO_PATH = path.join(__dirname, "..", "assets", "R06_logo.png");

export async function generateCertificatePdf({
  studentName,
  roll,
  collegeName,
  courseName,
  subjectCode,
  subjectName,
  unitName,
  yearNumber,
  semesterNumber,
  batchLabel,
  scorePercentage,
  attemptNumber,
  dateIssued,
  signatoryName,
  signatoryTitle = "Course Instructor",
}) {
  const pdfDoc = await PDFDocument.create();
  const page = pdfDoc.addPage([841.89, 595.28]); // A4 landscape
  const { width, height } = page.getSize();

  const serifBold = await pdfDoc.embedFont(StandardFonts.TimesRomanBold);
  const serif = await pdfDoc.embedFont(StandardFonts.TimesRoman);
  const serifItalic = await pdfDoc.embedFont(StandardFonts.TimesRomanItalic);

  const navy = rgb(0.078, 0.129, 0.239);
  const gold = rgb(0.69, 0.553, 0.247);
  const goldSoft = rgb(0.87, 0.8, 0.62);
  const ivory = rgb(0.984, 0.973, 0.949);
  const charcoal = rgb(0.227, 0.227, 0.243);
  const slate = rgb(0.46, 0.47, 0.51);

  // ---- Embed the real logo ----
  let logoImage = null;
  try {
    const logoBytes = await fs.readFile(LOGO_PATH);
    logoImage = await pdfDoc.embedPng(logoBytes);
  } catch (err) {
    console.warn("Certificate: logo not found at", LOGO_PATH, "— continuing without it.");
  }

  // ---- Background wash ----
  page.drawRectangle({ x: 0, y: 0, width, height, color: ivory });

  // ---- Large faint watermark logo, center of the page, behind all text ----
  if (logoImage) {
    const wmSize = 340;
    const wmScale = wmSize / logoImage.width;
    page.drawImage(logoImage, {
      x: width / 2 - wmSize / 2,
      y: height / 2 - (logoImage.height * wmScale) / 2 - 10,
      width: wmSize,
      height: logoImage.height * wmScale,
      opacity: 0.05,
    });
  }

  function centerText(text, y, font, size, color = charcoal, tracking = 0) {
    if (tracking === 0) {
      const w = font.widthOfTextAtSize(text, size);
      page.drawText(text, { x: (width - w) / 2, y, size, font, color });
      return;
    }
    const totalWidth = [...text].reduce((sum, ch) => sum + font.widthOfTextAtSize(ch, size) + tracking, -tracking);
    let x = (width - totalWidth) / 2;
    for (const ch of text) {
      page.drawText(ch, { x, y, size, font, color });
      x += font.widthOfTextAtSize(ch, size) + tracking;
    }
  }
  function centerTextAt(cx, yy, text, font, size, color) {
    const w = font.widthOfTextAtSize(text, size);
    page.drawText(text, { x: cx - w / 2, y: yy, size, font, color });
  }

  // ---- Frame: navy rule + gold hairline inset, plus corner ornaments ----
  const margin = 34;
  page.drawRectangle({
    x: margin, y: margin, width: width - margin * 2, height: height - margin * 2,
    borderColor: navy, borderWidth: 2,
  });
  page.drawRectangle({
    x: margin + 9, y: margin + 9, width: width - (margin + 9) * 2, height: height - (margin + 9) * 2,
    borderColor: goldSoft, borderWidth: 0.75,
  });

  // Ornamental corner brackets in gold — the "wow" detail that reads as engraved
  const bracket = 26;
  [
    { x: margin + 9, y: height - margin - 9, fx: 1, fy: -1 },
    { x: width - margin - 9, y: height - margin - 9, fx: -1, fy: -1 },
    { x: margin + 9, y: margin + 9, fx: 1, fy: 1 },
    { x: width - margin - 9, y: margin + 9, fx: -1, fy: 1 },
  ].forEach(({ x, y, fx, fy }) => {
    page.drawLine({ start: { x, y }, end: { x: x + bracket * fx, y }, thickness: 2, color: gold });
    page.drawLine({ start: { x, y }, end: { x, y: y + bracket * fy }, thickness: 2, color: gold });
  });

  let y = height - 74;

  // Logo emblem at top, above the institution name
  if (logoImage) {
    const logoH = 46;
    const logoScale = logoH / logoImage.height;
    const logoW = logoImage.width * logoScale;
    page.drawImage(logoImage, { x: width / 2 - logoW / 2, y: y - logoH + 8, width: logoW, height: logoH });
    y -= logoH + 6;
  }

  centerText(collegeName.toUpperCase(), y, serifBold, 11, navy, 2.4);
  y -= 10;
  centerText("Learning & Campus OS", y, serifItalic, 8.5, slate, 0.6);
  y -= 40;

  centerText("Certificate of Achievement", y, serifBold, 33, navy);
  y -= 14;

  const ruleWidth = 230;
  page.drawLine({ start: { x: width / 2 - ruleWidth / 2, y }, end: { x: width / 2 + ruleWidth / 2, y }, thickness: 1.2, color: gold });
  page.drawLine({ start: { x: width / 2 - ruleWidth / 2, y: y - 4 }, end: { x: width / 2 + ruleWidth / 2, y: y - 4 }, thickness: 0.5, color: gold });
  y -= 42;

  centerText("This certifies that", y, serifItalic, 13, slate);
  y -= 38;

  centerText(studentName, y, serifBold, 27, navy);
  y -= 4;
  // subtle gold underline beneath the name — draws the eye, feels intentional
  const nameWidth = serifBold.widthOfTextAtSize(studentName, 27);
  page.drawLine({
    start: { x: width / 2 - nameWidth / 2 - 6, y: y - 6 },
    end: { x: width / 2 + nameWidth / 2 + 6, y: y - 6 },
    thickness: 0.75, color: goldSoft,
  });
  y -= 24;

  const rollBits = [`Roll No. ${roll}`, batchLabel].filter(Boolean).join("   ·   ");
  centerText(rollBits, y, serif, 10.5, slate);
  y -= 36;

  const completionLine = unitName ? "has successfully completed" : "has successfully completed the Final Assessment for";
  centerText(completionLine, y, serif, 13, charcoal);
  y -= 23;

  centerText(unitName ? `"${unitName}"` : `"${subjectName}"`, y, serifBold, 16, navy);
  y -= 21;

  if (unitName) {
    centerText(`in ${subjectName}${subjectCode ? "  (" + subjectCode + ")" : ""}`, y, serif, 11.5, slate);
    y -= 19;
  }

  centerText(`${courseName}   ·   Year ${yearNumber}, Semester ${semesterNumber}`, y, serifItalic, 10.5, slate);

    // ---- Score: prominent, centered above the seal ----
    y -= 36;
    const scoreLabel = "Score Achieved:  ";
    const scoreValue = `${scorePercentage}%`;
    const labelW = serifItalic.widthOfTextAtSize(scoreLabel, 14);
    const valueW = serifBold.widthOfTextAtSize(scoreValue, 24);
    const scoreX = (width - (labelW + valueW)) / 2;
    page.drawText(scoreLabel, { x: scoreX, y, size: 14, font: serifItalic, color: slate });
    page.drawText(scoreValue, { x: scoreX + labelW, y: y - 2, size: 24, font: serifBold, color: navy });

  // ---- Footer band ----
  const footerY = margin + 58;

  const dateStr = dateIssued.toLocaleDateString("en-IN", { year: "numeric", month: "long", day: "numeric" });
  page.drawText("Date of Issue", { x: margin + 55, y: footerY + 22, size: 9, font: serifBold, color: navy });
  page.drawText(dateStr, { x: margin + 55, y: footerY + 6, size: 10.5, font: serif, color: charcoal });
  page.drawLine({ start: { x: margin + 55, y: footerY - 6 }, end: { x: margin + 55 + 130, y: footerY - 6 }, thickness: 0.75, color: slate });
  // page.drawText(`Attempt #${attemptNumber}  ·  Score ${scorePercentage}%`, { x: margin + 55, y: footerY - 22, size: 9, font: serif, color: slate });
  page.drawText(`Attempt #${attemptNumber}`, { x: margin + 55, y: footerY - 22, size: 9, font: serif, color: slate });

  // Seal — bolder, with a laurel-like double ring and the logo mark inside
  const sealCx = width / 2;
  const sealCy = footerY + 8;
  const sealR = 38;
  page.drawCircle({ x: sealCx, y: sealCy, size: sealR, color: navy });
  page.drawCircle({ x: sealCx, y: sealCy, size: sealR, borderColor: gold, borderWidth: 2.5 });
  page.drawCircle({ x: sealCx, y: sealCy, size: sealR - 7, borderColor: gold, borderWidth: 0.6 });

  if (logoImage) {
    const sealLogoH = 30;
    const sealLogoScale = sealLogoH / logoImage.height;
    const sealLogoW = logoImage.width * sealLogoScale;
    page.drawImage(logoImage, {
      x: sealCx - sealLogoW / 2, y: sealCy - 2,
      width: sealLogoW, height: sealLogoH, opacity: 0.95,
    });
    centerTextAt(sealCx, sealCy - 24, `${scorePercentage}% PASSED`, serifBold, 7, gold);
  } else {
    centerTextAt(sealCx, sealCy + 6, "PASSED", serifBold, 9, gold);
    centerTextAt(sealCx, sealCy - 7, `${scorePercentage}%`, serifBold, 13, gold);
  }

  const sigX = width - margin - 55 - 150;
  page.drawLine({ start: { x: sigX, y: footerY - 6 }, end: { x: sigX + 150, y: footerY - 6 }, thickness: 0.75, color: slate });
  page.drawText(signatoryName || "Authorized Signatory", { x: sigX, y: footerY + 6, size: 11, font: serifBold, color: navy });
  page.drawText(signatoryTitle, { x: sigX, y: footerY - 22, size: 9, font: serifItalic, color: slate });

  const pdfBytes = await pdfDoc.save();
  return Buffer.from(pdfBytes);
}