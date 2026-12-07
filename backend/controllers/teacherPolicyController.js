import crypto from "crypto";
import fs from "fs";
import path from "path";
import HRDocument from "../models/hrDocumentModel.js";
import TeacherPolicyAcceptance from "../models/teacherPolicyAcceptanceModel.js";
import { sendEmail } from "../utils/sendEmail.js";
import { resolveTeacher } from "../utils/teacherPlacements.js";

const OTP_TTL_MS = 10 * 60 * 1000;
const OTP_MAX_ATTEMPTS = 5;

// ---------------------------------------------------------------------------
// REGISTRY — every mandatory sign-with-OTP document (besides Code of Ethics).
// To add another one later, add a line here. Order = order shown to teacher.
// The key must equal the "Role tag" you type on the HR Documents page.
// ---------------------------------------------------------------------------
export const POLICIES = {
  daily_reporting_guidelines: { label: "Daily Reporting Guidelines" },
};

const keyOk = (k) => Object.prototype.hasOwnProperty.call(POLICIES, k);

async function getPolicyDocument(roleTag) {
  return HRDocument.findOne({ category: "policy", roleTag, isActive: true }).sort({ updatedAt: -1 });
}

const hashOtp = (code) => crypto.createHash("sha256").update(code).digest("hex");
const generateOtp = () => String(Math.floor(100000 + Math.random() * 900000));

async function getOrCreateRecord(teacher, doc, roleTag) {
  let record = await TeacherPolicyAcceptance.findOne({ teacherId: teacher._id, roleTag });

  if (!record) {
    const personId = teacher.userId?._id || teacher.userId;
    // Accepted once per PERSON (a master teaching in two colleges signs once).
    const earlier = await TeacherPolicyAcceptance.findOne({
      userId: personId, roleTag, documentId: doc._id, accepted: true, acceptedVersion: doc.currentVersion,
    });
    return TeacherPolicyAcceptance.create({
      teacherId: teacher._id,
      userId: personId,
      roleTag,
      documentId: doc._id,
      accepted: Boolean(earlier),
      acceptedAt: earlier?.acceptedAt || null,
      acceptedVersion: earlier ? doc.currentVersion : null,
      requiredVersion: doc.currentVersion,
      history: earlier ? [{ documentVersion: doc.currentVersion, acceptedAt: earlier.acceptedAt || new Date(), ip: null }] : [],
    });
  }

  // New upload (v2, v3...) or a different document -> re-open the requirement.
  const docChanged = String(record.documentId) !== String(doc._id);
  const versionMoved = record.requiredVersion !== doc.currentVersion;
  if (docChanged || versionMoved) {
    record.documentId = doc._id;
    record.requiredVersion = doc.currentVersion;
    if (record.acceptedVersion !== doc.currentVersion) record.accepted = false;
    record.otpCodeHash = null;
    record.otpExpiresAt = null;
    record.otpVerifiedForVersion = null;
    await record.save();
  }
  return record;
}

