import multer from "multer";
import path from "path";
import fs from "fs";

const UPLOAD_DIR = path.join(process.cwd(), "uploads", "students");

// Ensure the folder exists at startup
if (!fs.existsSync(UPLOAD_DIR)) {
  fs.mkdirSync(UPLOAD_DIR, { recursive: true });
}

const storage = multer.diskStorage({
  destination: (req, file, cb) => {
    cb(null, UPLOAD_DIR);
  },
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname);
    const uniqueName = `${req.params.studentId}-${Date.now()}${ext}`;
    cb(null, uniqueName);
  },
});

function fileFilter(req, file, cb) {
  if (!file.mimetype.startsWith("image/")) {
    return cb(new Error("Only image files are allowed"), false);
  }
  cb(null, true);
}

export const uploadStudentProfile = multer({
  storage,
  fileFilter,
  limits: { fileSize: 2 * 1024 * 1024 }, // 2MB
});


// middleware/uploadMiddleware.js — add this alongside uploadStudentProfile

const documentStorage = multer.diskStorage({
    destination: (req, file, cb) => {
      const dir = path.join(process.cwd(), "uploads", "students", req.params.studentId, "documents");
      fs.mkdirSync(dir, { recursive: true });
      cb(null, dir);
    },
    filename: (req, file, cb) => {
      const ext = path.extname(file.originalname);
      cb(null, `${Date.now()}-${file.fieldname}${ext}`);
    },
  });
  
  function documentFileFilter(req, file, cb) {
    const allowed = ["application/pdf", "image/jpeg", "image/jpg", "image/png"];
    if (!allowed.includes(file.mimetype)) {
      return cb(new Error("Only PDF, JPG or PNG files are allowed"), false);
    }
    cb(null, true);
  }
  
  export const uploadStudentDocument = multer({
    storage: documentStorage,
    fileFilter: documentFileFilter,
    limits: { fileSize: 5 * 1024 * 1024 }, // 5MB, matches frontend limit
  });

  // ---- Course materials & question bank uploads ----
  const courseMaterialStorage = multer.diskStorage({
    destination: (req, file, cb) => {
      const dir = path.join(process.cwd(), "uploads", "courses", req.params.courseId, "units", req.params.unitId);
      fs.mkdirSync(dir, { recursive: true });
      cb(null, dir);
    },
    filename: (req, file, cb) => {
      const ext = path.extname(file.originalname);
      const unique = `${Date.now()}-${Math.round(Math.random() * 1e9)}`;
      cb(null, `${unique}${ext}`);
    },
  });
  
function courseMaterialFileFilter(req, file, cb) {
  const allowed = [
    "video/mp4", "video/quicktime", "video/x-msvideo", "video/webm",
    "application/pdf",
    "application/vnd.ms-powerpoint",
    "application/vnd.openxmlformats-officedocument.presentationml.presentation",
    "application/msword",
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    "text/plain",
  ];
  if (!allowed.includes(file.mimetype)) {
    return cb(new Error("File type not allowed"), false);
  }
  cb(null, true);
}

export const uploadCourseMaterial = multer({
  storage: courseMaterialStorage,
  fileFilter: courseMaterialFileFilter,
  limits: { fileSize: 500 * 1024 * 1024 }, // 500MB — videos are large; adjust as needed
});

// ---- Master profile photo uploads ----
const masterProfileStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    const dir = path.join(process.cwd(), "uploads", "masters", req.params.userId);
    fs.mkdirSync(dir, { recursive: true });
    cb(null, dir);
  },
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname);
    cb(null, `profile-${Date.now()}${ext}`);
  },
});

function masterProfileFileFilter(req, file, cb) {
  if (!file.mimetype.startsWith("image/")) {
    return cb(new Error("Only image files are allowed"), false);
  }
  cb(null, true);
}

export const uploadMasterProfile = multer({
  storage: masterProfileStorage,
  fileFilter: masterProfileFileFilter,
  limits: { fileSize: 2 * 1024 * 1024 }, // 2MB
});

// ---- Manuals (standalone, not tied to any course/unit) ----
const manualStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    const dir = path.join(process.cwd(), "uploads", "manuals");
    fs.mkdirSync(dir, { recursive: true });
    cb(null, dir);
  },
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname);
    const unique = `${Date.now()}-${Math.round(Math.random() * 1e9)}`;
    cb(null, `${unique}${ext}`);
  },
});

function manualFileFilter(req, file, cb) {
  const allowed = [
    "application/pdf",
    "application/vnd.ms-powerpoint",
    "application/vnd.openxmlformats-officedocument.presentationml.presentation",
    "application/msword",
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    "text/plain",
  ];
  if (!allowed.includes(file.mimetype)) {
    return cb(new Error("Manuals must be PDF, PPT or Document files"), false);
  }
  cb(null, true);
}

export const uploadManual = multer({
  storage: manualStorage,
  fileFilter: manualFileFilter,
  limits: {
    fileSize: 100 * 1024 * 1024, // 100MB per file
    files: 100,                  // max files per request
    fields: 500,                 // names[], types[], descriptions[] count as fields
  },
});

const teacherDocumentStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    const dir = path.join(process.cwd(), "uploads", "teachers", req.params.teacherId, "documents");
    fs.mkdirSync(dir, { recursive: true });
    cb(null, dir);
  },
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname);
    cb(null, `${Date.now()}-${file.fieldname}${ext}`);
  },
});
export const uploadTeacherDocument = multer({ storage: teacherDocumentStorage, fileFilter: documentFileFilter, limits: { fileSize: 5 * 1024 * 1024 } });

