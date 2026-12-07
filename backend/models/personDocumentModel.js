import mongoose from "mongoose";

/* ------------------------------------------------------------------ */
/*  Document Bank files for people who have no document store of      */
/*  their own: directors and masters.                                 */
/*  (Students and teachers keep using Student.documents and           */
/*  Teacher.documents - the bank reads and edits those in place.)     */
/*  ownerUserId is the person's User _id.                             */
/* ------------------------------------------------------------------ */
const personDocumentSchema = new mongoose.Schema(
  {
    ownerType: { type: String, enum: ["director", "master"], required: true, index: true },
    ownerUserId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true, index: true },
    name: { type: String, required: true, trim: true },
    category: { type: String, required: true, trim: true },
    side: { type: String, enum: ["front", "back", null], default: null },
    fileUrl: { type: String, required: true, trim: true },
    fileName: { type: String, trim: true },
    size: { type: Number, default: 0 },
    verified: { type: Boolean, default: false },
    verifiedByName: { type: String, trim: true, default: null },
    verifiedAt: { type: Date, default: null },
    uploadedByName: { type: String, trim: true, default: null },
  },
  { timestamps: true }
);

const PersonDocument = mongoose.model("PersonDocument", personDocumentSchema);
export default PersonDocument;
