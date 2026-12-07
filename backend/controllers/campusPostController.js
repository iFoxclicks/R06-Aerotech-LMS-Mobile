import fs from "fs";
import path from "path";
import mongoose from "mongoose";
import CampusPost from "../models/campusPostModel.js";
import Student from "../models/studentModel.js";
import Teacher from "../models/teacherModel.js";
import Director from "../models/directorModel.js";
import User from "../models/userModel.js";
import { notifyUsers } from "../utils/studentNotify.js";

const TYPES = ["Newsletter", "Interview", "Placement Drive", "Announcement"];
const CHOICES = ["Interested", "Not Interested"];
const isId = (v) => mongoose.Types.ObjectId.isValid(String(v));

/* ------------------------------------------------------------------ */
/*  who is asking, and which colleges can they see                     */
/* ------------------------------------------------------------------ */
async function getContext(req) {
  const { userId, role } = req.authUser;
  const ctx = { userId: String(userId), role, collegeIds: null, student: null }; // null = every college (master)
  if (role === "director") {
    const docs = await Director.find({ userId }).select("collegeIds");
    ctx.collegeIds = [...new Set(docs.flatMap((d) => d.collegeIds.map(String)))];
  } else if (role === "teacher") {
    const docs = await Teacher.find({ userId }).select("collegeId");
    ctx.collegeIds = [...new Set(docs.map((t) => String(t.collegeId)).filter(Boolean))];
  } else if (role === "student") {
    ctx.student = await Student.findOne({ userId }).select("collegeId roll userId status").populate("userId", "name");
    ctx.collegeIds = ctx.student?.collegeId ? [String(ctx.student.collegeId)] : [];
  }
  return ctx;
}

// posts a person is allowed to see
function visibilityFilter(ctx) {
  if (ctx.collegeIds === null) return {};
  return { $or: [{ collegeIds: { $size: 0 } }, { collegeIds: { $in: ctx.collegeIds } }] };
}

function canSee(post, ctx) {
  if (ctx.collegeIds === null || !post.collegeIds.length) return true;
  return post.collegeIds.some((c) => ctx.collegeIds.includes(String(c)));
}

// master: everything. director: only posts that stay inside their own colleges
function canManage(post, ctx) {
  if (ctx.role === "master") return true;
  if (ctx.role !== "director") return false;
  return post.collegeIds.length > 0 && post.collegeIds.every((c) => ctx.collegeIds.includes(String(c)));
}

function isClosed(post) {
  if (!post.deadline) return false;
  const end = new Date(post.deadline);
  end.setUTCHours(23, 59, 59, 999);
  return Date.now() > end.getTime();
}

function shape(post, ctx) {
  const interested = post.responses.filter((r) => r.choice === "Interested").length;
  const notInterested = post.responses.filter((r) => r.choice === "Not Interested").length;
  const mine = ctx.role === "student" ? post.responses.find((r) => String(r.userId) === ctx.userId) : null;
  return {
    _id: post._id,
    type: post.type,
    title: post.title,
    summary: post.summary,
    body: post.body,
    coverUrl: post.coverUrl,
    attachmentUrl: post.attachmentUrl,
    attachmentName: post.attachmentName,
    company: post.company,
    roleTitle: post.roleTitle,
    ctc: post.ctc,
    location: post.location,
    eligibility: post.eligibility,
    eventDate: post.eventDate,
    deadline: post.deadline,
    link: post.link,
    personName: post.personName,
    personDesignation: post.personDesignation,
    allowVoting: post.allowVoting,
    pinned: post.pinned,
    closed: isClosed(post),
    collegeIds: post.collegeIds,
    createdBy: post.createdBy,
    createdAt: post.createdAt,
    updatedAt: post.updatedAt,
    counts: { interested, notInterested },
    myChoice: mine?.choice || null,
    canManage: canManage(post, ctx),
  };
}

/* ------------------------------------------------------------------ */
/*  input helpers                                                      */
/* ------------------------------------------------------------------ */
const str = (v, max) => String(v ?? "").trim().slice(0, max);
const bool = (v) => v === true || v === "true" || v === "1";
const dateOrNull = (v) => {
  if (!v) return null;
  const d = new Date(v);
  return Number.isNaN(d.getTime()) ? null : d;
};
function parseIds(v) {
  if (!v) return [];
  let arr = v;
  if (typeof v === "string") {
    try { arr = JSON.parse(v); } catch { arr = v.split(","); }
  }
  return [...new Set((Array.isArray(arr) ? arr : [arr]).map(String).filter(isId))];
}
function cleanLink(v) {
  const s = str(v, 500);
  if (!s) return "";
  return /^https?:\/\//i.test(s) ? s : null; // null = invalid
}
function removeFile(url) {
  if (!url || !url.startsWith("/uploads/newsletters/")) return;
  const file = path.join(process.cwd(), "uploads", "newsletters", path.basename(url));
  fs.unlink(file, () => {});
}

