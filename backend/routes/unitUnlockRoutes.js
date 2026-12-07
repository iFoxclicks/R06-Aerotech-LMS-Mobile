import express from "express";
import { startUnitForSection, getUnitUnlocks, closeUnitUnlock, getUnlockStatus, unlockSubjectUnit, unlockSemesterUnit } from "../controllers/unitUnlockController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.route("/").get(getUnitUnlocks).post(startUnitForSection);
router.get("/status", getUnlockStatus);
router.post("/unlock-subject", unlockSubjectUnit);
router.post("/unlock-semester", unlockSemesterUnit);
router.route("/:unlockId/close").patch(closeUnitUnlock);

export default router;