import dotenv from "dotenv";
dotenv.config();

import express from "express";
import cors from "cors";
import multer from "multer";
import path from "path";
import connectDB from "./config/db.js";
import { startMissedClassCheck } from "./utils/missedClassCheck.js";
import mongoose from "mongoose";
import authRoutes from "./routes/authRoutes.js";
import userRoutes from "./routes/userRoutes.js"
import courseRoutes from "./routes/courseRoutes.js"
import materialSubmissionRoutes from "./routes/materialSubmissionRoutes.js";
import questionBankSubmissionRoutes from "./routes/questionBankSubmissionRoutes.js";
import directorRoutes from "./routes/directorRoutes.js";
import collegeRoutes from "./routes/collegeRoutes.js";
import teacherRoutes from "./routes/teacherRoutes.js";
import studentRoutes from "./routes/studentRoutes.js";
import teacherAttendanceRoutes from "./routes/teacherAttendanceRoutes.js";
import semesterRoutes from "./routes/semesterRoutes.js";
import teacherSalaryRoutes from "./routes/teacherSalaryRoutes.js"
import teacherPayrollRoutes from "./routes/teacherPayrollRoutes.js"
import salaryTemplateRoutes from "./routes/salaryTemplateRoutes.js"
import leaveTypeRoutes from "./routes/leaveTypeRoutes.js"
import teacherLeaveAndBalanceRoutes from "./routes/teacherLeaveAndBalanceRoutes.js"
import teacherPenaltyAndOvertimeRoutes from "./routes/teacherPenaltyAndOvertimeRoutes.js";
import teacherEthicsRoutes from "./routes/teacherEthicsRoutes.js";
import studentAttendanceRoutes from "./routes/studentAttendanceRoutes.js";
import leaveRequestRoutes from "./routes/leaveRequestRoutes.js";
import hrRoutes from "./routes/hrRoutes.js";
import teacherPolicyRoutes from "./routes/teacherPolicyRoutes.js";
import notificationRoutes from "./routes/notificationRoutes.js";
import classTimetableRoutes from "./routes/classTimetableRoutes.js";
import assessmentRoutes from "./routes/assessmentRoutes.js";
import unitUnlockRoutes from "./routes/unitUnlockRoutes.js";
import studentProgressRoutes from "./routes/studentProgressRoutes.js";
import studentAssignmentRoutes from "./routes/studentAssignmentRoutes.js";
import manualRoutes from "./routes/manualRoutes.js";
import masterDashboardRoutes from "./routes/masterDashboardRoutes.js";
import campusPostRoutes from "./routes/campusPostRoutes.js";
import teacherDashboardRoutes from "./routes/teacherDashboardRoutes.js";
import studentRemarkRoutes from "./routes/studentRemarkRoutes.js";
import { liveBroadcastMiddleware } from "./utils/liveEvents.js";
import crmRoutes, { crmPublicRouter } from "./routes/crmRoutes.js";

connectDB();

const app = express();

const allowedOrigins = ["http://localhost:5173"];

app.use(
  cors({
    origin: (origin, cb) => {
      // no Origin header = native app / curl / server-to-server
      if (!origin) return cb(null, true);
      if (allowedOrigins.includes(origin)) return cb(null, true);
      // dev only: Flutter web picks a random localhost port
      if (/^http:\/\/(localhost|127\.0\.0\.1|192\.168\.\d+\.\d+)(:\d+)?$/.test(origin)) {
        return cb(null, true);
      }
      cb(new Error("Not allowed by CORS"));
    },
    credentials: true,
  })
);

// app.use(express.json());
app.use(express.json({ limit: "5mb" }));
app.use(liveBroadcastMiddleware); // pings teacher dashboards after any successful write
// app.use("/uploads", express.static(path.join(process.cwd(), "uploads")));
app.use("/uploads/profile-photos", express.static(path.join(process.cwd(), "uploads", "profile-photos")));
app.use("/uploads/students", express.static(path.join(process.cwd(), "uploads", "students")));
app.use("/uploads/masters", express.static(path.join(process.cwd(), "uploads", "masters")));
app.use("/uploads/teachers", express.static(path.join(process.cwd(), "uploads", "teachers")));
app.use("/uploads/newsletters", express.static(path.join(process.cwd(), "uploads", "newsletters")));
app.use("/uploads/teacher-attendance", express.static(path.join(process.cwd(), "uploads", "teacher-attendance")));

