import Teacher from "../models/teacherModel.js";
import HRDocument from "../models/hrDocumentModel.js";
import TeacherEthicsAcceptance from "../models/teacherEthicsAcceptanceModel.js";

// Use this to hard-block API calls server-side (defense in depth) beyond
// just the frontend redirect. Apply it selectively — e.g. don't apply it
// to the ethics routes themselves, login, or logout. Simplest usage is
// actually just relying on the frontend gate + this only on sensitive
// write routes if you want backend-level enforcement too.
export async function requireEthicsAcceptance(req, res, next) {
  try {
    const userId = req.authUser?.userId;
    if (!userId || req.authUser?.role !== "teacher") return next(); // only gates teachers

    const teacherDocs = await Teacher.find({ userId }).select("_id");
    if (!teacherDocs.length) return next(); // let downstream handlers 404 properly

    const doc = await HRDocument.findOne({
      category: "policy",
      roleTag: "code_of_ethics",
      isActive: true,
    }).sort({ updatedAt: -1 });

    if (!doc) return next(); // no document configured, don't block

    // The Code of Ethics is accepted by the PERSON: a master who teaches in two colleges accepts it once.
    const record = await TeacherEthicsAcceptance.findOne({
      teacherId: { $in: teacherDocs.map((t) => t._id) },
      accepted: true,
      acceptedVersion: doc.currentVersion,
    });

    const isAccepted = Boolean(record);

    if (!isAccepted) {
      return res.status(423).json({
        message: "You must accept the Code of Ethics before continuing.",
        code: "ETHICS_ACCEPTANCE_REQUIRED",
      });
    }

    return next();
  } catch (error) {
    console.error("REQUIRE ETHICS ACCEPTANCE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
}