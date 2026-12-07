// controllers/assessmentOverrideController.js
import AssessmentOverride from "../models/assessmentOverrideModel.js";
import Assessment from "../models/assessmentModel.js";

function requireUser(req, res) {
  const userId = req.authUser?.userId || req.body.userId || req.query.userId;
  if (!userId) { res.status(400).json({ message: "userId is required" }); return null; }
  return userId;
}

// POST /api/assessments/:assessmentId/overrides
// Body: { collegeId?, departmentId?, batchId?, questionType?, passPercentage?,
//         marksPerQuestion?, questionCount?, timeLimitMinutes?, maxAttempts?, label?, userId }
export const createOverride = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const assessment = await Assessment.findById(req.params.assessmentId);
    if (!assessment) return res.status(404).json({ message: "Assessment not found" });

    const { collegeId, departmentId, batchId, courseId, batchLabel } = req.body;
if (!collegeId && !departmentId && !batchId && !courseId) {
  return res.status(400).json({ message: "At least one scope field is required" });
}

const override = await AssessmentOverride.create({
  assessmentId: assessment._id,
  collegeId: collegeId || null,
  departmentId: departmentId || null,
  batchId: batchId || null,
  courseId: courseId || null,
  batchLabel: batchLabel || null,
  questionType: req.body.questionType ?? null,
  passPercentage: req.body.passPercentage ?? null,
  passMarks: req.body.passMarks ?? null,
  marksPerQuestion: req.body.marksPerQuestion ?? null,
  questionCount: req.body.questionCount ?? null,
  marksBreakdown: Array.isArray(req.body.marksBreakdown) ? req.body.marksBreakdown : [],
  timeLimitMinutes: req.body.timeLimitMinutes ?? null,
  maxAttempts: req.body.maxAttempts ?? null,
  label: req.body.label?.trim(),
  userId,
});

    return res.status(201).json(override);
  } catch (error) {
    console.error("CREATE OVERRIDE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/assessments/:assessmentId/overrides
export const getOverrides = async (req, res) => {
  try {
    const overrides = await AssessmentOverride.find({ assessmentId: req.params.assessmentId }).sort({ createdAt: -1 });
    return res.status(200).json(overrides);
  } catch (error) {
    console.error("GET OVERRIDES ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/assessments/:assessmentId/overrides/:overrideId
export const updateOverride = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const override = await AssessmentOverride.findOne({
      _id: req.params.overrideId,
      assessmentId: req.params.assessmentId,
    });
    if (!override) return res.status(404).json({ message: "Override not found" });

    const fields = [
      "collegeId", "departmentId", "batchId", "courseId", "batchLabel",
      "questionType", "passPercentage", "passMarks", "marksPerQuestion",
      "questionCount", "timeLimitMinutes", "maxAttempts",
    ];
    for (const f of fields) {
      if (req.body[f] !== undefined) override[f] = req.body[f] === "" ? null : req.body[f];
    }
    if (req.body.marksBreakdown !== undefined) {
      override.marksBreakdown = Array.isArray(req.body.marksBreakdown) ? req.body.marksBreakdown : [];
    }
    if (req.body.label !== undefined) override.label = req.body.label?.trim() || null;

    if (!override.collegeId && !override.departmentId && !override.batchId && !override.courseId) {
      return res.status(400).json({ message: "At least one scope field is required" });
    }

    await override.save();
    return res.status(200).json(override);
  } catch (error) {
    console.error("UPDATE OVERRIDE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/assessments/:assessmentId/overrides/:overrideId
export const deleteOverride = async (req, res) => {
  try {
    const override = await AssessmentOverride.findByIdAndDelete(req.params.overrideId);
    if (!override) return res.status(404).json({ message: "Override not found" });
    return res.status(200).json({ message: "Override deleted" });
  } catch (error) {
    console.error("DELETE OVERRIDE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};