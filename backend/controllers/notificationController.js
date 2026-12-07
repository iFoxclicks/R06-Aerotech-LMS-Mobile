import Notification from "../models/notificationModel.js";
import User from "../models/userModel.js";

const uid = (req) => req.authUser?.userId;

// GET /api/notifications/mine?limit=50&unread=true
export const getMyNotifications = async (req, res) => {
  try {
    const limit = Math.min(Number(req.query.limit) || 50, 200);
    const filter = { userId: uid(req) };
    if (req.query.unread === "true") filter.read = false;
    const notifications = await Notification.find(filter).sort({ createdAt: -1 }).limit(limit);
    return res.status(200).json({ notifications });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/notifications/unread-count
export const getUnreadCount = async (req, res) => {
  try {
    const count = await Notification.countDocuments({ userId: uid(req), read: false });
    return res.status(200).json({ count });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/notifications/read-all
export const markAllRead = async (req, res) => {
  try {
    await Notification.updateMany({ userId: uid(req), read: false }, { $set: { read: true } });
    return res.status(200).json({ ok: true });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/notifications/:id/read
export const markRead = async (req, res) => {
  try {
    const n = await Notification.findOneAndUpdate(
      { _id: req.params.id, userId: uid(req) },
      { $set: { read: true } },
      { new: true }
    );
    if (!n) return res.status(404).json({ message: "Notification not found" });
    return res.status(200).json(n);
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/notifications/token  { token }
// Registers this device's FCM token for push notifications.
export const registerFcmToken = async (req, res) => {
  try {
    const token = String(req.body?.token || "").trim();
    if (!token) return res.status(400).json({ message: "token is required" });
    await User.updateOne({ _id: uid(req) }, { $addToSet: { fcmTokens: token } });
    return res.status(200).json({ ok: true });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/notifications/token/remove  { token }
// Removes this device's FCM token (logout / token refresh).
export const removeFcmToken = async (req, res) => {
  try {
    const token = String(req.body?.token || "").trim();
    if (!token) return res.status(400).json({ message: "token is required" });
    await User.updateOne({ _id: uid(req) }, { $pull: { fcmTokens: token } });
    return res.status(200).json({ ok: true });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};
