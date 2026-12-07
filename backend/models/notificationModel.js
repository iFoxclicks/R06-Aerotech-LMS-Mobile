import mongoose from "mongoose";

// In-app notification for any user (student, teacher, ...). Created by server
// events such as leave requests being submitted, decided or cancelled.
const notificationSchema = new mongoose.Schema(
  {
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true, index: true },
    type: { type: String, trim: true, default: "info" }, // e.g. leave_requested, leave_approved
    title: { type: String, trim: true, required: true },
    message: { type: String, trim: true, default: "" },
    // Where the person who caused this comes from, e.g. "R06 College · Main Campus · B.Sc Aviation · Batch 2024-2027 · Section A · Year 2"
    context: { type: String, trim: true, default: "" },
    refType: { type: String, trim: true, default: null }, // e.g. "leave"
    refId: { type: mongoose.Schema.Types.ObjectId, default: null },
    read: { type: Boolean, default: false, index: true },
  },
  { timestamps: true }
);

notificationSchema.index({ userId: 1, createdAt: -1 });

const Notification = mongoose.model("Notification", notificationSchema);
export default Notification;