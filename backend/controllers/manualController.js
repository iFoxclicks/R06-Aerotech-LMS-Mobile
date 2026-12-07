import fs from "fs/promises";
import fsSync from "fs";
import path from "path";
import Manual, { MANUAL_TYPES } from "../models/manualModel.js";
import User from "../models/userModel.js";
import SecurityAlert from "../models/securityAlertModel.js";
import { convertToPdfAndCleanup } from "../utils/convertToPdf.js";

const MANUAL_DIR = path.join(process.cwd(), "uploads", "manuals");
const MANUAL_URL_PREFIX = "/uploads/manuals";
const VIEWER_ROLES = ["student", "teacher", "director", "master"];

/* ---------- helpers ---------- */

async function notifyMasters({ actingUser, message }) {
  const masters = await User.find({ $or: [{ role: "master" }, { roles: "master" }] }).select("_id");
  const notifiedRoles = masters.map((m) => m._id.toString());

  await SecurityAlert.create({
    role: actingUser.role,
    userId: actingUser._id,
    name: actingUser.name,
    message,
    notifiedRoles,
  });
}

async function loadActingUser(userId, res) {
  const user = await User.findById(userId);
  if (!user) {
    res.status(404).json({ message: "Acting user not found" });
    return null;
  }
  return user;
}

async function deleteFileIfExists(fileUrl) {
  if (!fileUrl) return;
  const absPath = path.join(process.cwd(), fileUrl.replace(/^\/+/, ""));
  try {
    await fs.unlink(absPath);
  } catch (err) {
    if (err.code !== "ENOENT") {
      console.error("Failed to delete file:", absPath, err.message);
    }
  }
}

