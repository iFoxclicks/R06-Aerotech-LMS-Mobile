import fs from "fs";
import path from "path";
import mongoose from "mongoose";
import multer from "multer";
import Student from "../models/studentModel.js";
import Teacher from "../models/teacherModel.js";
import Director from "../models/directorModel.js";
import User from "../models/userModel.js";
import College from "../models/collegeModel.js";
import MasterProfile from "../models/masterProfileModel.js";
import StudentSubjectProgress from "../models/studentProgressModel.js";
import PersonDocument from "../models/personDocumentModel.js";

/* ==================================================================== */
/*  Master Console -> Document Management (Document Bank)               */
/*                                                                      */
/*  GET    /document-bank/:kind                    list everyone        */
/*  GET    /document-bank/:kind/:id                one person + files   */
/*  POST   /document-bank/:kind/:id/documents      add a document       */
/*  PATCH  /document-bank/:kind/:id/documents/:docId   edit / replace   */
/*  DELETE /document-bank/:kind/:id/documents/:docId   remove           */
/*                                                                      */
/*  kind = student | teacher | director | master                        */
/*  Students and teachers are read from, and written to, their own      */
/*  existing documents arrays so nothing else in the app changes.       */
/* ==================================================================== */

const KINDS = ["student", "teacher", "director", "master"];
const LIST_CAP = 8000;
const idStr = (v) => (v ? String(v) : "");
const safeSeg = (s) => String(s || "").replace(/[^a-zA-Z0-9_-]/g, "");
const isOid = (v) => mongoose.isValidObjectId(v);

/* ---------------- catalog: what each kind of person should have ----- */
const CATEGORY_OPTIONS = {
  student: ["Identity Proof", "Address Proof", "Passport", "Community Certificate", "10th Marksheet", "12th Marksheet", "Transfer Certificate", "Migration Certificate", "Photo", "Internship Certificate", "Semester Certificate", "Course Completion Certificate", "Other"],
  teacher: ["Identity Proof", "Address Proof", "Educational Certificate", "Experience Letter", "Offer Letter", "Bank Proof", "Photo", "Other"],
  director: ["Identity Proof", "Address Proof", "Educational Certificate", "Appointment Letter", "Contract / Agreement", "Bank Proof", "Photo", "Other"],
  master: ["Identity Proof", "Address Proof", "Educational Certificate", "Appointment Letter", "Contract / Agreement", "Bank Proof", "Photo", "Other"],
};

const CATALOG = {
  student: [
    { key: "aadhaar", label: "Aadhaar Card", required: true, dual: true },
    { key: "pan", label: "PAN Card", dual: true },
    { key: "address", label: "Address Proof" },
    { key: "passport", label: "Passport" },
    { key: "community", label: "Community Certificate", required: true },
    { key: "tenth", label: "10th Marksheet", required: true },
    { key: "twelfth", label: "12th Marksheet", required: true },
    { key: "transfer", label: "Transfer Certificate", required: true },
    { key: "migration", label: "Migration Certificate" },
    { key: "photo", label: "Photo", required: true },
    { key: "internship", label: "Internship Certificate" },
    { key: "semester", label: "Semester Certificate" },
    { key: "completion", label: "Course Completion Certificate" },
    { key: "achievement", label: "Achievement Certificate" },
  ],
  teacher: [
    { key: "aadhaar", label: "Aadhaar Card", required: true, dual: true },
    { key: "pan", label: "PAN Card", required: true, dual: true },
    { key: "bank", label: "Bank Proof", required: true },
    { key: "photo", label: "Photo", required: true },
    { key: "address", label: "Address Proof" },
    { key: "education", label: "Educational Certificate" },
    { key: "experience", label: "Experience Letter" },
    { key: "offer", label: "Offer Letter" },
  ],
  director: [
    { key: "aadhaar", label: "Aadhaar Card", required: true, dual: true },
    { key: "pan", label: "PAN Card", required: true, dual: true },
    { key: "photo", label: "Photo", required: true },
    { key: "address", label: "Address Proof" },
    { key: "education", label: "Educational Certificate" },
    { key: "appointment", label: "Appointment Letter" },
    { key: "contract", label: "Contract / Agreement" },
    { key: "bank", label: "Bank Proof" },
  ],
};
CATALOG.master = CATALOG.director;

