import College from "../models/collegeModel.js";
import Student from "../models/studentModel.js";

/* ------------------------------------------------------------------ */
/*  GET /api/master-dashboard/pending-fees   (master only)             */
/*  Query: ?collegeId=&search=                                         */
/*                                                                     */
/*  Active students who still owe fees, largest balance first.         */
/*  Same maths as the web revenue report:                              */
/*    due = billed fee items - confirmed receipts (receipts that are   */
/*    "Pending Review" or "Rejected" are not counted as paid).         */
/* ------------------------------------------------------------------ */

const idStr = (v) => (v ? String(v) : "");
const NOT_PAID = new Set(["Pending Review", "Rejected"]);
const escapeRegex = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

export const getPendingFees = async (req, res) => {
  try {
    const filter = { status: "Active" };
    const collegeId = String(req.query.collegeId || "");
    if (/^[0-9a-fA-F]{24}$/.test(collegeId)) filter.collegeId = collegeId;

    const colleges = await College.find().select("name branches").lean();
    const collegeName = new Map(colleges.map((c) => [idStr(c._id), c.name]));
    const batchName = new Map();
    for (const c of colleges)
      for (const b of c.branches || [])
        for (const d of b.departments || [])
          for (const bt of d.batches || []) batchName.set(idStr(bt._id), bt.name);

    const students = await Student.find(filter)
      .select("userId collegeId batchId roll currentYearNumber guardianPhone fees")
      .populate("userId", "name phone email")
      .lean();

    const search = String(req.query.search || "").trim().toLowerCase();
    const rows = [];
    let billedAll = 0, paidAll = 0, dueAll = 0, pendingReviewAll = 0;

    for (const s of students) {
      let billed = 0, paid = 0, review = 0;
      const breakdown = [];
      for (const sem of s.fees || []) {
        for (const it of sem.items || []) {
          const amount = Number(it.amount) || 0;
          let itemPaid = 0;
          for (const rc of it.receipts || []) {
            const a = Number(rc.amount) || 0;
            if (rc.status === "Pending Review") review += a;
            if (!NOT_PAID.has(rc.status)) itemPaid += a;
          }
          billed += amount;
          paid += itemPaid;
          const itemDue = Math.max(amount - itemPaid, 0);
          if (itemDue > 0) breakdown.push({ semester: sem.semesterNumber, feeType: it.feeType || "Fee", amount, paid: itemPaid, due: itemDue });
        }
      }
      const due = Math.max(billed - paid, 0);
      billedAll += billed;
      paidAll += paid;
      if (due <= 0) continue;

      const name = s.userId?.name || "Student";
      if (search && !`${name} ${s.roll || ""}`.toLowerCase().includes(search)) continue;

      dueAll += due;
      pendingReviewAll += review;
      rows.push({
        id: idStr(s._id),
        name,
        roll: s.roll || "",
        phone: s.userId?.phone || "",
        guardianPhone: s.guardianPhone || "",
        collegeId: idStr(s.collegeId),
        college: collegeName.get(idStr(s.collegeId)) || "-",
        batch: batchName.get(idStr(s.batchId)) || "",
        year: s.currentYearNumber || null,
        billed,
        paid,
        due,
        pendingReview: review,
        breakdown,
      });
    }

    rows.sort((a, b) => b.due - a.due);

    return res.status(200).json({
      summary: { outstanding: dueAll, owing: rows.length, billed: billedAll, collected: paidAll, pendingReview: pendingReviewAll },
      colleges: colleges.map((c) => ({ id: idStr(c._id), name: c.name })),
      students: rows,
    });
  } catch (error) {
    console.error("PENDING FEES ERROR:", error);
    return res.status(500).json({ message: "Could not load pending fees", error: error.message });
  }
};
