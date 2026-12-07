import mongoose from "mongoose";

const componentSchema = new mongoose.Schema({
  name: { type: String, required: true },
  type: { type: String, enum: ["earning", "deduction"], required: true },
  calculationType: {
    type: String,
    enum: ["percentage", "flat", "basic"],
    default: "percentage",
  },
  value: { type: Number, required: true },
  isStatutory: { type: Boolean, default: false },
  includeESI: { type: Boolean, default: false },
  deductOnPaidLeave: { type: Boolean, default: false },
  roundHalfDayToFull: { type: Boolean, default: false },
}, { _id: false });

const salaryTemplateSchema = new mongoose.Schema({
  collegeId: {
    type: mongoose.Schema.Types.ObjectId,
    ref: "College",
    required: true,
  },
  // Optional — if set, this template applies ONLY to this one branch
  // (sub-doc id within College.branches). If null, it's the college-wide
  // default that every branch inherits unless it has its own branch-scoped
  // template.
  branchId: {
    type: mongoose.Schema.Types.ObjectId,
    default: null,
  },
  name: { type: String, required: true },
  description: { type: String },
  fixedGrossIncludeESI: { type: Boolean, default: false },
  components: [componentSchema],
  isActive: { type: Boolean, default: true },
}, { timestamps: true });

// A college can have at most one active college-wide template (branchId: null),
// and at most one active template per specific branch.
salaryTemplateSchema.index(
  { collegeId: 1, branchId: 1 },
  { unique: true, partialFilterExpression: { isActive: true } }
);

const SalaryTemplate = mongoose.model("SalaryTemplate", salaryTemplateSchema);
export default SalaryTemplate;