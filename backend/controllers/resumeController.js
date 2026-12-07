import Student from "../models/studentModel.js";
import Resume from "../models/resumeModel.js";

function requireUser(req, res) {
  const userId = req.authUser?.userId || req.body.userId || req.query.userId;
  if (!userId) {
    res.status(400).json({ message: "userId is required" });
    return null;
  }
  return userId;
}

function shapeResume(resume) {
  return {
    _id: resume._id,
    studentId: resume.studentId,
    selectedTemplate: resume.selectedTemplate,
    fullName: resume.fullName,
    email: resume.email,
    phone: resume.phone,
    location: resume.location,
    linkedin: resume.linkedin,
    github: resume.github,
    portfolio: resume.portfolio,
    objective: resume.objective,
    education: resume.education,
    skills: resume.skills,
    extraSections: resume.extraSections,
    updatedAt: resume.updatedAt,
  };
}

// Builds sensible defaults the first time a student opens Resume Builder,
// pulled from their existing Student + linked User record.
async function buildDefaultResumeFields(student) {
  const populated = student.populated("userId")
    ? student
    : await student.populate("userId", "name email phone");

  const educationLabel =
    populated.ugCourseName && populated.ugPercentageOrCgpa
      ? `${populated.ugCourseName} — ${populated.ugPercentageOrCgpa}`
      : undefined;

  return {
    fullName: populated.userId?.name || "",
    email: populated.userId?.email || "",
    phone: populated.userId?.phone || "",
    objective: "",
    education: educationLabel ? [{ label: educationLabel }] : [],
    skills: [],
  };
}

// GET /api/students/:studentId/resume
// Returns the student's resume, creating one with sensible defaults on
// first access so the frontend never has to special-case "no resume yet".
export const getStudentResume = async (req, res) => {
  try {
    const { studentId } = req.params;
    const student = await Student.findById(studentId).populate("userId", "name email phone");
    if (!student) return res.status(404).json({ message: "Student not found" });

    let resume = student.resumeId ? await Resume.findById(student.resumeId) : null;

    if (!resume) {
      const defaults = await buildDefaultResumeFields(student);
      resume = await Resume.create({ studentId: student._id, ...defaults });
      student.resumeId = resume._id;
      await student.save();
    }

    return res.status(200).json(shapeResume(resume));
  } catch (error) {
    console.error("GET STUDENT RESUME ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/students/:studentId/resume
// Body: { fullName, email, phone, objective, education, skills, extraSections, userId }
// Partial update — only provided fields are changed.
export const updateStudentResume = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const { studentId } = req.params;
    const student = await Student.findById(studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    let resume = student.resumeId ? await Resume.findById(student.resumeId) : null;
    if (!resume) {
      const defaults = await buildDefaultResumeFields(student);
      resume = await Resume.create({ studentId: student._id, ...defaults });
      student.resumeId = resume._id;
      await student.save();
    }

    const { fullName, email, phone, location, linkedin, github, portfolio, objective, education, skills, extraSections } = req.body;

    if (fullName !== undefined) resume.fullName = fullName.trim();
    if (email !== undefined) resume.email = email.trim().toLowerCase();
    if (phone !== undefined) resume.phone = phone.trim();
    if (location !== undefined) resume.location = location.trim();
    if (linkedin !== undefined) resume.linkedin = linkedin.trim();
    if (github !== undefined) resume.github = github.trim();
    if (portfolio !== undefined) resume.portfolio = portfolio.trim();
    if (objective !== undefined) resume.objective = objective;
    if (education !== undefined) resume.education = education;
    if (skills !== undefined) resume.skills = skills.map((s) => (typeof s === "string" ? { name: s } : s));
    if (extraSections !== undefined) resume.extraSections = extraSections;

    await resume.save();
    return res.status(200).json(shapeResume(resume));
  } catch (error) {
    console.error("UPDATE STUDENT RESUME ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/students/:studentId/resume/template
// Body: { selectedTemplate, userId }
export const updateStudentResumeTemplate = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const { selectedTemplate } = req.body;
    const VALID = [
      "minimal-ats", "classic-professional", "modern-sidebar", "technical-focus",
      "executive", "two-column", "timeline", "header-band", "elegant-centered", "compact-grid",
    ];
    if (!VALID.includes(selectedTemplate)) {
      return res.status(400).json({ message: "Invalid template id" });
    }

    const { studentId } = req.params;
    const student = await Student.findById(studentId);
    if (!student) return res.status(404).json({ message: "Student not found" });

    let resume = student.resumeId ? await Resume.findById(student.resumeId) : null;
    if (!resume) {
      const defaults = await buildDefaultResumeFields(student);
      resume = await Resume.create({ studentId: student._id, ...defaults, selectedTemplate });
      student.resumeId = resume._id;
      await student.save();
    } else {
      resume.selectedTemplate = selectedTemplate;
      await resume.save();
    }

    return res.status(200).json(shapeResume(resume));
  } catch (error) {
    console.error("UPDATE STUDENT RESUME TEMPLATE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};