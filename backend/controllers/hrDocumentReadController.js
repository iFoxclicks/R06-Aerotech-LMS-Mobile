import fs from "fs";
import path from "path";
import HRDocument from "../models/hrDocumentModel.js";

// Read-only HR documents for the mobile app (teachers read what HR published).
// Create / edit / version management stays on the web portal.

// GET /api/hr/documents?audience=teacher&isActive=true&category=policy
export const getHRDocuments = async (req, res) => {
  try {
    const { category, audience, isActive } = req.query;
    const filter = {};
    if (category) filter.category = category;
    if (audience) filter.audience = audience; // matches if the audience array contains this value
    if (isActive !== undefined) filter.isActive = isActive === "true";
    const documents = await HRDocument.find(filter).sort({ createdAt: -1 });
    return res.status(200).json(documents);
  } catch (error) {
    console.error("GET HR DOCUMENTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/hr/documents/:documentId/stream   (token header or ?token=)
export const streamHRDocument = async (req, res) => {
  try {
    const document = await HRDocument.findById(req.params.documentId);
    if (!document) return res.status(404).json({ message: "Document not found" });

    const current = document.versions.find((v) => v.versionNumber === document.currentVersion);
    if (!current) return res.status(404).json({ message: "Current version file not found" });

    const absolutePath = path.join(process.cwd(), current.fileUrl.replace(/^\//, ""));
    if (!fs.existsSync(absolutePath)) return res.status(404).json({ message: "File not found on disk" });

    res.setHeader("Content-Type", current.fileType || "application/pdf");
    res.setHeader("Content-Disposition", "inline");
    res.setHeader("Cache-Control", "no-store");
    fs.createReadStream(absolutePath).pipe(res);
  } catch (error) {
    console.error("STREAM HR DOCUMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};
