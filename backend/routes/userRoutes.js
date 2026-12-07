// in backend/routes/authRoutes.js
import express from "express";
import { createMaster, listMasters } from "../controllers/userController.js";
import { requireAuth, requireRole } from "../middleware/authMiddleware.js";
import { listUserAccess, addUserRole, removeUserRole } from "../controllers/userAccessController.js";

const router = express.Router();
router.use(requireAuth);

router.post("/create-master", requireRole("master"), createMaster);
router.get("/masters", requireRole("master"), listMasters);

// Roles & Access (master only)
router.get("/access", requireRole("master"), listUserAccess);
router.post("/:id/roles", requireRole("master"), addUserRole);
router.delete("/:id/roles/:role", requireRole("master"), removeUserRole);

export default router;