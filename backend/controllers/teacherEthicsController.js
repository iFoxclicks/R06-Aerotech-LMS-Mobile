import crypto from "crypto";
import Teacher from "../models/teacherModel.js";
import User from "../models/userModel.js";
import HRDocument from "../models/hrDocumentModel.js";
import TeacherEthicsAcceptance from "../models/teacherEthicsAcceptanceModel.js";
import { sendEmail } from "../utils/sendEmail.js"; // adjust path to wherever sendEmail actually lives
import { resolveTeacher } from "../utils/teacherPlacements.js";

const OTP_TTL_MS = 10 * 60 * 1000; // 10 minutes
const OTP_MAX_ATTEMPTS = 5;

// The Code of Ethics is identified by category. This assumes ONE active
// HRDocument with category "policy" and roleTag "code_of_ethics" — adjust
// the query below if you tag it differently. Simplest: filter by title
// containing "Code of Ethics", or better, add a stable roleTag when you
// upload it via the HR Documents module.
async function getEthicsDocument() {
  const doc = await HRDocument.findOne({
    category: "policy",
    roleTag: "code_of_ethics",
    isActive: true,
  }).sort({ updatedAt: -1 });
  return doc;
}

function hashOtp(code) {
  return crypto.createHash("sha256").update(code).digest("hex");
}

function generateOtp() {
  return String(Math.floor(100000 + Math.random() * 900000)); // 6-digit
}

async function getOrCreateAcceptanceRecord(teacher, doc) {
  let record = await TeacherEthicsAcceptance.findOne({ teacherId: teacher._id });

  if (!record) {
    const personId = teacher.userId?._id || teacher.userId;
    // Same person teaching in another college already accepted this exact version -> carry it over,
    // so the Code of Ethics is accepted once per person, not once per college.
    const earlier = await TeacherEthicsAcceptance.findOne({
      userId: personId,
      documentId: doc._id,
      accepted: true,
      acceptedVersion: doc.currentVersion,
    });
    record = await TeacherEthicsAcceptance.create({
      teacherId: teacher._id,
      userId: personId,
      documentId: doc._id,
      accepted: Boolean(earlier),
      acceptedAt: earlier?.acceptedAt || null,
      acceptedVersion: earlier ? doc.currentVersion : null,
      requiredVersion: doc.currentVersion,
      history: earlier ? [{ documentVersion: doc.currentVersion, acceptedAt: earlier.acceptedAt || new Date(), ip: null }] : [],
    });
    return record;
  }

  // If the linked document changed, or its version moved forward,
  // re-open the requirement (re-prompt).
  const docChanged = String(record.documentId) !== String(doc._id);
  const versionMoved = record.requiredVersion !== doc.currentVersion;

  if (docChanged || versionMoved) {
    record.documentId = doc._id;
    record.requiredVersion = doc.currentVersion;
    // Only reset `accepted` if they haven't already accepted THIS version
    if (record.acceptedVersion !== doc.currentVersion) {
      record.accepted = false;
    }
    record.otpCodeHash = null;
    record.otpExpiresAt = null;
    record.otpVerifiedForVersion = null;
    await record.save();
  }

  return record;
}