const CATEGORY_KEY = {
  "Address Proof": "address", Passport: "passport", "Community Certificate": "community",
  "10th Marksheet": "tenth", "12th Marksheet": "twelfth", "Transfer Certificate": "transfer",
  "Migration Certificate": "migration", Photo: "photo", "Internship Certificate": "internship",
  "Semester Certificate": "semester", "Course Completion Certificate": "completion",
  "Bank Proof": "bank", "Educational Certificate": "education", "Experience Letter": "experience",
  "Offer Letter": "offer", "Appointment Letter": "appointment", "Contract / Agreement": "contract",
  "Achievement Certificate": "achievement",
};

function classify(category, name) {
  const n = String(name || "").toLowerCase();
  if (category === "Identity Proof") {
    if (/\bpan\b/.test(n)) return "pan";
    if (/a{1,2}dh?a{1,2}r|uidai/.test(n)) return "aadhaar";
    if (/passport/.test(n)) return "passport";
    return "identity";
  }
  return CATEGORY_KEY[category] || "other";
}

/* ---------------- lookups ------------------------------------------- */
async function loadStructure() {
  const colleges = await College.find().select("name branches._id branches.label branches.departments._id branches.departments.name branches.departments.batches._id branches.departments.batches.label").lean();
  const collegeName = new Map();
  const dept = new Map(); // id -> { name, collegeId }
  const batch = new Map(); // id -> { label, departmentId, collegeId }
  for (const c of colleges) {
    collegeName.set(idStr(c._id), c.name);
    for (const b of c.branches || []) {
      for (const d of b.departments || []) {
        dept.set(idStr(d._id), { name: d.name, collegeId: idStr(c._id) });
        for (const bt of d.batches || []) batch.set(idStr(bt._id), { label: bt.label, departmentId: idStr(d._id), collegeId: idStr(c._id) });
      }
    }
  }
  return { colleges, collegeName, dept, batch };
}

/* ---------------- document normalisation ---------------------------- */
const baseName = (u) => (u ? decodeURIComponent(String(u).split("/").pop() || "") : "");

function normStudentDoc(d) {
  return {
    id: idStr(d._id), source: "document", name: d.name || d.category || "Document", category: d.category || "Other",
    key: classify(d.category, d.name), side: d.side || null, semester: d.semester || "",
    fileUrl: d.fileUrl || "", fileName: d.fileName || baseName(d.fileUrl), verified: Boolean(d.verified),
    reupload: Boolean(d.reuploadRequested), createdAt: d.createdAt || null,
  };
}
function normTeacherDoc(d) {
  return {
    id: idStr(d._id), source: "document", name: d.name || d.category || "Document", category: d.category || "Other",
    key: classify(d.category, d.name), side: d.side || null, semester: "",
    fileUrl: d.filePath || "", fileName: baseName(d.filePath), verified: Boolean(d.verified),
    reupload: Boolean(d.reuploadRequested), createdAt: d.uploadedOn || null,
  };
}
function normPersonDoc(d) {
  return {
    id: idStr(d._id), source: "document", name: d.name, category: d.category, key: classify(d.category, d.name),
    side: d.side || null, semester: "", fileUrl: d.fileUrl, fileName: d.fileName || baseName(d.fileUrl),
    verified: Boolean(d.verified), reupload: false, createdAt: d.createdAt || null,
  };
}

// Internship + achievement certificates live inside those records on a student.
function studentCertDocs(s) {
  const out = [];
  for (const it of s.internships || []) {
    if (it?.certificate?.fileUrl) {
      out.push({
        id: `internship:${idStr(it._id)}`, source: "internship", name: `${it.companyName || "Internship"} Certificate`,
        category: "Internship Certificate", key: "internship", side: null, semester: it.semesterNumber ? `Semester ${it.semesterNumber}` : "",
        fileUrl: it.certificate.fileUrl, fileName: it.certificate.fileName || baseName(it.certificate.fileUrl), verified: false, reupload: false, createdAt: it.updatedAt || it.createdAt || null,
      });
    }
  }
  for (const a of s.achievements || []) {
    if (a?.certificate?.fileUrl) {
      out.push({
        id: `achievement:${idStr(a._id)}`, source: "achievement", name: `${a.title || "Achievement"} Certificate`,
        category: "Achievement Certificate", key: "achievement", side: null, semester: "",
        fileUrl: a.certificate.fileUrl, fileName: a.certificate.fileName || baseName(a.certificate.fileUrl), verified: false, reupload: false, createdAt: a.updatedAt || a.createdAt || null,
      });
    }
  }
  return out;
}

