import mongoose from "mongoose";

const versionSchema = new mongoose.Schema(
  {
    versionNumber: { type: Number, required: true },
    fileUrl: { type: String, required: true },
    fileName: { type: String, required: true },
    fileType: { type: String }, // pdf, pptx, docx
    uploadedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User" },
    changeNote: { type: String, trim: true },
    createdAt: { type: Date, default: Date.now },
  },
  { _id: false }
);

const hrDocumentSchema = new mongoose.Schema(
  {
    title: { type: String, required: true, trim: true },
    description: { type: String, trim: true },

    category: {
      type: String,
      required: true,
      enum: [
        "policy",            // Leave Policy, Code of Ethics
        "induction",         // Employee Induction presentation
        "job_description",   // JD for a role
        "conduct_manual",    // Student Grooming Manual, teacher conduct manual
        "reference",         // catch-all
      ],
    },

    audience: {
      type: [String],
      required: true,
      enum: ["teacher", "student", "director", "master", "all"],
    },

    // For job_description docs, tag which role/subject it's for
    roleTag: { type: String, trim: true }, // e.g. "B.Sc Aviation Lecturer"

    // For job_description docs: the role (JobRole) this JD is filed under
    jobRole: { type: mongoose.Schema.Types.ObjectId, ref: "JobRole", default: null },

    currentVersion: { type: Number, default: 1 },
    versions: [versionSchema], // full history, newest last

    tags: [{ type: String, trim: true }],

    isActive: { type: Boolean, default: true },
    createdBy: { type: mongoose.Schema.Types.ObjectId, ref: "User" },
  },
  { timestamps: true }
);

hrDocumentSchema.index({ category: 1, audience: 1 });
hrDocumentSchema.index({ jobRole: 1 });

export default mongoose.model("HRDocument", hrDocumentSchema);