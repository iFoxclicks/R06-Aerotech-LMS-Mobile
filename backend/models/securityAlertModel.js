import mongoose from "mongoose";
import { mirrorAlertToNotifications } from "../utils/notify.js";

const securityAlertSchema = new mongoose.Schema(
  {
    role: {
      type: String,
      enum: ["master", "director", "teacher", "student"],
      required: true,
    },
    userId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: "User",
      default: null, // null if the identifier didn't match any real account
    },
    name: {
      type: String, // snapshot of the account name at the time, or the raw identifier if unmatched
      required: true,
    },
    message: {
      type: String,
      required: true,
    },
    notifiedRoles: {
      type: [String],
      default: [],
    },
  },
  { timestamps: true } // createdAt doubles as the alert's "time"
);

// Mirror every new alert into the Notification feed + FCM push (see utils/notify.js).
securityAlertSchema.pre("save", function () {
  this.$locals.wasNew = this.isNew;
});
securityAlertSchema.post("save", function (doc) {
  if (!doc.$locals?.wasNew || doc.$locals?.skipPush) return;
  mirrorAlertToNotifications(doc); // fire-and-forget, never throws
});

const SecurityAlert = mongoose.model("SecurityAlert", securityAlertSchema);

export default SecurityAlert;