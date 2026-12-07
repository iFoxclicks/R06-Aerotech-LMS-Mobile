import multer from "multer";
import path from "path";
import fs from "fs";

// Served by the /uploads/newsletters static mount added to server.js
const DIR = path.join(process.cwd(), "uploads", "newsletters");
if (!fs.existsSync(DIR)) fs.mkdirSync(DIR, { recursive: true });

const storage = multer.diskStorage({
  destination: (req, file, cb) => cb(null, DIR),
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname).toLowerCase();
    cb(null, `${file.fieldname}-${Date.now()}-${Math.round(Math.random() * 1e6)}${ext}`);
  },
});

const IMAGES = ["image/jpeg", "image/png", "image/webp"];
function fileFilter(req, file, cb) {
  if (file.fieldname === "cover") {
    return IMAGES.includes(file.mimetype) ? cb(null, true) : cb(new Error("Cover must be a JPG, PNG or WebP image"), false);
  }
  if (file.fieldname === "attachment") {
    return [...IMAGES, "application/pdf"].includes(file.mimetype)
      ? cb(null, true)
      : cb(new Error("Attachment must be a PDF or an image"), false);
  }
  return cb(new Error("Unexpected file"), false);
}

const upload = multer({ storage, fileFilter, limits: { fileSize: 8 * 1024 * 1024 } }).fields([
  { name: "cover", maxCount: 1 },
  { name: "attachment", maxCount: 1 },
]);

// Wrapper so upload errors come back as clean JSON (400) instead of an HTML error page
export function campusPostUpload(req, res, next) {
  upload(req, res, (err) => {
    if (!err) return next();
    const message = err.code === "LIMIT_FILE_SIZE" ? "File is too large (max 8 MB)" : err.message || "Upload failed";
    return res.status(400).json({ message });
  });
}