/* ---------------- completeness -------------------------------------- */
function evaluate(kind, docs) {
  const catalog = CATALOG[kind];
  const present = docs.filter((d) => d.fileUrl);
  const byKey = new Map();
  for (const d of present) { if (!byKey.has(d.key)) byKey.set(d.key, []); byKey.get(d.key).push(d); }
  if (byKey.has("identity") && !byKey.has("aadhaar")) byKey.set("aadhaar", byKey.get("identity"));

  const have = [];
  const partial = []; // [{ key, label, missingSide }]
  for (const c of catalog) {
    const list = byKey.get(c.key);
    if (!list || !list.length) continue;
    if (c.dual && list.some((d) => d.side)) {
      const f = list.some((d) => d.side === "front");
      const b = list.some((d) => d.side === "back");
      if (f && b) have.push(c.key);
      else partial.push({ key: c.key, label: c.label, missingSide: f ? "back" : "front" });
    } else have.push(c.key);
  }
  const partialKeys = new Set(partial.map((p) => p.key));
  const required = catalog.filter((c) => c.required);
  const missing = [];
  for (const c of required) {
    if (have.includes(c.key)) continue;
    const p = partial.find((x) => x.key === c.key);
    missing.push({ key: c.key, label: p ? `${c.label} (${p.missingSide})` : c.label });
  }
  const done = required.length - missing.length;
  return {
    have, partial,
    partialKeys: [...partialKeys],
    missing,
    completion: required.length ? Math.round((done / required.length) * 100) : 100,
  };
}

/* ---------------- loaders (one uniform shape per person) ------------ */
const STUDENT_SELECT = "userId collegeId branchId departmentId batchId roll status studentProfile documents internships._id internships.companyName internships.semesterNumber internships.certificate internships.updatedAt achievements._id achievements.title achievements.certificate achievements.updatedAt";

function buildRow(kind, base, docs, ctxExtra = {}) {
  const ev = evaluate(kind, docs);
  const withFile = docs.filter((d) => d.fileUrl);
  return {
    kind,
    ...base,
    docs: withFile.length,
    unverified: withFile.filter((d) => d.source === "document" && !d.verified).length,
    reupload: withFile.filter((d) => d.reupload).length,
    have: ev.have,
    partialKeys: ev.partialKeys,
    missing: ev.missing.map((m) => m.label),
    missingKeys: ev.missing.map((m) => m.key),
    completion: ev.completion,
    ...ctxExtra,
  };
}

async function loadStudents(st, onlyId) {
  const filter = onlyId ? { _id: onlyId } : {};
  const students = await Student.find(filter).select(STUDENT_SELECT).limit(LIST_CAP).lean();
  const users = await User.find({ _id: { $in: students.map((s) => s.userId) } }).select("name email phone").lean();
  const um = new Map(users.map((u) => [idStr(u._id), u]));

  const appr = new Map();
  const agg = await StudentSubjectProgress.aggregate([
    { $match: onlyId ? { studentId: new mongoose.Types.ObjectId(onlyId) } : {} },
    {
      $project: {
        studentId: 1,
        units: {
          $size: {
            $filter: {
              input: { $ifNull: ["$units", []] }, as: "u",
              cond: { $anyElementTrue: [{ $map: { input: { $ifNull: ["$$u.attempts", []] }, as: "a", in: { $eq: ["$$a.passed", true] } } }] },
            },
          },
        },
        finals: { $cond: [{ $anyElementTrue: [{ $map: { input: { $ifNull: ["$finalAssessment.attempts", []] }, as: "a", in: { $eq: ["$$a.passed", true] } } }] }, 1, 0] },
      },
    },
    { $group: { _id: "$studentId", units: { $sum: "$units" }, finals: { $sum: "$finals" } } },
  ]).catch((e) => { console.error("DOC BANK appreciation agg:", e.message); return []; });
  for (const a of agg) appr.set(idStr(a._id), { units: a.units, finals: a.finals });

  return students.map((s) => {
    const u = um.get(idStr(s.userId)) || {};
    const docs = [...(s.documents || []).map(normStudentDoc), ...studentCertDocs(s)];
    const dep = st.dept.get(idStr(s.departmentId));
    const bt = st.batch.get(idStr(s.batchId));
    const ap = appr.get(idStr(s._id)) || { units: 0, finals: 0 };
    const row = buildRow("student", {
      id: idStr(s._id), name: u.name || "Unknown student", idLabel: s.roll || "", phone: u.phone || "", email: u.email || "",
      collegeId: idStr(s.collegeId), college: st.collegeName.get(idStr(s.collegeId)) || "-",
      departmentId: idStr(s.departmentId), department: dep?.name || "", batchId: idStr(s.batchId), batch: bt?.label || "",
      photo: s.studentProfile || null, status: s.status || "Active", subtitle: [dep?.name, bt?.label].filter(Boolean).join(" · "),
    }, docs, {
      internships: { total: (s.internships || []).length, withCert: (s.internships || []).filter((i) => i?.certificate?.fileUrl).length },
      achievements: { total: (s.achievements || []).length, withCert: (s.achievements || []).filter((a) => a?.certificate?.fileUrl).length },
      semesterDocs: docs.filter((d) => d.key === "semester" && d.fileUrl).length,
      appreciation: ap.units, completionCerts: ap.finals,
    });
    return { row, docs };
  });
}

