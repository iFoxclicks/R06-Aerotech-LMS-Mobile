import Student from "../models/studentModel.js";
import User from "../models/userModel.js";
import { notifyUser } from "./notify.js";
import { notifyMastersInApp } from "./attendanceAlerts.js";

// Bell + push notifications for assessments and assignments.
// Goes to every master (except the person who acted) AND to the student concerned.
// Fire-and-forget: never throws, so it can't break the action that triggered it.

const same = (a, b) => a != null && b != null && String(a) === String(b);

async function studentInfo(studentId) {
  const s = await Student.findById(studentId).select("userId roll");
  if (!s) return null;
  const u = await User.findById(s.userId).select("name");
  return { userId: s.userId, roll: s.roll, name: u?.name || "A student" };
}

async function send({ kind, studentId, actingUserId, master, student }) {
  try {
    const info = await studentInfo(studentId);
    if (!info) return;
    const type = `${kind}_update`;
    const who = `${info.name} (Roll ${info.roll})`;
    if (master) {
      await notifyMastersInApp(
        { type, title: master.title, message: master.message(who), refType: kind, refId: studentId },
        { exceptUserId: actingUserId }
      );
    }
    if (student && !same(info.userId, actingUserId)) {
      await notifyUser(info.userId, { type, title: student.title, message: student.message, refType: kind, refId: studentId });
    }
  } catch (err) {
    console.error("LEARNING NOTIFY FAILED:", err.message);
  }
}

// stage: "submitted" (student finished the attempt) | "reviewed" (marks approved / teacher reviewed)
export function notifyAttemptEvent({ studentId, attempt, isFinal, stage, actingUserId }) {
  const label = isFinal ? "final assessment" : "unit assessment";
  const n = attempt?.attemptNumber;
  const pending = attempt?.status === "PendingApproval";
  const score = attempt?.scorePercentage;
  const verdict = attempt?.passed ? "PASSED" : "NOT PASSED";
  if (stage === "submitted") {
    return send({
      kind: "assessment", studentId, actingUserId,
      master: {
        title: "Assessment submitted",
        message: (who) => `${who} submitted ${label} attempt #${n} — ${pending ? "awaiting teacher review." : `scored ${score}%, ${verdict}.`}`,
      },
      student: {
        title: pending ? "Assessment submitted" : "Assessment result",
        message: pending
          ? `Your ${label} attempt #${n} was submitted and is awaiting your teacher's review.`
          : `Your ${label} attempt #${n}: ${score}% — ${verdict}.`,
      },
    });
  }
  return send({
    kind: "assessment", studentId, actingUserId,
    master: {
      title: "Assessment reviewed",
      message: (who) => `${who}: ${label} attempt #${n} was reviewed — ${score}%, ${verdict}.`,
    },
    student: {
      title: "Assessment result",
      message: `Your ${label} attempt #${n} has been reviewed: ${score}% — ${verdict}.`,
    },
  });
}

// stage: "submitted" | "Approved" | "Rejected" | "Correction Requested"
export function notifyAssignmentEvent({ studentId, subjectName, stage, remarks, actingUserId }) {
  const subj = subjectName ? ` for ${subjectName}` : "";
  if (stage === "submitted") {
    return send({
      kind: "assignment", studentId, actingUserId,
      master: { title: "Assignment submitted", message: (who) => `${who} submitted the assignment${subj}. Awaiting review.` },
      student: { title: "Assignment submitted", message: `Your assignment${subj} was submitted and is awaiting review.` },
    });
  }
  const verb = stage === "Approved" ? "approved" : stage === "Rejected" ? "rejected" : "sent back for correction";
  const note = remarks ? ` Remarks: ${remarks}` : "";
  return send({
    kind: "assignment", studentId, actingUserId,
    master: { title: `Assignment ${verb}`, message: (who) => `${who}: assignment${subj} was ${verb}.${note}` },
    student: { title: `Assignment ${verb}`, message: `Your assignment${subj} was ${verb}.${note}` },
  });
}

// Masters only — students aren't told when a unit assessment goes live.
export async function notifyAssessmentPublished({ title, type, actingUserId }) {
  try {
    await notifyMastersInApp(
      { type: "assessment_update", title: "Assessment published", message: `${type || ""} assessment "${title}" was published.`.trim(), refType: "assessment", refId: null },
      { exceptUserId: actingUserId }
    );
  } catch (err) {
    console.error("ASSESSMENT PUBLISH NOTIFY FAILED:", err.message);
  }
}