// GET /api/teacher-policies/status?userId=
// -> { requiresAcceptance, pending:[{key,label,title,currentVersion,...}], maskedEmail }
export const getPolicyStatus = async (req, res) => {
  try {
    const userId = req.authUser?.userId || req.query.userId;
    if (!userId) return res.status(400).json({ message: "userId is required" });

    const teacher = await resolveTeacher(userId, req, ["userId", "name email"]);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const email = teacher.userId?.email || "";
    const maskedEmail = email.replace(/^(.{2}).+(@.+)$/, "$1***$2");

    const pending = [];
    const items = [];
    for (const [key, cfg] of Object.entries(POLICIES)) {
      const doc = await getPolicyDocument(key);
      if (!doc) continue; // not uploaded yet -> never blocks anyone
      const record = await getOrCreateRecord(teacher, doc, key);
      const signed = record.accepted && record.acceptedVersion === doc.currentVersion;
      const item = {
        key, label: cfg.label, title: doc.title, currentVersion: doc.currentVersion,
        signed, previouslyAccepted: record.acceptedVersion != null,
      };
      items.push(item);
      if (!signed) pending.push(item);
    }

    return res.status(200).json({ requiresAcceptance: pending.length > 0, pending, items, maskedEmail });
  } catch (error) {
    console.error("GET POLICY STATUS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teacher-policies/:key/document
export const getPolicyDocumentMeta = async (req, res) => {
  try {
    const { key } = req.params;
    if (!keyOk(key)) return res.status(404).json({ message: "Unknown document" });
    const doc = await getPolicyDocument(key);
    if (!doc) return res.status(404).json({ message: "Document not configured" });
    const v = doc.versions.find((x) => x.versionNumber === doc.currentVersion);
    if (!v) return res.status(404).json({ message: "Current version file not found" });
    return res.status(200).json({
      documentId: doc._id, title: doc.title, description: doc.description,
      currentVersion: doc.currentVersion, fileName: v.fileName, fileType: v.fileType,
      label: POLICIES[key].label,
    });
  } catch (error) {
    console.error("GET POLICY DOC META ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teacher-policies/:key/document/stream  (inline only, no download header)
export const streamPolicyDocument = async (req, res) => {
  try {
    const { key } = req.params;
    if (!keyOk(key)) return res.status(404).json({ message: "Unknown document" });
    const doc = await getPolicyDocument(key);
    if (!doc) return res.status(404).json({ message: "Document not configured" });
    const v = doc.versions.find((x) => x.versionNumber === doc.currentVersion);
    if (!v) return res.status(404).json({ message: "Current version file not found" });

    const absolutePath = path.join(process.cwd(), v.fileUrl.replace(/^\//, ""));
    if (!fs.existsSync(absolutePath)) return res.status(404).json({ message: "File not found on disk" });

    res.setHeader("Content-Type", v.fileType || "application/pdf");
    res.setHeader("Content-Disposition", "inline");
    res.setHeader("Cache-Control", "no-store");
    fs.createReadStream(absolutePath).pipe(res);
  } catch (error) {
    console.error("STREAM POLICY DOC ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teacher-policies/:key/send-otp   body: { userId }
export const sendPolicyOtp = async (req, res) => {
  try {
    const { key } = req.params;
    if (!keyOk(key)) return res.status(404).json({ message: "Unknown document" });
    const { userId } = req.body;
    if (!userId) return res.status(400).json({ message: "userId is required" });

    const teacher = await resolveTeacher(userId, req, ["userId", "name email"]);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const email = teacher.userId?.email;
    if (!email) return res.status(400).json({ message: "No email on file for this account. Please contact HR/Administration." });

    const doc = await getPolicyDocument(key);
    if (!doc) return res.status(404).json({ message: "Document not configured" });

    const record = await getOrCreateRecord(teacher, doc, key);
    if (record.accepted && record.acceptedVersion === doc.currentVersion) {
      return res.status(409).json({ message: `You have already accepted the current ${POLICIES[key].label}.` });
    }

    const code = generateOtp();
    record.otpCodeHash = hashOtp(code);
    record.otpExpiresAt = new Date(Date.now() + OTP_TTL_MS);
    record.otpAttempts = 0;
    record.otpVerifiedForVersion = null;
    await record.save();

    const label = POLICIES[key].label;
    await sendEmail({
      to: email,
      subject: `R06 Aerotech — ${label} Acceptance OTP`,
      html: `
        <div style="margin:0; padding:0; background-color:#f5f3ef; font-family: 'Segoe UI', Arial, sans-serif;">
          <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background-color:#f5f3ef; padding:40px 0;">
            <tr><td align="center">
              <table role="presentation" width="480" cellpadding="0" cellspacing="0" style="background-color:#ffffff; border-radius:16px; overflow:hidden; box-shadow:0 4px 24px rgba(20,44,87,0.08);">
                <tr><td style="background: linear-gradient(120deg, #D4A06A, #B9824A); padding:28px 32px;">
                  <p style="margin:0; color:#ffffff; font-size:12px; letter-spacing:2px; text-transform:uppercase; font-weight:600;">R06 Aerotech</p>
                  <p style="margin:2px 0 0; color:rgba(255,255,255,0.85); font-size:11px; letter-spacing:1px;">Learning &amp; Campus OS</p>
                </td></tr>
                <tr><td style="padding:36px 32px 28px;">
                  <p style="margin:0 0 4px; color:#142C57; font-size:18px; font-weight:600;">${label} Acceptance</p>
                  <p style="margin:0 0 28px; color:#666666; font-size:14px; line-height:1.6;">
                    Hello ${teacher.userId?.name || "Teacher"}, use the code below to confirm your acceptance of the R06 Aerotech ${label}. Valid for the next <strong>10 minutes</strong>.
                  </p>
                  <div style="background-color:#f5f3ef; border:1px solid #e8e2d8; border-radius:12px; padding:22px; text-align:center; margin-bottom:28px;">
                    <span style="font-size:32px; font-weight:700; letter-spacing:10px; color:#142C57; font-family: 'Courier New', monospace;">${code}</span>
                  </div>
                  <p style="margin:0; color:#999999; font-size:12px; line-height:1.6;">If you did not request this, please contact HR/Administration.</p>
                </td></tr>
                <tr><td style="padding:20px 32px; border-top:1px solid #f0ede7;">
                  <p style="margin:0; color:#b3b3b3; font-size:11px; text-align:center;">© ${new Date().getFullYear()} R06 Aerotech · This is an automated message, please don't reply.</p>
                </td></tr>
              </table>
            </td></tr>
          </table>
        </div>`,
    });

    return res.status(200).json({ message: "OTP sent to your registered email.", channel: "email" });
  } catch (error) {
    console.error("SEND POLICY OTP ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teacher-policies/:key/verify-otp   body: { userId, code }
export const verifyPolicyOtp = async (req, res) => {
  try {
    const { key } = req.params;
    if (!keyOk(key)) return res.status(404).json({ message: "Unknown document" });
    const { userId, code } = req.body;
    if (!userId) return res.status(400).json({ message: "userId is required" });
    if (!code || !/^\d{6}$/.test(code)) return res.status(400).json({ message: "Enter the 6-digit code" });

    const teacher = await resolveTeacher(userId, req);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });
    const doc = await getPolicyDocument(key);
    if (!doc) return res.status(404).json({ message: "Document not configured" });

    const record = await TeacherPolicyAcceptance.findOne({ teacherId: teacher._id, roleTag: key });
    if (!record || !record.otpCodeHash || !record.otpExpiresAt) {
      return res.status(400).json({ message: "No OTP was requested. Please request a new code." });
    }
    if (record.otpExpiresAt < new Date()) return res.status(410).json({ message: "This code has expired. Please request a new one." });
    if (record.otpAttempts >= OTP_MAX_ATTEMPTS) return res.status(429).json({ message: "Too many incorrect attempts. Please request a new code." });

    if (hashOtp(code) !== record.otpCodeHash) {
      record.otpAttempts += 1;
      await record.save();
      return res.status(400).json({ message: "That code didn't match. Please try again." });
    }

    record.otpVerifiedForVersion = doc.currentVersion;
    record.otpCodeHash = null;
    record.otpExpiresAt = null;
    record.otpAttempts = 0;
    await record.save();
    return res.status(200).json({ message: "OTP verified.", verified: true });
  } catch (error) {
    console.error("VERIFY POLICY OTP ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teacher-policies/:key/accept   body: { userId }
export const acceptPolicy = async (req, res) => {
  try {
    const { key } = req.params;
    if (!keyOk(key)) return res.status(404).json({ message: "Unknown document" });
    const { userId } = req.body;
    if (!userId) return res.status(400).json({ message: "userId is required" });

    const teacher = await resolveTeacher(userId, req);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });
    const doc = await getPolicyDocument(key);
    if (!doc) return res.status(404).json({ message: "Document not configured" });

    const record = await TeacherPolicyAcceptance.findOne({ teacherId: teacher._id, roleTag: key });
    if (!record) return res.status(404).json({ message: "Acceptance record not found" });
    if (record.otpVerifiedForVersion !== doc.currentVersion) {
      return res.status(403).json({ message: "OTP verification required before accepting." });
    }

    const now = new Date();
    record.accepted = true;
    record.acceptedAt = now;
    record.acceptedVersion = doc.currentVersion;
    record.otpVerifiedForVersion = null;
    record.history.push({ documentVersion: doc.currentVersion, acceptedAt: now, ip: req.ip || null });
    await record.save();

    return res.status(200).json({ message: `${POLICIES[key].label} accepted.`, accepted: true, acceptedVersion: doc.currentVersion });
  } catch (error) {
    console.error("ACCEPT POLICY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};