// ---- Teacher profile photo uploads ----
const teacherProfileStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    const dir = path.join(process.cwd(), "uploads", "teachers", req.params.teacherId);
    fs.mkdirSync(dir, { recursive: true });
    cb(null, dir);
  },
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname);
    cb(null, `profile-${Date.now()}${ext}`);
  },
});

function teacherProfileFileFilter(req, file, cb) {
  if (!file.mimetype.startsWith("image/")) {
    return cb(new Error("Only image files are allowed"), false);
  }
  cb(null, true);
}

export const uploadTeacherProfile = multer({
  storage: teacherProfileStorage,
  fileFilter: teacherProfileFileFilter,
  limits: { fileSize: 2 * 1024 * 1024 }, // 2MB
});

// ---- HR documents (policies, manuals, JDs) ----
const hrDocumentStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    const dir = path.join(process.cwd(), "uploads", "hr", "documents");
    fs.mkdirSync(dir, { recursive: true });
    cb(null, dir);
  },
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname);
    const unique = `${Date.now()}-${Math.round(Math.random() * 1e9)}`;
    cb(null, `${unique}${ext}`);
  },
});

function hrDocumentFileFilter(req, file, cb) {
  const allowed = [
    "application/pdf",
    "application/vnd.ms-powerpoint",
    "application/vnd.openxmlformats-officedocument.presentationml.presentation",
    "application/msword",
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  ];
  if (!allowed.includes(file.mimetype)) {
    return cb(new Error("HR documents must be PDF, PPT or Word files"), false);
  }
  cb(null, true);
}

export const uploadHRDocument = multer({
  storage: hrDocumentStorage,
  fileFilter: hrDocumentFileFilter,
  limits: { fileSize: 50 * 1024 * 1024 }, // 50MB
});

// ---- Written assignment pages ----
// The browser renders every photo / PDF page to a compressed JPEG before upload, so
// each page arrives as its own small image ("pages"), plus an optional merged "pdf".
const safeSegment = (s) => String(s || "").replace(/[^a-zA-Z0-9_-]/g, "");

const assignmentStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    const dir = path.join(process.cwd(), "uploads", "students", safeSegment(req.params.studentId), "assignments");
    fs.mkdirSync(dir, { recursive: true });
    cb(null, dir);
  },
  filename: (req, file, cb) => {
    const ext = file.fieldname === "pdf" ? ".pdf" : ".jpg";
    const rand = Math.round(Math.random() * 1e6);
    cb(null, `${safeSegment(req.params.subjectId)}-${Date.now()}-${rand}-${file.fieldname}${ext}`);
  },
});

function assignmentFileFilter(req, file, cb) {
  if (file.fieldname === "pdf") {
    return file.mimetype === "application/pdf" ? cb(null, true) : cb(new Error("Only a PDF is allowed for the combined file"), false);
  }
  if (file.fieldname === "pages") {
    return ["image/jpeg", "image/png"].includes(file.mimetype) ? cb(null, true) : cb(new Error("Only JPG or PNG page images are allowed"), false);
  }
  return cb(new Error("Only 'pages' and 'pdf' fields are allowed"), false);
}

export const uploadAssignmentFiles = multer({
  storage: assignmentStorage,
  fileFilter: assignmentFileFilter,
  limits: { fileSize: 25 * 1024 * 1024, files: 41 }, // up to 40 pages + 1 combined PDF
}).fields([
  { name: "pages", maxCount: 40 },
  { name: "pdf", maxCount: 1 },
]);

// ---- Teacher material submissions (held for master approval) ----
const submissionStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    const dir = path.join(process.cwd(), "uploads", "submissions", String(req.authUser?.userId || "unknown"));
    fs.mkdirSync(dir, { recursive: true });
    cb(null, dir);
  },
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname);
    cb(null, `${Date.now()}-${Math.round(Math.random() * 1e9)}${ext}`);
  },
});

export const uploadSubmissionFile = multer({
  storage: submissionStorage,
  fileFilter: courseMaterialFileFilter,
  limits: { fileSize: 500 * 1024 * 1024 },
});


// ---- Teacher question-bank submissions (held for master approval) ----
const qbSubmissionStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    const dir = path.join(process.cwd(), "uploads", "qb-submissions", String(req.authUser?.userId || "unknown"));
    fs.mkdirSync(dir, { recursive: true });
    cb(null, dir);
  },
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname) || (file.mimetype === "application/pdf" ? ".pdf" : "");
    cb(null, `${Date.now()}-${Math.round(Math.random() * 1e9)}${ext}`);
  },
});

function qbSubmissionFileFilter(req, file, cb) {
  const allowed = [
    "application/pdf",
    "application/msword",
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  ];
  if (!allowed.includes(file.mimetype)) {
    return cb(new Error("Question banks must be a PDF or Word document"), false);
  }
  cb(null, true);
}

export const uploadQuestionBankSubmission = multer({
  storage: qbSubmissionStorage,
  fileFilter: qbSubmissionFileFilter,
  limits: { fileSize: 25 * 1024 * 1024 }, // 25MB
});


// ---- Teacher punch selfie (mobile attendance) ----
const teacherPunchStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    const dir = path.join(process.cwd(), "uploads", "teacher-attendance", String(req.params.teacherId));
    fs.mkdirSync(dir, { recursive: true });
    cb(null, dir);
  },
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname) || ".jpg";
    cb(null, `${Date.now()}-punch${ext}`);
  },
});

export const uploadTeacherPunchPhoto = multer({
  storage: teacherPunchStorage,
  fileFilter: (req, file, cb) => {
    if (!file.mimetype.startsWith("image/")) return cb(new Error("Only image files are allowed"), false);
    cb(null, true);
  },
  limits: { fileSize: 5 * 1024 * 1024 }, // 5MB
});
