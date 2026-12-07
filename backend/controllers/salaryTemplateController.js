import SalaryTemplate from "../models/salaryTemplateModel.js";
import College from "../models/collegeModel.js";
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

function validateComponents(components) {
  if (!Array.isArray(components) || components.length === 0) {
    return "At least one salary component is required";
  }
  for (const c of components) {
    if (!c.name?.trim()) return "Each component needs a name";
    if (!["earning", "deduction"].includes(c.type)) return `Invalid component type for "${c.name}"`;
    if (!["percentage", "flat", "basic"].includes(c.calculationType)) return `Invalid calculation type for "${c.name}"`;
    if (c.value === undefined || c.value === null || c.value < 0) return `Invalid value for "${c.name}"`;
  }
  return null;
}

// POST /api/salary-templates
// Body: { collegeId, branchId?, name, description, fixedGrossIncludeESI,
//         components, userId }
// branchId omitted/null => college-wide default template.
export const createSalaryTemplate = async (req, res) => {
  try {
    const { collegeId, branchId, name, description, fixedGrossIncludeESI, components } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    if (!collegeId) return res.status(400).json({ message: "collegeId is required" });
    if (!name?.trim()) return res.status(400).json({ message: "Template name is required" });

    const componentError = validateComponents(components);
    if (componentError) return res.status(400).json({ message: componentError });

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const college = await College.findById(collegeId);
    if (!college) return res.status(404).json({ message: "College not found" });

    let branch = null;
    if (branchId) {
      branch = college.branches.id(branchId);
      if (!branch) return res.status(404).json({ message: "Branch not found" });
    }

    const scopeQuery = { collegeId, branchId: branchId || null, isActive: true };
    const existing = await SalaryTemplate.findOne(scopeQuery);
    if (existing) {
      return res.status(409).json({
        message: branchId
          ? `Branch "${branch.label}" already has an active salary template. Deactivate it first, or edit the existing one.`
          : "This college already has an active college-wide salary template. Deactivate it first, or edit the existing one.",
      });
    }

    const template = await SalaryTemplate.create({
      collegeId,
      branchId: branchId || null,
      name: name.trim(),
      description: description?.trim() || "",
      fixedGrossIncludeESI: Boolean(fixedGrossIncludeESI),
      components,
      isActive: true,
    });

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} created salary template "${template.name}" for ${branch ? `branch "${branch.label}"` : `college "${college.name}" (college-wide)`}.`,
    });

    return res.status(201).json(template);
  } catch (error) {
    console.error("CREATE SALARY TEMPLATE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/salary-templates?collegeId=
// Returns every template (college-wide + all branch-specific) for a college.
export const getTemplatesForCollege = async (req, res) => {
  try {
    const { collegeId } = req.query;
    if (!collegeId) return res.status(400).json({ message: "collegeId is required" });

    const templates = await SalaryTemplate.find({ collegeId }).sort({ branchId: 1, createdAt: -1 });
    return res.status(200).json(templates);
  } catch (error) {
    console.error("GET TEMPLATES FOR COLLEGE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/salary-templates/effective?collegeId=&branchId=
// Resolution rule: branch-specific active template wins; falls back to the
// college-wide active template (branchId: null) if none exists for the branch.
export const getEffectiveTemplate = async (req, res) => {
  try {
    const { collegeId, branchId } = req.query;
    if (!collegeId) return res.status(400).json({ message: "collegeId is required" });

    let template = null;
    if (branchId) {
      template = await SalaryTemplate.findOne({ collegeId, branchId, isActive: true });
    }
    if (!template) {
      template = await SalaryTemplate.findOne({ collegeId, branchId: null, isActive: true });
    }

    if (!template) {
      return res.status(404).json({ message: "No active salary template found for this college or branch" });
    }
    return res.status(200).json(template);
  } catch (error) {
    console.error("GET EFFECTIVE TEMPLATE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/salary-templates/:templateId
export const getTemplateById = async (req, res) => {
  try {
    const template = await SalaryTemplate.findById(req.params.templateId);
    if (!template) return res.status(404).json({ message: "Salary template not found" });
    return res.status(200).json(template);
  } catch (error) {
    console.error("GET TEMPLATE BY ID ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/salary-templates/:templateId
// Body: { name, description, fixedGrossIncludeESI, components, userId }
// Does not allow changing collegeId/branchId — create a new template to
// re-scope, since that changes what it resolves against.
export const updateSalaryTemplate = async (req, res) => {
  try {
    const { name, description, fixedGrossIncludeESI, components } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;

    if (components !== undefined) {
      const componentError = validateComponents(components);
      if (componentError) return res.status(400).json({ message: componentError });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const template = await SalaryTemplate.findById(req.params.templateId);
    if (!template) return res.status(404).json({ message: "Salary template not found" });

    if (name?.trim()) template.name = name.trim();
    if (description !== undefined) template.description = description.trim();
    if (fixedGrossIncludeESI !== undefined) template.fixedGrossIncludeESI = Boolean(fixedGrossIncludeESI);
    if (Array.isArray(components)) template.components = components;

    await template.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated salary template "${template.name}".`,
    });

    return res.status(200).json(template);
  } catch (error) {
    console.error("UPDATE SALARY TEMPLATE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/salary-templates/:templateId/status
// Body: { isActive: boolean, userId }
export const updateTemplateStatus = async (req, res) => {
  try {
    const { isActive } = req.body;
    const userId = requireUser(req, res);
    if (!userId) return;
    if (typeof isActive !== "boolean") {
      return res.status(400).json({ message: "isActive must be a boolean" });
    }

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const template = await SalaryTemplate.findById(req.params.templateId);
    if (!template) return res.status(404).json({ message: "Salary template not found" });

    // Reactivating: make sure it wouldn't collide with an already-active
    // template in the same scope (college-wide or same branch).
    if (isActive && !template.isActive) {
      const collision = await SalaryTemplate.findOne({
        _id: { $ne: template._id },
        collegeId: template.collegeId,
        branchId: template.branchId,
        isActive: true,
      });
      if (collision) {
        return res.status(409).json({ message: "Another active template already exists for this scope. Deactivate it first." });
      }
    }

    template.isActive = isActive;
    await template.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} ${isActive ? "activated" : "deactivated"} salary template "${template.name}".`,
    });

    return res.status(200).json(template);
  } catch (error) {
    console.error("UPDATE TEMPLATE STATUS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/salary-templates/:templateId
// Body: { userId }
export const deleteSalaryTemplate = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const template = await SalaryTemplate.findByIdAndDelete(req.params.templateId);
    if (!template) return res.status(404).json({ message: "Salary template not found" });

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} deleted salary template "${template.name}".`,
    });

    return res.status(200).json({ message: "Salary template deleted" });
  } catch (error) {
    console.error("DELETE SALARY TEMPLATE ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};