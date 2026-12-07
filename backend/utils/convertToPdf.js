import { execFile } from "child_process";
import { promisify } from "util";
import path from "path";
import fs from "fs/promises";
import os from "os";

const execFileAsync = promisify(execFile);

// execFile doesn't resolve PATH the same way an interactive shell does on
// Windows, so soffice can be found in PowerShell but not from Node. Use
// the known install path on Windows; rely on PATH on Linux (prod).
const SOFFICE_BIN =
  os.platform() === "win32"
    ? "C:\\Program Files\\LibreOffice\\program\\soffice.exe"
    : "soffice";

export async function convertToPdfAndCleanup(originalAbsPath, outDir) {
  await execFileAsync(SOFFICE_BIN, [
    "--headless",
    "--convert-to", "pdf",
    "--outdir", outDir,
    originalAbsPath,
  ]);

  const pdfName = path.basename(originalAbsPath, path.extname(originalAbsPath)) + ".pdf";
  const pdfAbsPath = path.join(outDir, pdfName);

  await fs.access(pdfAbsPath);
  await fs.unlink(originalAbsPath);

  return pdfAbsPath;
}