async function loadTeachers(st, onlyId) {
  const filter = onlyId ? { _id: onlyId } : {};
  const teachers = await Teacher.find(filter).select("userId collegeId departmentIds employeeId designation isHOD status personal.staffProfile documents").limit(LIST_CAP).lean();
  const users = await User.find({ _id: { $in: teachers.map((t) => t.userId) } }).select("name email phone").lean();
  const um = new Map(users.map((u) => [idStr(u._id), u]));
  return teachers.map((t) => {
    const u = um.get(idStr(t.userId)) || {};
    const docs = (t.documents || []).map(normTeacherDoc);
    const deps = (t.departmentIds || []).map((d) => st.dept.get(idStr(d))?.name).filter(Boolean);
    const row = buildRow("teacher", {
      id: idStr(t._id), name: u.name || "Unknown teacher", idLabel: t.employeeId || "", phone: u.phone || "", email: u.email || "",
      collegeId: idStr(t.collegeId), college: st.collegeName.get(idStr(t.collegeId)) || "-",
      departmentId: idStr(t.departmentIds?.[0]), departmentIds: (t.departmentIds || []).map(idStr), department: deps.join(", "), batchId: "", batch: "",
      photo: t.personal?.staffProfile || null, status: t.status || "Active",
      subtitle: [t.designation, t.isHOD ? "HOD" : null].filter(Boolean).join(" · "),
    }, docs);
    return { row, docs };
  });
}

async function loadDirectors(st, onlyId) {
  const filter = onlyId ? { userId: onlyId } : {};
  const dirs = await Director.find(filter).select("userId collegeIds").limit(LIST_CAP).lean();
  const users = await User.find({ _id: { $in: dirs.map((d) => d.userId) } }).select("name email phone").lean();
  const um = new Map(users.map((u) => [idStr(u._id), u]));
  const files = await PersonDocument.find({ ownerType: "director", ownerUserId: { $in: dirs.map((d) => d.userId) } }).lean();
  const fm = new Map();
  for (const f of files) { const k = idStr(f.ownerUserId); if (!fm.has(k)) fm.set(k, []); fm.get(k).push(normPersonDoc(f)); }
  return dirs.map((d) => {
    const u = um.get(idStr(d.userId)) || {};
    const docs = fm.get(idStr(d.userId)) || [];
    const names = (d.collegeIds || []).map((c) => st.collegeName.get(idStr(c))).filter(Boolean);
    const row = buildRow("director", {
      id: idStr(d.userId), name: u.name || "Unknown director", idLabel: "Director", phone: u.phone || "", email: u.email || "",
      collegeId: idStr(d.collegeIds?.[0]), college: names.join(", ") || "-", collegeIds: (d.collegeIds || []).map(idStr),
      departmentId: "", department: "", batchId: "", batch: "", photo: null, status: "Active", subtitle: names.length > 1 ? `${names.length} colleges` : names[0] || "Director",
    }, docs);
    return { row, docs };
  });
}

