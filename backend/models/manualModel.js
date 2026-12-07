import mongoose from "mongoose";

const MANUAL_TYPES = ["PDF", "PPT", "Document"];

const manualSchema = new mongoose.Schema(
  {
    type: { type: String, enum: MANUAL_TYPES, required: true },
    name: { type: String, required: true, trim: true },
    description: { type: String, trim: true, default: "" },
    size: { type: String },
    fileUrl: { type: String, required: true },
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true }, // uploader
    updatedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User" },
  },
  { timestamps: true }
);

const Manual = mongoose.model("Manual", manualSchema);

export default Manual;
export { MANUAL_TYPES };