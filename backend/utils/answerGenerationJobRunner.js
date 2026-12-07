// utils/answerGenerationJobRunner.js
//
// In-process job runner for "Generate Q&A from materials". No external
// queue/broker — a job document (AnswerGenerationJob) is the source of
// truth for status, and processing happens via setImmediate on the same
// Node process that received the enqueue request. This keeps the HTTP
// request itself fast (just creates the job doc and returns its id);
// the actual OCR+matching work — which can take tens of seconds for a
// unit with many PDF pages — runs after the response has already gone
// out, and the frontend polls the job doc for progress/results.
//
// Concurrency note: this is intentionally simple — one job runs to
// completion before its own work is done, but nothing here prevents two
// different jobs (different assessments, or a teacher double-clicking)
// from running concurrently in the same process. Given OCR is CPU-bound
// via a native binding, tesseract.js's worker pool already serializes
// actual OCR calls reasonably well for the traffic this is designed for
// (occasional, teacher-initiated). If this becomes a bottleneck under
// real load, swap this file's runJob() call site for a BullMQ producer
// without touching the job schema or the controller's request/response
// shape.

import Assessment from "../models/assessmentModel.js";
import Course from "../models/courseModel.js";
import AnswerGenerationJob from "../models/answerGenerationJobModel.js";
import { generateAnswersFromMaterials } from "./generateAnswersFromMaterials.js";

const ANSWERABLE_TYPES = ["Written", "OpenBook"];

function findUnitInCourse(course, unitId) {
  for (const year of course.years) {
    for (const semester of year.semesters) {
      for (const subject of semester.subjects) {
        const unit = subject.units.id(unitId);
        if (unit) return unit;
      }
    }
  }
  return null;
}

function findSubjectUnitsInCourse(course, subjectId) {
  for (const year of course.years) {
    for (const semester of year.semesters) {
      const subject = semester.subjects.id(subjectId);
      if (subject) return subject.units || [];
    }
  }
  return [];
}

// Kicks off processing without blocking the caller. Call this right
// after creating the job doc; do not await it from the request handler.
export function enqueueAnswerGenerationJob(jobId) {
  setImmediate(() => {
    runJob(jobId).catch((err) => {
      // runJob already writes Failed status internally on any caught
      // error; this catch is a last-resort net for anything that slips
      // past that (e.g. the DB write itself failing).
      console.error(`ANSWER GENERATION JOB ${jobId} — unrecoverable error:`, err);
    });
  });
}

async function runJob(jobId) {
  const job = await AnswerGenerationJob.findById(jobId);
  if (!job) {
    console.error(`ANSWER GENERATION JOB ${jobId} — job document not found, cannot run.`);
    return;
  }

  job.status = "Running";
  job.startedAt = new Date();
  await job.save();

  try {
    const assessment = await Assessment.findById(job.assessmentId);
    if (!assessment) throw new Error("Assessment not found");

    const course = await Course.findById(assessment.courseId);
    if (!course) throw new Error("Course not found for this assessment");

    let materials = [];
    if (assessment.type === "Unit") {
      const unit = findUnitInCourse(course, assessment.unitId);
      if (!unit) throw new Error("Unit not found for this assessment");
      materials = unit.materials || [];
    } else {
      const units = findSubjectUnitsInCourse(course, assessment.subjectId);
      materials = units.flatMap((u) => u.materials || []);
    }

    let targetQuestions = assessment.questions.filter((q) => ANSWERABLE_TYPES.includes(q.type));
    if (job.questionIds?.length > 0) {
      const idSet = new Set(job.questionIds.map(String));
      targetQuestions = targetQuestions.filter((q) => idSet.has(String(q._id)));
    }

    job.progress.total = targetQuestions.length;
    await job.save();

    if (targetQuestions.length === 0) {
      job.status = "Completed";
      job.results = { results: [] };
      job.warnings = ["No Written/OpenBook questions to generate answers for."];
      job.finishedAt = new Date();
      await job.save();
      return;
    }

    // generateAnswersFromMaterials processes the whole batch internally
    // (it caches material extraction once and reuses it per-question,
    // which is the expensive part). We don't have granular per-question
    // progress callbacks from it today, so progress is reported as
    // 0 -> total in one jump at completion rather than incrementally.
    // Good enough for a polling UI showing a spinner + "N questions
    // queued"; can be refined later by threading a progress callback
    // through generateAnswersFromMaterials if finer-grained percentage
    // is wanted.
    const { results, warnings } = await generateAnswersFromMaterials(
      targetQuestions.map((q) => ({ _id: q._id, prompt: q.prompt, marks: q.marks })),
      materials
    );

    job.progress.completed = targetQuestions.length;
    job.status = "Completed";
    job.results = { results };
    job.warnings = warnings;
    job.finishedAt = new Date();
    await job.save();
  } catch (err) {
    console.error(`ANSWER GENERATION JOB ${jobId} — failed:`, err);
    job.status = "Failed";
    job.errorMessage = err.message;
    job.finishedAt = new Date();
    await job.save();
  }
}