async function loadMasters(st, onlyId) {
  const filter = onlyId ? { _id: onlyId, role: "master" } : { role: "master" };
  const users = await User.find(filter).select("name email phone").limit(LIST_CAP).lean();
  const profiles = await MasterProfile.find({ userId: { $in: users.map((u) => u._id) } }).select("userId profilePhoto designation").lean();
  const pm = new Map(profiles.map((p) => [idStr(p.userId), p]));
  const files = await PersonDocument.find({ ownerType: "master", ownerUserId: { $in: users.map((u) => u._id) } }).lean();
  const fm = new Map();
  for (const f of files) { const k = idStr(f.ownerUserId); if (!fm.has(k)) fm.set(k, []); fm.get(k).push(normPersonDoc(f)); }
  return users.map((u) => {
    const p = pm.get(idStr(u._id)) || {};
    const docs = fm.get(idStr(u._id)) || [];
    const row = buildRow("master", {
      id: idStr(u._id), name: u.name, idLabel: "Master", phone: u.phone || "", email: u.email || "",
      collegeId: "", college: "All colleges", departmentId: "", department: "", batchId: "", batch: "",
      photo: p.profilePhoto || null, status: "Active", subtitle: p.designation || "Master",
    }, docs);
    return { row, docs };
  });
}

const LOADERS = { student: loadStudents, teacher: loadTeachers, director: loadDirectors, master: loadMasters };

function filterOptions(st) {
  return {
    colleges: st.colleges.map((c) => ({ id: idStr(c._id), name: c.name })),
    departments: [...st.dept.entries()].map(([id, d]) => ({ id, name: d.name, collegeId: d.collegeId })),
    batches: [...st.batch.entries()].map(([id, b]) => ({ id, label: b.label, departmentId: b.departmentId, collegeId: b.collegeId })),
  };
}

/* ======================= handlers ================================== */
export const listDocumentBank = async (req, res) => {
  try {
    const { kind } = req.params;
    if (!KINDS.includes(kind)) return res.status(400).json({ message: "Unknown kind" });
    const st = await loadStructure();
    const items = await LOADERS[kind](st);
    return res.status(200).json({
      kind,
      catalog: CATALOG[kind],
      categories: CATEGORY_OPTIONS[kind],
      filters: filterOptions(st),
      people: items.map((i) => i.row).sort((a, b) => a.name.localeCompare(b.name)),
      generatedAt: new Date().toISOString(),
    });
  } catch (error) {
    console.error("DOCUMENT BANK LIST ERROR:", error);
    return res.status(500).json({ message: "Could not load the document bank", error: error.message });
  }
};

export const getDocumentBankPerson = async (req, res) => {
  try {
    const { kind, id } = req.params;
    if (!KINDS.includes(kind) || !isOid(id)) return res.status(400).json({ message: "Invalid request" });
    const st = await loadStructure();
    const [item] = await LOADERS[kind](st, id);
    if (!item) return res.status(404).json({ message: "Person not found" });
    const docs = item.docs.filter((d) => d.fileUrl).sort((a, b) => new Date(b.createdAt || 0) - new Date(a.createdAt || 0));
    return res.status(200).json({
      kind, catalog: CATALOG[kind], categories: CATEGORY_OPTIONS[kind], person: item.row, documents: docs,
      partial: evaluate(kind, item.docs).partial,
    });
  } catch (error) {
    console.error("DOCUMENT BANK PERSON ERROR:", error);
    return res.status(500).json({ message: "Could not load documents", error: error.message });
  }
};

/* ---------------- upload (multer) ----------------------------------- */
const ALLOWED = ["application/pdf", "image/jpeg", "image/jpg", "image/png", "image/webp", "application/msword", "application/vnd.openxmlformats-officedocument.wordprocessingml.document"];
const folderFor = (kind, id) => {
  const seg = safeSeg(id);
  if (kind === "student") return { dir: path.join(process.cwd(), "uploads", "students", seg, "documents"), url: `/uploads/students/${seg}/documents` };
  if (kind === "teacher") return { dir: path.join(process.cwd(), "uploads", "teachers", seg, "documents"), url: `/uploads/teachers/${seg}/documents` };
  return { dir: path.join(process.cwd(), "uploads", "masters", "documents", seg), url: `/uploads/masters/documents/${seg}` };
};

