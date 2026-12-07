import mongoose from "mongoose";
import bcrypt from "bcryptjs";

const ROLES = ["master", "director", "teacher", "student"];

const userSchema = new mongoose.Schema(
  {
    name: {
      type: String,
      required: true,
      trim: true,
    },
    email: {
      type: String,
      required: false,
      unique: true,
      sparse: true,
      lowercase: true,
      trim: true,
    },
    phone: {
      type: String,
      trim: true,
      unique: true,
      sparse: true,
    },
    password: {
      type: String,
      required: false,
      default: null,
    },
    role: {
      type: String,
      enum: ROLES,
      required: true,
    },
    // Extra portals this person may use (e.g. a master who also teaches). `role` stays their
    // primary/default; leaving this empty means "just `role`", so existing users need no migration.
    roles: {
      type: [{ type: String, enum: ROLES }],
      default: [],
    },

    // ---- Two-Factor Authentication (master & director only) ----
    twoFactorEnabled: {
      type: Boolean,
      default: function () {
        return this.role === "master" || this.role === "director";
      },
    },
    twoFactorSecret: {
      type: String, // TOTP secret, only set once the user completes 2FA setup
      default: null,
    },

    // ---- Login tracking ----
    lastLogin: {
      type: Date,
      default: null,
    },

    status: {
      type: String,
      enum: ["Active", "Inactive", "Suspended"],
      default: "Active",
    },
    otp: {
      code: {
        type: String,
        default: null,
      },
      expiresAt: {
        type: Date,
        default: null,
      },
    },
    failedLoginAttempts: {
      type: [Date],
      default: [],
    },
    lockedUntil: {
      type: Date,
      default: null,
    },

    // ---- Push notifications (FCM device tokens) ----
    fcmTokens: {
      type: [String],
      default: [],
    },
  },
  { timestamps: true } // adds createdAt / updatedAt automatically
);

// ---- Hash password before saving, only if it changed ----
userSchema.pre("save", async function () {
  if (!this.isModified("password") || !this.password) return;
  const salt = await bcrypt.genSalt(10);
  this.password = await bcrypt.hash(this.password, salt);
});

// ---- Compare a plain-text password against the stored hash ----
userSchema.methods.comparePassword = async function (candidatePassword) {
  return bcrypt.compare(candidatePassword, this.password);
};

const User = mongoose.model("User", userSchema);

export default User;