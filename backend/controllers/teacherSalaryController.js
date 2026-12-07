import { TeacherSalaryDetails } from "../models/teacherSalaryDetailsModel.js";
import Teacher from "../models/teacherModel.js";
import User from "../models/userModel.js";
import SecurityAlert from "../models/securityAlertModel.js";

function requireUser(req, res) {
  const userId = req.authUser?.userId || req.body.userId || req.query.userId;
  if (!userId) {
    res.status(400).json({ message: "userId is required" });
    return null;
  }
  return userId;
}

async function loadActingUser(userId, res) {
  const user = await User.findById(userId);
  if (!user) {
    res.status(404).json({ message: "Acting user not found" });
    return null;
  }
  return user;
}

async function notifyMasters({ actingUser, message }) {
  const masters = await User.find({ $or: [{ role: "master" }, { roles: "master" }] }).select("_id");
  const notifiedRoles = masters.map((m) => m._id.toString());
  await SecurityAlert.create({
    role: actingUser.role,
    userId: actingUser._id,
    name: actingUser.name,
    message,
    notifiedRoles,
  });
}

// POST /api/teacher-salary
// Body: { teacherId, effectiveMonthOfChange: {month, year}, salaryType,
//         salaryStructure, calculationBasis, customCalculationDays,
//         CTCAmount, yearlyCTCAmount, earnings, deductions, compliances, userId }
// Creates a new effective-dated salary row (used both for initial setup
// and for recording increments — a new row with a later effective month).
export const createSalaryDetails = async (req, res) => {
    try {
      const {
        teacherId, effectiveMonthOfChange, salaryType, salaryStructure, templateId,
        calculationBasis, customCalculationDays, CTCAmount, yearlyCTCAmount,
        earnings, deductions, compliances,
      } = req.body;
      const userId = requireUser(req, res);
      if (!userId) return;
  
      if (!teacherId) return res.status(400).json({ message: "teacherId is required" });
      if (!effectiveMonthOfChange?.month || !effectiveMonthOfChange?.year) {
        return res.status(400).json({ message: "effectiveMonthOfChange (month, year) is required" });
      }
      if (!salaryType) return res.status(400).json({ message: "salaryType is required" });
  
      const actingUser = await loadActingUser(userId, res);
      if (!actingUser) return;
  
      const teacher = await Teacher.findById(teacherId).populate("userId", "name");
      if (!teacher) return res.status(404).json({ message: "Teacher not found" });
  
      const duplicate = await TeacherSalaryDetails.findOne({
        teacherId,
        "effectiveMonthOfChange.month": effectiveMonthOfChange.month,
        "effectiveMonthOfChange.year": effectiveMonthOfChange.year,
      });
      if (duplicate) {
        return res.status(409).json({ message: "A salary entry already exists for that effective month" });
      }
  
      const salaryDoc = await TeacherSalaryDetails.create({
        teacherId,
        collegeId: teacher.collegeId,
        branchId: teacher.branchId,
        effectiveMonthOfChange,
        salaryType,
        salaryStructure: salaryStructure || "Custom",
        templateId: templateId || null,
        calculationBasis: calculationBasis || "Calendar Month",
        customCalculationDays: customCalculationDays || 26,
        CTCAmount: CTCAmount || 0,
        yearlyCTCAmount: yearlyCTCAmount || 0,
        earnings: earnings || [],
        deductions: deductions || [],
        compliances: compliances || {},
        loans: [],
        creatorId: userId,
      });
  
      await notifyMasters({
        actingUser,
        message: `${actingUser.name} set up salary details for ${teacher.userId?.name}, effective ${effectiveMonthOfChange.month}/${effectiveMonthOfChange.year}.`,
      });
  
      return res.status(201).json(salaryDoc);
    } catch (error) {
      console.error("CREATE SALARY DETAILS ERROR:", error);
      return res.status(500).json({ message: "Something went wrong", error: error.message });
    }
  };