// pulls + validates the form fields shared by create and update
function readFields(body) {
  const link = cleanLink(body.link);
  if (link === null) return { error: "The link must start with http:// or https://" };
  return {
    fields: {
      title: str(body.title, 150),
      summary: str(body.summary, 300),
      body: str(body.body, 5000),
      company: str(body.company, 120),
      roleTitle: str(body.roleTitle, 120),
      ctc: str(body.ctc, 60),
      location: str(body.location, 120),
      eligibility: str(body.eligibility, 300),
      eventDate: dateOrNull(body.eventDate),
      deadline: dateOrNull(body.deadline),
      link,
      personName: str(body.personName, 120),
      personDesignation: str(body.personDesignation, 160),
      allowVoting: bool(body.allowVoting),
      pinned: bool(body.pinned),
    },
  };
}

// colleges a manager is allowed to target
function resolveAudience(ctx, requested) {
  if (ctx.role === "master") return { collegeIds: requested }; // [] = all colleges
  const own = ctx.collegeIds || [];
  if (!own.length) return { error: "You are not linked to any college" };
  const picked = requested.length ? requested.filter((c) => own.includes(c)) : own;
  if (!picked.length) return { error: "You can only post to your own colleges" };
  return { collegeIds: picked };
}

/* ------------------------------------------------------------------ */
/*  notifications                                                      */
/* ------------------------------------------------------------------ */
async function notifyAudience({ post, actor }) {
  try {
    const scope = post.collegeIds.length ? { collegeId: { $in: post.collegeIds } } : {};
    const [students, teachers, directors, masters] = await Promise.all([
      Student.find({ ...scope, status: "Active" }).select("userId"),
      Teacher.find(scope).select("userId"),
      Director.find(post.collegeIds.length ? { collegeIds: { $in: post.collegeIds } } : {}).select("userId"),
      User.find({ $or: [{ role: "master" }, { roles: "master" }] }).select("_id"),
    ]);

    const label = {
      "Placement Drive": "placement drive",
      Interview: "alumni interview",
      Newsletter: "newsletter",
      Announcement: "announcement",
    }[post.type];
    const what = post.type === "Placement Drive" && post.company ? `${post.title} (${post.company})` : post.title;
    const tail = post.allowVoting ? " Open Newsletter & Interviews to read the brief and tell us if you are interested." : " Open Newsletter & Interviews to read it.";

    const learners = [...students.map((s) => s.userId), ...teachers.map((t) => t.userId)];
    await notifyUsers({ actingUser: actor, userIds: learners, message: `New ${label}: ${what}.${tail}` });

    // the other managers get a heads-up too (never the person who posted)
    const managers = [...directors.map((d) => d.userId), ...masters.map((m) => m._id)].filter((id) => String(id) !== String(actor._id));
    await notifyUsers({ actingUser: actor, userIds: managers, message: `${actor.name} posted a ${label}: ${what}.` });
  } catch (e) {
    console.error("campus post notify error:", e.message);
  }
}

