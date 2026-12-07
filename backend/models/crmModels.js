import mongoose from "mongoose";

const { Schema } = mongoose;

// ---------- Staff (marketing executives + CRM admins) ----------
const crmStaffSchema = new Schema(
  {
    name: { type: String, required: true, trim: true },
    email: { type: String, required: true, unique: true, lowercase: true, trim: true },
    password: { type: String, required: function () { return !this.userId; } }, // bcrypt hash (not used when linked to an LMS user)
    userId: { type: Schema.Types.ObjectId, ref: "User", default: null, index: true }, // set when an existing LMS user (e.g. a teacher) is given CRM access
    phone: { type: String, trim: true },
    role: { type: String, enum: ["admin", "executive"], default: "executive" },
    branch: { type: String, trim: true, default: "Main Campus" },
    active: { type: Boolean, default: true },
    lastLogin: { type: Date, default: null },
    lastSeenAt: { type: Date, default: null },
    dailyCallTarget: { type: Number, default: 15 },
    monthlyAdmissionTarget: { type: Number, default: 5 },
  },
  { timestamps: true }
);

// ---------- Lead ----------
const followUpSchema = new Schema(
  {
    dueAt: { type: Date, required: true },
    type: { type: String, enum: ["Call", "WhatsApp", "Email", "Visit", "Meeting"], default: "Call" },
    note: { type: String, default: "" },
    done: { type: Boolean, default: false },
    doneAt: { type: Date, default: null },
    createdBy: { type: String, default: "System" },
  },
  { timestamps: true }
);

const historySchema = new Schema(
  {
    type: {
      type: String,
      enum: ["created", "status", "assigned", "note", "call", "whatsapp", "email", "visit", "followup", "system"],
      default: "note",
    },
    text: { type: String, required: true },
    by: { type: String, default: "System" },
    at: { type: Date, default: Date.now },
  },
  { _id: true }
);

const crmLeadSchema = new Schema(
  {
    name: { type: String, required: true, trim: true },
    mobile: { type: String, required: true, trim: true, index: true },
    mobile2: { type: String, trim: true, default: "" },
    mobile3: { type: String, trim: true, default: "" },
    mobile4: { type: String, trim: true, default: "" },
    consultantName: { type: String, trim: true, default: "" },
    email: { type: String, trim: true, lowercase: true, default: "" },
    course: { type: String, trim: true, default: "" },
    college: { type: String, trim: true, default: "" },
    branch: { type: String, trim: true, default: "" },
    city: { type: String, trim: true, default: "" },
    enquiry: { type: String, default: "" },
    source: {
      type: String,
      enum: ["QR Code", "Website", "Social Media", "Walk-in", "Referral", "Enquiry Link", "Excel Import", "Manual", "Other"],
      default: "Manual",
    },
    status: { type: String, default: "New", index: true }, // matches a pipeline stage name
    priority: { type: String, enum: ["Hot", "Warm", "Cold"], default: "Warm" },
    assignedTo: { type: Schema.Types.ObjectId, ref: "CrmStaff", default: null, index: true },
    followUps: [followUpSchema],
    history: [historySchema],
    lastContactedAt: { type: Date, default: null },
    convertedAt: { type: Date, default: null },
  },
  { timestamps: true }
);
crmLeadSchema.index({ name: "text", mobile: "text", email: "text", college: "text" });

// ---------- Task ----------
const crmTaskSchema = new Schema(
  {
    title: { type: String, required: true, trim: true },
    description: { type: String, default: "" },
    dueAt: { type: Date },
    priority: { type: String, enum: ["High", "Medium", "Low"], default: "Medium" },
    status: { type: String, enum: ["Todo", "In Progress", "Done"], default: "Todo" },
    assignedTo: { type: Schema.Types.ObjectId, ref: "CrmStaff", default: null },
    lead: { type: Schema.Types.ObjectId, ref: "CrmLead", default: null },
  },
  { timestamps: true }
);

// ---------- Automation rule ----------
const crmRuleSchema = new Schema(
  {
    name: { type: String, required: true, trim: true },
    kind: { type: String, enum: ["assignment", "followup", "status"], required: true },
    description: { type: String, default: "" },
    enabled: { type: Boolean, default: true },
    // free-form knobs per kind
    config: { type: Schema.Types.Mixed, default: {} },
    runs: { type: Number, default: 0 },
  },
  { timestamps: true }
);

// ---------- Settings (pipeline stages, org info) ----------
const crmSettingSchema = new Schema(
  {
    key: { type: String, required: true, unique: true },
    value: { type: Schema.Types.Mixed },
  },
  { timestamps: true }
);

export const CrmStaff = mongoose.models.CrmStaff || mongoose.model("CrmStaff", crmStaffSchema);
export const CrmLead = mongoose.models.CrmLead || mongoose.model("CrmLead", crmLeadSchema);
export const CrmTask = mongoose.models.CrmTask || mongoose.model("CrmTask", crmTaskSchema);
export const CrmRule = mongoose.models.CrmRule || mongoose.model("CrmRule", crmRuleSchema);
export const CrmSetting = mongoose.models.CrmSetting || mongoose.model("CrmSetting", crmSettingSchema);

export const DEFAULT_STAGES = [
  { name: "New", color: "#6366F1", won: false, lost: false },
  { name: "Contacted", color: "#0EA5E9", won: false, lost: false },
  { name: "Follow-up", color: "#F59E0B", won: false, lost: false },
  { name: "Interested", color: "#8B5CF6", won: false, lost: false },
  { name: "Admitted", color: "#10B981", won: true, lost: false },
  { name: "Lost", color: "#EF4444", won: false, lost: true },
];