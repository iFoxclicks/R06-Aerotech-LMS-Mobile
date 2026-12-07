import express from "express";
import { crmProtect, crmAdminOnly } from "../middleware/crmAuth.js";
import { crmGuard } from "../middleware/crmGuard.js";
import * as c from "../controllers/crmController.js";

// ---- PUBLIC (no login) — staff login + QR / enquiry-link form ----
export const crmPublicRouter = express.Router();
crmPublicRouter.get("/info", c.publicInfo);
crmPublicRouter.post("/enquiry", c.publicEnquiry);
crmPublicRouter.post("/login", c.staffLogin);

// ---- PROTECTED ----
const r = express.Router();
r.use(crmProtect);
r.use(crmGuard); // masks lead numbers / e-mails for executives, blocks bulk + delete

r.get("/me", c.me);
r.get("/dashboard", c.dashboard);
r.get("/dashboard/plus", c.dashboardPlus);
r.get("/reports", c.reports);
r.get("/activity", c.activityFeed);
r.get("/live", c.live);
r.get("/alerts", c.alerts);
r.patch("/me/password", c.changePassword);

r.get("/leads", c.listLeads);
r.post("/leads", c.createLead);
r.post("/leads/bulk", c.bulkCreateLeads);
r.get("/leads/:id", c.getLead);
r.patch("/leads/:id", c.updateLead);
r.delete("/leads/:id", c.deleteLead);
r.post("/leads/:id/reveal", c.revealNumber); // just-in-time number for the in-app dialer / WhatsApp
r.post("/leads/:id/notes", c.addNote);
r.post("/leads/:id/followups", c.addFollowUp);
r.patch("/leads/:id/followups/:fid", c.completeFollowUp);
r.get("/followups", c.listFollowUps);

r.get("/tasks", c.listTasks);
r.post("/tasks", c.createTask);
r.patch("/tasks/:id", c.updateTask);
r.delete("/tasks/:id", c.deleteTask);

r.get("/staff", c.listStaff);
r.post("/staff", crmAdminOnly, c.createStaff);
r.patch("/staff/:id", crmAdminOnly, c.updateStaff);

r.get("/rules", c.listRules);
r.post("/rules", crmAdminOnly, c.createRule);
r.patch("/rules/:id", crmAdminOnly, c.updateRule);
r.delete("/rules/:id", crmAdminOnly, c.deleteRule);

r.get("/pipeline", c.getPipeline);
r.put("/pipeline", crmAdminOnly, c.savePipeline);

export default r;