const storage = multer.diskStorage({
  destination: (req, file, cb) => {
    try {
      if (!KINDS.includes(req.params.kind) || !isOid(req.params.id)) return cb(new Error("Invalid upload target"));
      const { dir } = folderFor(req.params.kind, req.params.id);
      fs.mkdirSync(dir, { recursive: true });
      cb(null, dir);
    } catch (e) { cb(e); }
  },
  filename: (req, file, cb) => cb(null, `${Date.now()}-bank${path.extname(file.originalname).toLowerCase()}`),
});
export const documentBankUpload = multer({
  storage,
  limits: { fileSize: 15 * 1024 * 1024 },
  fileFilter: (req, file, cb) => (ALLOWED.includes(file.mimetype) ? cb(null, true) : cb(new Error("Only PDF, image or Word files are allowed"), false)),
});

const removeFile = (url) => {
  try {
    if (!url || !String(url).startsWith("/uploads/")) return;
    const full = path.join(process.cwd(), url);
    if (full.startsWith(path.join(process.cwd(), "uploads"))) fs.unlink(full, () => {});
  } catch { /* best effort */ }
};

const cleanSide = (v) => (v === "front" || v === "back" ? v : null);

async function actingName(req) {
  const u = await User.findById(req.authUser?.userId).select("name").lean();
  return u?.name || "Master";
}

async function loadOwner(kind, id) {
  if (kind === "student") return Student.findById(id);
  if (kind === "teacher") return Teacher.findById(id);
  if (kind === "director") return Director.findOne({ userId: id }).select("_id userId");
  return User.findOne({ _id: id, role: "master" }).select("_id");
}

export const addDocumentBankFile = async (req, res) => {
  try {
    const { kind, id } = req.params;
    if (!KINDS.includes(kind) || !isOid(id)) return res.status(400).json({ message: "Invalid request" });
    if (!req.file) return res.status(400).json({ message: "Please choose a file" });
    const owner = await loadOwner(kind, id);
    if (!owner) { removeFile(folderFor(kind, id).url + "/" + req.file.filename); return res.status(404).json({ message: "Person not found" }); }

    const category = CATEGORY_OPTIONS[kind].includes(req.body.category) ? req.body.category : "Other";
    const name = String(req.body.name || "").trim() || category;
    const side = cleanSide(req.body.side);
    const fileUrl = `${folderFor(kind, id).url}/${req.file.filename}`;
    const by = await actingName(req);

    if (kind === "student") {
      owner.documents.push({
        name, category, side, semester: String(req.body.semester || "").trim() || undefined, fileUrl,
        fileName: req.file.originalname, verified: true, verifiedBy: req.authUser.userId, verifiedByName: by, verifiedAt: new Date(),
      });
      await owner.save({ validateModifiedOnly: true });
    } else if (kind === "teacher") {
      owner.documents.push({
        name, category, side, type: path.extname(req.file.originalname).replace(".", "").toLowerCase() || "other",
        size: `${Math.max(1, Math.round(req.file.size / 1024))} KB`, filePath: fileUrl, verified: true,
      });
      await owner.save({ validateModifiedOnly: true });
    } else {
      await PersonDocument.create({
        ownerType: kind, ownerUserId: id, name, category, side, fileUrl, fileName: req.file.originalname, size: req.file.size,
        verified: true, verifiedByName: by, verifiedAt: new Date(), uploadedByName: by,
      });
    }
    return res.status(201).json({ message: "Document added" });
  } catch (error) {
    console.error("DOCUMENT BANK ADD ERROR:", error);
    return res.status(500).json({ message: "Could not add the document", error: error.message });
  }
};

