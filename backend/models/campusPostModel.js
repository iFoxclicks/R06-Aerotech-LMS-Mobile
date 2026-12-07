import mongoose from "mongoose";

// A student's answer to a post ("Interested" / "Not Interested")
const responseSchema = new mongoose.Schema(
  {
    studentId: { type: mongoose.Schema.Types.ObjectId, ref: "Student", required: true },
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
    studentName: { type: String, trim: true },
    roll: { type: String, trim: true },
    choice: { type: String, enum: ["Interested", "Not Interested"], required: true },
    respondedAt: { type: Date, default: Date.now },
  },
  { _id: false }
);

// Newsletter / alumni interview / placement drive / announcement, posted by a master or director
const campusPostSchema = new mongoose.Schema(
  {
    type: { type: String, enum: ["Newsletter", "Interview", "Placement Drive", "Announcement"], required: true, index: true },
    title: { type: String, required: true, trim: true, maxlength: 150 },
    summary: { type: String, required: true, trim: true, maxlength: 300 }, // the short "brief"
    body: { type: String, trim: true, maxlength: 5000, default: "" },

    coverUrl: { type: String, default: "" },
    attachmentUrl: { type: String, default: "" },
    attachmentName: { type: String, default: "" },

    // type specific, all optional
    company: { type: String, trim: true, default: "" },
    roleTitle: { type: String, trim: true, default: "" },
    ctc: { type: String, trim: true, default: "" },
    location: { type: String, trim: true, default: "" },
    eligibility: { type: String, trim: true, default: "" },
    eventDate: { type: Date, default: null },
    deadline: { type: Date, default: null },
    link: { type: String, trim: true, default: "" },
    personName: { type: String, trim: true, default: "" },
    personDesignation: { type: String, trim: true, default: "" },

    allowVoting: { type: Boolean, default: false },
    pinned: { type: Boolean, default: false },

    // empty = every college (only a master can do that)
    collegeIds: [{ type: mongoose.Schema.Types.ObjectId, ref: "College" }],

    createdBy: {
      userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
      name: { type: String, trim: true },
      role: { type: String, trim: true },
    },

    responses: [responseSchema],
  },
  { timestamps: true }
);

campusPostSchema.index({ pinned: -1, createdAt: -1 });

const CampusPost = mongoose.model("CampusPost", campusPostSchema);
export default CampusPost;