// GET /api/teacher-ethics/status?userId=
// Called on login / dashboard mount to decide whether to show the gate page.
// Also usable as middleware-style check elsewhere if you prefer wrapping routes later.
export const getEthicsStatus = async (req, res) => {
  try {
    const userId = req.authUser?.userId || req.query.userId;
    if (!userId) return res.status(400).json({ message: "userId is required" });

    const teacher = await resolveTeacher(userId, req, ["userId", "name email"]);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await getEthicsDocument();
    if (!doc) {
      // No ethics document configured yet — don't block login.
      return res.status(200).json({ required: false, requiresAcceptance: false, accepted: true, reason: "no_document" });
    }

    const record = await getOrCreateAcceptanceRecord(teacher, doc);
    const email = teacher.userId?.email || "";
    const maskedEmail = email.replace(/^(.{2}).+(@.+)$/, "$1***$2");

    return res.status(200).json({
      required: true,
      requiresAcceptance: !(record.accepted && record.acceptedVersion === doc.currentVersion),
      accepted: record.accepted,
      currentVersion: doc.currentVersion,
      requiredVersion: record.requiredVersion,
      documentId: doc._id,
      documentTitle: doc.title,
      previouslyAccepted: record.accepted,
      maskedEmail,
    });
  } catch (error) {
    console.error("GET ETHICS STATUS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teacher-ethics/document?userId=
// Returns metadata + streamable file info for the material viewer (view-only).
// The actual PDF bytes are streamed by your existing /api/... stream route
// pattern for HRDocument versions — reuse whatever streams other materials,
// OR expose one here. See streamEthicsDocument below.
export const getEthicsDocumentMeta = async (req, res) => {
  try {
    const doc = await getEthicsDocument();
    if (!doc) return res.status(404).json({ message: "Code of Ethics document not configured" });

    const currentVersionDoc = doc.versions.find((v) => v.versionNumber === doc.currentVersion);
    if (!currentVersionDoc) return res.status(404).json({ message: "Current version file not found" });

    return res.status(200).json({
      documentId: doc._id,
      title: doc.title,
      description: doc.description, // put your short "gist" text in HRDocument.description
      currentVersion: doc.currentVersion,
      fileName: currentVersionDoc.fileName,
      fileType: currentVersionDoc.fileType,
    });
  } catch (error) {
    console.error("GET ETHICS DOCUMENT META ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teacher-ethics/document/stream?userId=
// Streams the PDF bytes for the view-only viewer (same pattern MaterialViewer
// already uses for other file types — fetch with Bearer token, blob it client-side).
// NOTE: fileUrl is currently stored as a relative path like
// "/uploads/hr/documents/xxx.pdf" — adjust the fs read below to your actual
// storage layout / disk root if it differs.
import fs from "fs";
import path from "path";

export const streamEthicsDocument = async (req, res) => {
  try {
    const doc = await getEthicsDocument();
    if (!doc) return res.status(404).json({ message: "Code of Ethics document not configured" });

    const currentVersionDoc = doc.versions.find((v) => v.versionNumber === doc.currentVersion);
    if (!currentVersionDoc) return res.status(404).json({ message: "Current version file not found" });

    // fileUrl like "/uploads/hr/documents/xxx.pdf" -> resolve against your uploads root
    const relativePath = currentVersionDoc.fileUrl.replace(/^\//, "");
    const absolutePath = path.join(process.cwd(), relativePath);

    if (!fs.existsSync(absolutePath)) {
      return res.status(404).json({ message: "File not found on disk" });
    }

    res.setHeader("Content-Type", currentVersionDoc.fileType || "application/pdf");
    // Intentionally NOT setting Content-Disposition: attachment — inline only.
    res.setHeader("Content-Disposition", "inline");
    // Discourage caching/download via browser UI where possible (not bulletproof).
    res.setHeader("Cache-Control", "no-store");
    fs.createReadStream(absolutePath).pipe(res);
  } catch (error) {
    console.error("STREAM ETHICS DOCUMENT ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teacher-ethics/send-otp
// Body: { userId }
// Sends a 6-digit OTP to the teacher's email. Requires they've reached this
// step (frontend gates this behind "I have read the document" first, but
// backend doesn't strictly enforce read-time — that's a UX nicety only).
export const sendEthicsOtp = async (req, res) => {
  try {
    const { userId } = req.body;
    if (!userId) return res.status(400).json({ message: "userId is required" });

    const teacher = await resolveTeacher(userId, req, ["userId", "name email"]);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const email = teacher.userId?.email;
    if (!email) {
      return res.status(400).json({ message: "No email on file for this account. Please contact HR/Administration." });
    }

    const doc = await getEthicsDocument();
    if (!doc) return res.status(404).json({ message: "Code of Ethics document not configured" });

    const record = await getOrCreateAcceptanceRecord(teacher, doc);

    if (record.accepted && record.acceptedVersion === doc.currentVersion) {
      return res.status(409).json({ message: "You have already accepted the current Code of Ethics." });
    }

    const code = generateOtp();
    record.otpCodeHash = hashOtp(code);
    record.otpExpiresAt = new Date(Date.now() + OTP_TTL_MS);
    record.otpAttempts = 0;
    record.otpVerifiedForVersion = null;
    await record.save();

    await sendEmail({
      to: email,
      subject: "R06 Aerotech — Code of Ethics Acceptance OTP",
      html: `
        <div style="margin:0; padding:0; background-color:#f5f3ef; font-family: 'Segoe UI', Arial, sans-serif;">
          <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background-color:#f5f3ef; padding:40px 0;">
            <tr>
              <td align="center">
                <table role="presentation" width="480" cellpadding="0" cellspacing="0" style="background-color:#ffffff; border-radius:16px; overflow:hidden; box-shadow:0 4px 24px rgba(20,44,87,0.08);">
                  <tr>
                    <td style="background: linear-gradient(120deg, #D4A06A, #B9824A); padding:28px 32px;">
                      <p style="margin:0; color:#ffffff; font-size:12px; letter-spacing:2px; text-transform:uppercase; font-weight:600;">R06 Aerotech</p>
                      <p style="margin:2px 0 0; color:rgba(255,255,255,0.85); font-size:11px; letter-spacing:1px;">Learning &amp; Campus OS</p>
                    </td>
                  </tr>
                  <tr>
                    <td style="padding:36px 32px 28px;">
                      <p style="margin:0 0 4px; color:#142C57; font-size:18px; font-weight:600;">Code of Ethics Acceptance</p>
                      <p style="margin:0 0 28px; color:#666666; font-size:14px; line-height:1.6;">
                        Hello ${teacher.userId?.name || "Teacher"}, use the code below to confirm your acceptance of the R06 Aerotech Code of Ethics & Standards of Professional Conduct. Valid for the next <strong>10 minutes</strong>.
                      </p>
                      <div style="background-color:#f5f3ef; border:1px solid #e8e2d8; border-radius:12px; padding:22px; text-align:center; margin-bottom:28px;">
                        <span style="font-size:32px; font-weight:700; letter-spacing:10px; color:#142C57; font-family: 'Courier New', monospace;">${code}</span>
                      </div>
                      <p style="margin:0; color:#999999; font-size:12px; line-height:1.6;">
                        If you did not request this, please contact HR/Administration.
                      </p>
                    </td>
                  </tr>
                  <tr>
                    <td style="padding:20px 32px; border-top:1px solid #f0ede7;">
                      <p style="margin:0; color:#b3b3b3; font-size:11px; text-align:center;">
                        © ${new Date().getFullYear()} R06 Aerotech · This is an automated message, please don't reply.
                      </p>
                    </td>
                  </tr>
                </table>
              </td>
            </tr>
          </table>
        </div>
      `,
    });

    return res.status(200).json({ message: "OTP sent to your registered email.", channel: "email" });
  } catch (error) {
    console.error("SEND ETHICS OTP ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teacher-ethics/verify-otp
// Body: { userId, code }
export const verifyEthicsOtp = async (req, res) => {
  try {
    const { userId, code } = req.body;
    if (!userId) return res.status(400).json({ message: "userId is required" });
    if (!code || !/^\d{6}$/.test(code)) return res.status(400).json({ message: "Enter the 6-digit code" });

    const teacher = await resolveTeacher(userId, req);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await getEthicsDocument();
    if (!doc) return res.status(404).json({ message: "Code of Ethics document not configured" });

    const record = await TeacherEthicsAcceptance.findOne({ teacherId: teacher._id });
    if (!record || !record.otpCodeHash || !record.otpExpiresAt) {
      return res.status(400).json({ message: "No OTP was requested. Please request a new code." });
    }

    if (record.otpExpiresAt < new Date()) {
      return res.status(410).json({ message: "This code has expired. Please request a new one." });
    }

    if (record.otpAttempts >= OTP_MAX_ATTEMPTS) {
      return res.status(429).json({ message: "Too many incorrect attempts. Please request a new code." });
    }

    if (hashOtp(code) !== record.otpCodeHash) {
      record.otpAttempts += 1;
      await record.save();
      return res.status(400).json({ message: "That code didn't match. Please try again." });
    }

    // Correct — mark OTP as verified for this version, clear the code itself.
    record.otpVerifiedForVersion = doc.currentVersion;
    record.otpCodeHash = null;
    record.otpExpiresAt = null;
    record.otpAttempts = 0;
    await record.save();

    return res.status(200).json({ message: "OTP verified.", verified: true });
  } catch (error) {
    console.error("VERIFY ETHICS OTP ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/teacher-ethics/accept
// Body: { userId }
// Final step — requires OTP to have been verified for the current version.
export const acceptEthics = async (req, res) => {
  try {
    const { userId } = req.body;
    if (!userId) return res.status(400).json({ message: "userId is required" });

    const teacher = await resolveTeacher(userId, req);
    if (!teacher) return res.status(404).json({ message: "Teacher not found" });

    const doc = await getEthicsDocument();
    if (!doc) return res.status(404).json({ message: "Code of Ethics document not configured" });

    const record = await TeacherEthicsAcceptance.findOne({ teacherId: teacher._id });
    if (!record) return res.status(404).json({ message: "Acceptance record not found" });

    if (record.otpVerifiedForVersion !== doc.currentVersion) {
      return res.status(403).json({ message: "OTP verification required before accepting." });
    }

    const now = new Date();
    record.accepted = true;
    record.acceptedAt = now;
    record.acceptedVersion = doc.currentVersion;
    record.otpVerifiedForVersion = null;
    record.history.push({
      documentVersion: doc.currentVersion,
      acceptedAt: now,
      ip: req.ip || null,
    });
    await record.save();

    return res.status(200).json({ message: "Code of Ethics accepted.", accepted: true, acceptedVersion: doc.currentVersion });
  } catch (error) {
    console.error("ACCEPT ETHICS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};