export const updateDocumentBankFile = async (req, res) => {
  try {
    const { kind, id, docId } = req.params;
    if (!KINDS.includes(kind) || !isOid(id)) return res.status(400).json({ message: "Invalid request" });
    const owner = await loadOwner(kind, id);
    if (!owner) return res.status(404).json({ message: "Person not found" });

    const b = req.body || {};
    const newUrl = req.file ? `${folderFor(kind, id).url}/${req.file.filename}` : null;
    const by = await actingName(req);

    // Certificates embedded in a student's internship / achievement records.
    if (kind === "student" && /^(internship|achievement):/.test(docId)) {
      const [type, subId] = docId.split(":");
      const list = type === "internship" ? owner.internships : owner.achievements;
      const item = list.id(subId);
      if (!item) return res.status(404).json({ message: "Record not found" });
      if (!newUrl) return res.status(400).json({ message: "Choose a file to replace the certificate" });
      removeFile(item.certificate?.fileUrl);
      item.certificate = { fileUrl: newUrl, fileName: req.file.originalname };
      await owner.save({ validateModifiedOnly: true });
      return res.status(200).json({ message: "Certificate replaced" });
    }

    if (kind === "student" || kind === "teacher") {
      const doc = owner.documents.id(docId);
      if (!doc) return res.status(404).json({ message: "Document not found" });
      if (typeof b.name === "string" && b.name.trim()) doc.name = b.name.trim();
      if (CATEGORY_OPTIONS[kind].includes(b.category)) doc.category = b.category;
      if ("side" in b) doc.side = cleanSide(b.side);
      if (kind === "student" && "semester" in b) doc.semester = String(b.semester || "").trim();
      if ("verified" in b) {
        const v = b.verified === true || b.verified === "true";
        doc.verified = v;
        if (kind === "student") { doc.verifiedBy = v ? req.authUser.userId : null; doc.verifiedByName = v ? by : null; doc.verifiedAt = v ? new Date() : null; }
        if (v) doc.reuploadRequested = false;
      }
      if (newUrl) {
        if (kind === "student") { removeFile(doc.fileUrl); doc.fileUrl = newUrl; doc.fileName = req.file.originalname; }
        else { removeFile(doc.filePath); doc.filePath = newUrl; doc.size = `${Math.max(1, Math.round(req.file.size / 1024))} KB`; doc.type = path.extname(req.file.originalname).replace(".", "").toLowerCase() || "other"; }
        doc.reuploadRequested = false;
      }
      await owner.save({ validateModifiedOnly: true });
      return res.status(200).json({ message: "Document updated" });
    }

    if (!isOid(docId)) return res.status(400).json({ message: "Invalid document" });
    const doc = await PersonDocument.findOne({ _id: docId, ownerType: kind, ownerUserId: id });
    if (!doc) return res.status(404).json({ message: "Document not found" });
    if (typeof b.name === "string" && b.name.trim()) doc.name = b.name.trim();
    if (CATEGORY_OPTIONS[kind].includes(b.category)) doc.category = b.category;
    if ("side" in b) doc.side = cleanSide(b.side);
    if ("verified" in b) { const v = b.verified === true || b.verified === "true"; doc.verified = v; doc.verifiedByName = v ? by : null; doc.verifiedAt = v ? new Date() : null; }
    if (newUrl) { removeFile(doc.fileUrl); doc.fileUrl = newUrl; doc.fileName = req.file.originalname; doc.size = req.file.size; }
    await doc.save();
    return res.status(200).json({ message: "Document updated" });
  } catch (error) {
    console.error("DOCUMENT BANK UPDATE ERROR:", error);
    return res.status(500).json({ message: "Could not update the document", error: error.message });
  }
};

export const deleteDocumentBankFile = async (req, res) => {
  try {
    const { kind, id, docId } = req.params;
    if (!KINDS.includes(kind) || !isOid(id)) return res.status(400).json({ message: "Invalid request" });
    const owner = await loadOwner(kind, id);
    if (!owner) return res.status(404).json({ message: "Person not found" });

    if (kind === "student" && /^(internship|achievement):/.test(docId)) {
      const [type, subId] = docId.split(":");
      const item = (type === "internship" ? owner.internships : owner.achievements).id(subId);
      if (!item) return res.status(404).json({ message: "Record not found" });
      removeFile(item.certificate?.fileUrl);
      item.certificate = { fileUrl: null, fileName: null }; // the record stays; only its certificate goes
      await owner.save({ validateModifiedOnly: true });
      return res.status(200).json({ message: "Certificate removed" });
    }
    if (kind === "student" || kind === "teacher") {
      const doc = owner.documents.id(docId);
      if (!doc) return res.status(404).json({ message: "Document not found" });
      removeFile(kind === "student" ? doc.fileUrl : doc.filePath);
      owner.documents.pull(docId);
      await owner.save({ validateModifiedOnly: true });
      return res.status(200).json({ message: "Document deleted" });
    }
    if (!isOid(docId)) return res.status(400).json({ message: "Invalid document" });
    const doc = await PersonDocument.findOneAndDelete({ _id: docId, ownerType: kind, ownerUserId: id });
    if (!doc) return res.status(404).json({ message: "Document not found" });
    removeFile(doc.fileUrl);
    return res.status(200).json({ message: "Document deleted" });
  } catch (error) {
    console.error("DOCUMENT BANK DELETE ERROR:", error);
    return res.status(500).json({ message: "Could not delete the document", error: error.message });
  }
};
