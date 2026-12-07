// models/materialWatchProgressModel.js
import mongoose from "mongoose";

const materialWatchProgressSchema = new mongoose.Schema(
  {
    studentId: { type: mongoose.Schema.Types.ObjectId, ref: "Student", required: true },
    courseId: { type: mongoose.Schema.Types.ObjectId, ref: "Course", required: true },
    unitId: { type: mongoose.Schema.Types.ObjectId, required: true },
    materialId: { type: mongoose.Schema.Types.ObjectId, required: true },

    lastPositionSeconds: { type: Number, default: 0, min: 0 },
    durationSeconds: { type: Number, default: 0, min: 0 },
    completed: { type: Boolean, default: false }, // true once watched to ~95%+
  },
  { timestamps: true }
);

materialWatchProgressSchema.index({ studentId: 1, materialId: 1 }, { unique: true });

const MaterialWatchProgress = mongoose.model("MaterialWatchProgress", materialWatchProgressSchema);
export default MaterialWatchProgress;