app.use("/api/auth", authRoutes);
app.use("/api/users", userRoutes);
app.use("/api/courses", courseRoutes);
app.use("/api/material-submissions", materialSubmissionRoutes);
app.use("/api/question-bank-submissions", questionBankSubmissionRoutes);
app.use("/api/manuals", manualRoutes);
app.use("/api/directors", directorRoutes);
app.use("/api/colleges", collegeRoutes);
app.use("/api/teachers", teacherRoutes);
app.use("/api/students", studentRoutes);
app.use("/api/teacher-attendance", teacherAttendanceRoutes);
app.use("/api/teacher-ethics", teacherEthicsRoutes);
app.use("/api/semesters", semesterRoutes);
app.use("/api/teacher-salary", teacherSalaryRoutes);
app.use("/api/teacher-payroll", teacherPayrollRoutes);
app.use("/api/salary-templates", salaryTemplateRoutes);
app.use("/api/leave-types", leaveTypeRoutes);
app.use("/api/teacher-leave", teacherLeaveAndBalanceRoutes);
app.use("/api/teacher-penalty-overtime", teacherPenaltyAndOvertimeRoutes);
app.use("/api/student-attendance", studentAttendanceRoutes);
app.use("/api/leave-requests", leaveRequestRoutes);
app.use("/api/notifications", notificationRoutes);
app.use("/api/hr", hrRoutes);
app.use("/api/teacher-policies", teacherPolicyRoutes);
app.use("/api/class-timetables", classTimetableRoutes);
app.use("/api/assessments", assessmentRoutes);
app.use("/api/unit-unlocks", unitUnlockRoutes);
app.use("/api/student-progress", studentProgressRoutes);
app.use("/api/student-assignments", studentAssignmentRoutes);

app.use("/api/master-dashboard", masterDashboardRoutes);
app.use("/api/campus-posts", campusPostRoutes);
app.use("/api/teacher-dashboard", teacherDashboardRoutes);
app.use("/api/student-remarks", studentRemarkRoutes);
app.use("/api/crm/public", crmPublicRouter);
app.use("/api/crm", crmRoutes);

app.get("/", (req, res) => {
  res.send("R06 Aerotech backend is running");
});
// ---- Upload error handler (must come after all routes) ----
app.use((err, req, res, next) => {
  if (err instanceof multer.MulterError) {
    const messages = {
      LIMIT_FILE_COUNT: "Too many files in one upload. Please upload fewer files at a time.",
      LIMIT_UNEXPECTED_FILE: "Too many files in one upload. Please upload fewer files at a time.",
      LIMIT_FILE_SIZE: "One of the files is larger than the allowed size.",
      LIMIT_FIELD_COUNT: "Too many fields in one upload. Please upload fewer files at a time.",
    };
    return res.status(400).json({ message: messages[err.code] || err.message });
  }

  // Errors thrown by the file filters (e.g. "Manuals must be PDF, PPT or Document files")
  if (err && err.message && /not allowed|must be|Only/i.test(err.message)) {
    return res.status(400).json({ message: err.message });
  }
  if (err.type === "entity.too.large") {
    return res.status(413).json({ message: "Request too large. Try saving fewer answers at once." });
  }
  console.error("UNHANDLED ERROR:", err);
  return res.status(500).json({ message: "Something went wrong", error: err?.message });
});
console.log("GROQ_API_KEY loaded:", process.env.GROQ_API_KEY ? `yes (${process.env.GROQ_API_KEY.slice(0,8)}...)` : "NO — MISSING");
// Pick up any assignment analyses that were waiting when the server last stopped.
import("./utils/assignmentAnalysis.js").then(({ resumePendingAnalyses }) => {
  if (mongoose.connection.readyState === 1) resumePendingAnalyses();
  else mongoose.connection.once("open", resumePendingAnalyses);
});
const PORT = process.env.PORT || 5000;
app.listen(PORT, () => {
  console.log(`Server running on port ${PORT}`);
  startMissedClassCheck(); // alerts masters when a scheduled period was not taken
});