// GET /api/teacher-salary/:teacherId
// Returns every effective-dated salary row for this teacher, newest first —
// the full increment history.
export const getSalaryHistory = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const rows = await TeacherSalaryDetails.find({ teacherId }).sort({
      "effectiveMonthOfChange.year": -1,
      "effectiveMonthOfChange.month": -1,
    });
    return res.status(200).json(rows);
  } catch (error) {
    console.error("GET SALARY HISTORY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/teacher-salary/:teacherId/effective?month=&year=
// Returns whichever salary row is effective for the given month/year —
// the most recent row whose effectiveMonthOfChange is on or before it.
export const getEffectiveSalary = async (req, res) => {
  try {
    const { teacherId } = req.params;
    const year = Number(req.query.year) || new Date().getFullYear();
    const month = Number(req.query.month) || new Date().getMonth() + 1;

    const row = await TeacherSalaryDetails.findOne({
      teacherId,
      $or: [
        { "effectiveMonthOfChange.year": { $lt: year } },
        { "effectiveMonthOfChange.year": year, "effectiveMonthOfChange.month": { $lte: month } },
      ],
    }).sort({ "effectiveMonthOfChange.year": -1, "effectiveMonthOfChange.month": -1 });

    if (!row) return res.status(404).json({ message: "No salary details found effective for that month" });
    return res.status(200).json(row);
  } catch (error) {
    console.error("GET EFFECTIVE SALARY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teacher-salary/:salaryId
// Body: any updatable field + userId. Does NOT change effectiveMonthOfChange
// or teacherId — to change the effective date, create a new row instead.
export const updateSalaryDetails = async (req, res) => {
    try {
      const { salaryType, salaryStructure, templateId, calculationBasis, customCalculationDays, CTCAmount, yearlyCTCAmount, earnings, deductions, compliances } = req.body;
      const userId = requireUser(req, res);
      if (!userId) return;
  
      const actingUser = await loadActingUser(userId, res);
      if (!actingUser) return;
  
      const salaryDoc = await TeacherSalaryDetails.findById(req.params.salaryId);
      if (!salaryDoc) return res.status(404).json({ message: "Salary details not found" });
  
      const teacher = await Teacher.findById(salaryDoc.teacherId).populate("userId", "name");
  
      if (salaryType) salaryDoc.salaryType = salaryType;
      if (salaryStructure) salaryDoc.salaryStructure = salaryStructure;
      if (templateId !== undefined) salaryDoc.templateId = templateId || null;
      if (calculationBasis) salaryDoc.calculationBasis = calculationBasis;
      if (customCalculationDays) salaryDoc.customCalculationDays = customCalculationDays;
      if (CTCAmount !== undefined) salaryDoc.CTCAmount = CTCAmount;
      if (yearlyCTCAmount !== undefined) salaryDoc.yearlyCTCAmount = yearlyCTCAmount;
      if (Array.isArray(earnings)) salaryDoc.earnings = earnings;
      if (Array.isArray(deductions)) salaryDoc.deductions = deductions;
      if (compliances) salaryDoc.compliances = compliances;
  
      await salaryDoc.save();
  
      await notifyMasters({
        actingUser,
        message: `${actingUser.name} updated salary details for ${teacher?.userId?.name || "a teacher"}.`,
      });
  
      return res.status(200).json(salaryDoc);
    } catch (error) {
      console.error("UPDATE SALARY DETAILS ERROR:", error);
      return res.status(500).json({ message: "Something went wrong", error: error.message });
    }
  };
// POST /api/teacher-salary/:salaryId/loans
// Body: { type, principalAmount, monthlyDeduction, note, userId }
export const addLoan = async (req, res) => {
  try {
    const { type, principalAmount, monthlyDeduction, note } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!principalAmount || !monthlyDeduction) {
      return res.status(400).json({ message: "principalAmount and monthlyDeduction are required" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const salaryDoc = await TeacherSalaryDetails.findById(req.params.salaryId);
    if (!salaryDoc) return res.status(404).json({ message: "Salary details not found" });

    const teacher = await Teacher.findById(salaryDoc.teacherId).populate("userId", "name");

    salaryDoc.loans.push({
      type: type || "Loan",
      principalAmount,
      monthlyDeduction,
      outstandingBalance: principalAmount,
      note: note || "",
      status: "Active",
    });
    await salaryDoc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} issued a ${type || "loan"} of ₹${principalAmount} to ${teacher?.userId?.name || "a teacher"}.`,
    });

    return res.status(201).json(salaryDoc);
  } catch (error) {
    console.error("ADD LOAN ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/teacher-salary/:salaryId/loans/:loanId/status
// Body: { status: "Active" | "Closed" | "On Hold", userId }
export const updateLoanStatus = async (req, res) => {
  try {
    const { status } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (!["Active", "Closed", "On Hold"].includes(status)) {
      return res.status(400).json({ message: "Invalid status" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const salaryDoc = await TeacherSalaryDetails.findById(req.params.salaryId);
    if (!salaryDoc) return res.status(404).json({ message: "Salary details not found" });

    const loan = salaryDoc.loans.id(req.params.loanId);
    if (!loan) return res.status(404).json({ message: "Loan not found" });

    loan.status = status;
    await salaryDoc.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} marked a loan as "${status}".`,
    });

    return res.status(200).json(salaryDoc);
  } catch (error) {
    console.error("UPDATE LOAN STATUS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};