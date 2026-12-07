import mongoose from "mongoose";

/*
  One Resume doc per student. Student.resumeId points here (see studentModel
  patch). Kept separate from Student so resume content (which can grow —
  projects, multiple skill groups, etc.) doesn't bloat the core student doc.
*/

const resumeSkillSchema = new mongoose.Schema(
  { name: { type: String, trim: true, required: true } },
  { _id: false }
);

const resumeEducationEntrySchema = new mongoose.Schema(
  {
    label: { type: String, trim: true }, // e.g. "B.Sc Computer Science — Semester 3, CGPA 8.6"
    institution: { type: String, trim: true },
    startYear: { type: Number },
    endYear: { type: Number },
  },
  { _id: false }
);

const resumeSchema = new mongoose.Schema(
  {
    studentId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: "Student",
      required: true,
      unique: true,
    },

    // ---- Selected layout ----
    selectedTemplate: {
      type: String,
      enum: [
        "minimal-ats", "classic-professional", "modern-sidebar", "technical-focus",
        "executive", "two-column", "timeline", "header-band", "elegant-centered", "compact-grid",
      ],
      default: "minimal-ats",
    },

    // ---- Editable resume fields (independent of live Student record,
    //      so the student can tweak wording without touching their
    //      actual profile/academic data) ----
    fullName: { type: String, trim: true },
    email: { type: String, trim: true, lowercase: true },
    phone: { type: String, trim: true },
    location: { type: String, trim: true },
    linkedin: { type: String, trim: true },
    github: { type: String, trim: true },
    portfolio: { type: String, trim: true },
    objective: { type: String, trim: true },

    education: { type: [resumeEducationEntrySchema], default: [] },
    skills: { type: [resumeSkillSchema], default: [] },

    // Free-form extra sections, kept generic so the frontend can extend
    // without another migration (e.g. projects, certifications later).
    extraSections: {
      type: [
        new mongoose.Schema(
          {
            type: { type: String, trim: true, default: "custom" }, // experience | projects | certifications | achievements | languages | custom
            title: { type: String, trim: true },
            items: {
              type: [
                new mongoose.Schema(
                  {
                    heading: { type: String, trim: true },     // role / project name / certificate
                    subheading: { type: String, trim: true },  // company / tech stack / issuer
                    period: { type: String, trim: true },      // "Jun 2025 – Aug 2025"
                    description: { type: String, trim: true },
                  },
                  { _id: false }
                ),
              ],
              default: [],
            },
          },
          { _id: false }
        ),
      ],
      default: [],
    },
  },
  { timestamps: true }
);

const Resume = mongoose.model("Resume", resumeSchema);

export default Resume;