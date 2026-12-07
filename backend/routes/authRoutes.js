// in backend/routes/authRoutes.js
import express from "express";
import { requireAuth } from "../middleware/authMiddleware.js";
import { switchRole, detectRole, login, generate2FASetup, verifySetup, verifyTwoFactorLogin, sendOtp, verifyOtp, resetPassword, changePassword, getSecurityAlerts } from "../controllers/authController.js";

const router = express.Router();
router.get("/detect-role", detectRole);
router.post("/login", login);
router.post("/switch-role", requireAuth, switchRole);

router.post("/2fa/setup", generate2FASetup);
router.post("/2fa/verify-setup", verifySetup);
router.post("/verify-2fa", verifyTwoFactorLogin);

router.post("/send-otp", sendOtp);
router.post("/verify-otp", verifyOtp);
router.post("/reset-password", resetPassword);
router.post("/change-password", requireAuth, changePassword);

router.get("/security-alerts", getSecurityAlerts);

export default router;