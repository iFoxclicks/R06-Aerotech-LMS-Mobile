// utils/resolveAssessmentConfig.js
import AssessmentOverride from "../models/assessmentOverrideModel.js";

// Precedence: college+batch+dept > batch+dept > dept-only > base assessment
export async function resolveAssessmentConfig(assessment, { collegeId, departmentId, batchId }) {
  const candidates = await AssessmentOverride.find({
    assessmentId: assessment._id,
    $or: [
      { collegeId, departmentId, batchId },
      { collegeId: null, departmentId, batchId },
      { collegeId: null, departmentId, batchId: null },
    ],
  });

  // Rank by specificity: more non-null scope fields = higher priority
  function specificity(o) {
    return (o.collegeId ? 4 : 0) + (o.batchId ? 2 : 0) + (o.departmentId ? 1 : 0);
  }
  const best = candidates.sort((a, b) => specificity(b) - specificity(a))[0];

  return {
    questionType: best?.questionType ?? null, // null = use each question's own stored type
    passPercentage: best?.passPercentage ?? assessment.passPercentage,
    marksPerQuestion: best?.marksPerQuestion ?? null,
    questionCount: best?.questionCount ?? assessment.questions.length,
    timeLimitMinutes: best?.timeLimitMinutes ?? assessment.timeLimitMinutes,
    maxAttempts: best?.maxAttempts ?? assessment.maxAttempts,
  };
}