/* ------------------------------------------------------------------ */
/*  GET /api/campus-posts                                              */
/* ------------------------------------------------------------------ */
export const listCampusPosts = async (req, res) => {
  try {
    const ctx = await getContext(req);
    const filter = { ...visibilityFilter(ctx) };
    if (TYPES.includes(req.query.type)) filter.type = req.query.type;
    const posts = await CampusPost.find(filter).sort({ pinned: -1, createdAt: -1 }).limit(200);
    return res.status(200).json(posts.map((p) => shape(p, ctx)));
  } catch (error) {
    console.error("LIST CAMPUS POSTS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* ------------------------------------------------------------------ */
/*  GET /api/campus-posts/:id/responses   (managers)                   */
/* ------------------------------------------------------------------ */
export const getPostResponses = async (req, res) => {
  try {
    const ctx = await getContext(req);
    const post = await CampusPost.findById(req.params.id);
    if (!post) return res.status(404).json({ message: "Post not found" });
    if (!canManage(post, ctx)) return res.status(403).json({ message: "Not allowed" });
    const list = [...post.responses].sort((a, b) => new Date(b.respondedAt) - new Date(a.respondedAt));
    return res.status(200).json(
      list.map((r) => ({ studentId: r.studentId, name: r.studentName, roll: r.roll, choice: r.choice, respondedAt: r.respondedAt }))
    );
  } catch (error) {
    console.error("GET POST RESPONSES ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* ------------------------------------------------------------------ */
/*  POST /api/campus-posts   (master / director, multipart)            */
/* ------------------------------------------------------------------ */
export const createCampusPost = async (req, res) => {
  try {
    const ctx = await getContext(req);
    const type = req.body.type;
    if (!TYPES.includes(type)) return res.status(400).json({ message: "Choose what you are posting" });

    const { fields, error } = readFields(req.body);
    if (error) return res.status(400).json({ message: error });
    if (!fields.title) return res.status(400).json({ message: "Please add a title" });
    if (!fields.summary) return res.status(400).json({ message: "Please add a short brief" });

    const audience = resolveAudience(ctx, parseIds(req.body.collegeIds));
    if (audience.error) return res.status(403).json({ message: audience.error });

    const actor = await User.findById(ctx.userId);
    const cover = req.files?.cover?.[0];
    const attachment = req.files?.attachment?.[0];

    const post = await CampusPost.create({
      type,
      ...fields,
      coverUrl: cover ? `/uploads/newsletters/${cover.filename}` : "",
      attachmentUrl: attachment ? `/uploads/newsletters/${attachment.filename}` : "",
      attachmentName: attachment ? attachment.originalname : "",
      collegeIds: audience.collegeIds,
      createdBy: { userId: ctx.userId, name: actor?.name || "Admin", role: ctx.role },
    });

    await notifyAudience({ post, actor });
    return res.status(201).json(shape(post, ctx));
  } catch (error) {
    console.error("CREATE CAMPUS POST ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* ------------------------------------------------------------------ */
/*  PATCH /api/campus-posts/:id   (multipart)                          */
/* ------------------------------------------------------------------ */
export const updateCampusPost = async (req, res) => {
  try {
    const ctx = await getContext(req);
    const post = await CampusPost.findById(req.params.id);
    if (!post) return res.status(404).json({ message: "Post not found" });
    if (!canManage(post, ctx)) return res.status(403).json({ message: "You cannot edit this post" });

    const { fields, error } = readFields(req.body);
    if (error) return res.status(400).json({ message: error });
    if (!fields.title) return res.status(400).json({ message: "Please add a title" });
    if (!fields.summary) return res.status(400).json({ message: "Please add a short brief" });
    if (TYPES.includes(req.body.type)) post.type = req.body.type;

    if (req.body.collegeIds !== undefined) {
      const audience = resolveAudience(ctx, parseIds(req.body.collegeIds));
      if (audience.error) return res.status(403).json({ message: audience.error });
      post.collegeIds = audience.collegeIds;
    }

    Object.assign(post, fields);

    const cover = req.files?.cover?.[0];
    const attachment = req.files?.attachment?.[0];
    if (cover || bool(req.body.removeCover)) {
      removeFile(post.coverUrl);
      post.coverUrl = cover ? `/uploads/newsletters/${cover.filename}` : "";
    }
    if (attachment || bool(req.body.removeAttachment)) {
      removeFile(post.attachmentUrl);
      post.attachmentUrl = attachment ? `/uploads/newsletters/${attachment.filename}` : "";
      post.attachmentName = attachment ? attachment.originalname : "";
    }

    await post.save();
    return res.status(200).json(shape(post, ctx));
  } catch (error) {
    console.error("UPDATE CAMPUS POST ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* ------------------------------------------------------------------ */
/*  DELETE /api/campus-posts/:id                                       */
/* ------------------------------------------------------------------ */
export const deleteCampusPost = async (req, res) => {
  try {
    const ctx = await getContext(req);
    const post = await CampusPost.findById(req.params.id);
    if (!post) return res.status(404).json({ message: "Post not found" });
    if (!canManage(post, ctx)) return res.status(403).json({ message: "You cannot delete this post" });
    removeFile(post.coverUrl);
    removeFile(post.attachmentUrl);
    await post.deleteOne();
    return res.status(200).json({ ok: true });
  } catch (error) {
    console.error("DELETE CAMPUS POST ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

/* ------------------------------------------------------------------ */
/*  POST /api/campus-posts/:id/vote   (students)  { choice }           */
/* ------------------------------------------------------------------ */
export const voteOnPost = async (req, res) => {
  try {
    const ctx = await getContext(req);
    const { choice } = req.body;
    if (!CHOICES.includes(choice)) return res.status(400).json({ message: "Choose Interested or Not Interested" });
    if (!ctx.student) return res.status(404).json({ message: "Student profile not found" });
    if (ctx.student.status === "Inactive") return res.status(403).json({ message: "Your account is inactive" });

    const post = await CampusPost.findById(req.params.id);
    if (!post || !canSee(post, ctx)) return res.status(404).json({ message: "Post not found" });
    if (!post.allowVoting) return res.status(409).json({ message: "Responses are not collected for this post" });
    if (isClosed(post)) return res.status(409).json({ message: "Responses are closed for this post" });

    const existing = post.responses.find((r) => String(r.userId) === ctx.userId);
    if (existing) {
      existing.choice = choice;
      existing.respondedAt = new Date();
    } else {
      post.responses.push({
        studentId: ctx.student._id,
        userId: ctx.userId,
        studentName: ctx.student.userId?.name || "Student",
        roll: ctx.student.roll,
        choice,
      });
    }
    await post.save();
    return res.status(200).json(shape(post, ctx));
  } catch (error) {
    console.error("VOTE CAMPUS POST ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};