function formatSize(bytes) {
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

// Master-only guard (used inside handlers so we can reuse authUser)
function requireMaster(req, res) {
  if (req.authUser?.role !== "master") {
    res.status(403).json({ message: "Only master admins can manage manuals" });
    return null;
  }
  return req.authUser.userId;
}

/* ---------- LIST (all staff) ---------- */
// GET /api/manuals
export const getManuals = async (req, res) => {
    try {
      if (!VIEWER_ROLES.includes(req.authUser?.role)) {
        return res.status(403).json({ message: "Not authorized" });
      }
  
      const query = Manual.find().sort({ createdAt: -1 });
      if (req.authUser.role === "student") {
        query.select("-userId -updatedBy");
      }
  
      const manuals = await query;
      return res.status(200).json(manuals);
    } catch (error) {
      console.error("GET MANUALS ERROR:", error);
      return res.status(500).json({ message: "Something went wrong", error: error.message });
    }
  };

/* ---------- ADD (master only, multiple files) ---------- */
// POST /api/manuals
// multipart/form-data — field "files" (multiple). Body: types[], names[], descriptions[]
export const addManuals = async (req, res) => {
  try {
    const userId = requireMaster(req, res);
    if (!userId) return;

    if (!req.files || req.files.length === 0) {
      return res.status(400).json({ message: "At least one manual file is required" });
    }

    const types = [].concat(req.body.types || []);
    const names = [].concat(req.body.names || []);
    const descriptions = [].concat(req.body.descriptions || []);

    for (let i = 0; i < req.files.length; i++) {
      if (!MANUAL_TYPES.includes(types[i])) {
        return res.status(400).json({ message: "Each manual must be type PDF, PPT or Document" });
      }
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const docs = [];
    for (let i = 0; i < req.files.length; i++) {
      const file = req.files[i];
      let finalFilename = file.filename;

      // PPT / Document → converted to PDF so they can be viewed inline
      if (types[i] === "PPT" || types[i] === "Document") {
        const pdfAbsPath = await convertToPdfAndCleanup(file.path, MANUAL_DIR);
        finalFilename = path.basename(pdfAbsPath);
      }

      docs.push({
        type: types[i],
        name: (names[i] || file.originalname).trim(),
        description: (descriptions[i] || "").trim(),
        size: formatSize(file.size),
        fileUrl: `${MANUAL_URL_PREFIX}/${finalFilename}`,
        userId,
      });
    }

    const created = await Manual.insertMany(docs);

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} added ${created.length} manual${created.length !== 1 ? "s" : ""}: ${created.map((m) => `"${m.name}"`).join(", ")}.`,
    });

    return res.status(201).json(created);
  } catch (error) {
    console.error("ADD MANUALS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* ---------- EDIT (master only) ---------- */
// PATCH /api/manuals/:manualId
// Body (json) OR multipart with optional "file": { name?, description?, type? }
export const updateManual = async (req, res) => {
  try {
    const userId = requireMaster(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const manual = await Manual.findById(req.params.manualId);
    if (!manual) return res.status(404).json({ message: "Manual not found" });

    const { name, description, type } = req.body;
    const oldName = manual.name;
    const changes = [];

    if (name !== undefined) {
      if (!name.trim()) return res.status(400).json({ message: "Manual name cannot be empty" });
      if (name.trim() !== manual.name) {
        manual.name = name.trim();
        changes.push("name");
      }
    }
    if (description !== undefined && description.trim() !== manual.description) {
      manual.description = description.trim();
      changes.push("description");
    }

    // Optional file replacement
    if (req.file) {
      const newType = type || manual.type;
      if (!MANUAL_TYPES.includes(newType)) {
        return res.status(400).json({ message: "Manual must be type PDF, PPT or Document" });
      }

      let finalFilename = req.file.filename;
      if (newType === "PPT" || newType === "Document") {
        const pdfAbsPath = await convertToPdfAndCleanup(req.file.path, MANUAL_DIR);
        finalFilename = path.basename(pdfAbsPath);
      }

      const oldFileUrl = manual.fileUrl;
      manual.type = newType;
      manual.fileUrl = `${MANUAL_URL_PREFIX}/${finalFilename}`;
      manual.size = formatSize(req.file.size);
      changes.push("file");

      await deleteFileIfExists(oldFileUrl);
    } else if (type !== undefined && type !== manual.type) {
      return res.status(400).json({ message: "Upload a new file to change the manual type" });
    }

    if (changes.length === 0) {
      return res.status(200).json(manual); // nothing to do
    }

    manual.updatedBy = userId;
    await manual.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated manual "${oldName}" (${changes.join(", ")}).`,
    });

    return res.status(200).json(manual);
  } catch (error) {
    console.error("UPDATE MANUAL ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* ---------- DELETE (master only) ---------- */
// DELETE /api/manuals/:manualId
export const deleteManual = async (req, res) => {
  try {
    const userId = requireMaster(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const manual = await Manual.findByIdAndDelete(req.params.manualId);
    if (!manual) return res.status(404).json({ message: "Manual not found" });

    await deleteFileIfExists(manual.fileUrl);

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} deleted manual ${manual.type} "${manual.name}".`,
    });

    return res.status(200).json({ message: "Manual deleted", _id: manual._id });
  } catch (error) {
    console.error("DELETE MANUAL ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* ---------- STREAM (all staff) ---------- */
// GET /api/manuals/:manualId/stream
export const streamManual = async (req, res) => {
    try {
      const role = req.authUser?.role;
      if (!VIEWER_ROLES.includes(role)) {
        return res.status(403).json({ message: "Not authorized" });
      }
  
      const manual = await Manual.findById(req.params.manualId);
      if (!manual) return res.status(404).json({ message: "Manual not found" });
  
      const absPath = path.join(process.cwd(), manual.fileUrl.replace(/^\/+/, ""));
      if (!fsSync.existsSync(absPath)) {
        return res.status(404).json({ message: "File missing on server" });
      }
  
      if (role === "student") {
        // No filename in the header, so "Save as" has nothing to suggest.
        res.setHeader("Content-Disposition", "inline");
        res.setHeader("Cache-Control", "no-store, no-cache, must-revalidate, private");
        res.setHeader("Pragma", "no-cache");
        res.setHeader("X-Content-Type-Options", "nosniff");
      } else {
        res.setHeader("Content-Disposition", `inline; filename="${manual.name}"`);
      }
  
      return res.sendFile(absPath);
    } catch (error) {
      console.error("STREAM MANUAL ERROR:", error);
      return res.status(500).json({ message: "Something went wrong", error: error.message });
    }
  };