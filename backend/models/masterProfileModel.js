import mongoose from "mongoose";

const masterProfileSchema = new mongoose.Schema(
  {
    userId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: "User",
      required: true,
      unique: true, // one profile doc per master
    },
    profilePhoto: {
      type: String, // relative URL, e.g. "/uploads/masters/<userId>/profile-169...jpg"
      default: null,
    },
    designation: {
      type: String,
      default: "Super Admin",
      trim: true,
    },
    bio: {
      type: String,
      default: "",
      trim: true,
    },
  },
  { timestamps: true }
);

const MasterProfile = mongoose.model("MasterProfile", masterProfileSchema);

export default MasterProfile;