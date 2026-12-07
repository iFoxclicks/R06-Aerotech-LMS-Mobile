import express from "express";
import {
  getMyNotifications,
  getUnreadCount,
  markAllRead,
  markRead,
  registerFcmToken,
  removeFcmToken,
} from "../controllers/notificationController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.get("/mine", getMyNotifications);
router.get("/unread-count", getUnreadCount);
router.patch("/read-all", markAllRead);
router.patch("/:id/read", markRead);
router.post("/token", registerFcmToken);
router.post("/token/remove", removeFcmToken);

export default router;
