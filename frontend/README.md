# R06 Aerotech LMS — Mobile App (Flutter, Frontend-Only Preview)

Frontend-only Flutter build of the R06 Aerotech LMS & College Administration
mobile app. All 4 consoles (Master, Director, Teacher, Student) are present
with full dummy navigation and sample data — **no backend / API calls**.
Colors, typography and module scope are matched to the existing web app
(`R06_Aerotech_LMS_Frontend`) and to the Work Order (WO-R06-2026-020).

## Run it

```bash
flutter pub get
flutter run
```

Requires Flutter 3.3+ (Dart 3.3+). Tested against Material 3.

## Structure

```
lib/
  main.dart                     — app entry point
  theme/                        — colors & text styles ported 1:1 from the
                                   web app's tailwind.config.js (navy/gold)
  core/
    role.dart                   — AppRole enum (master/director/teacher/student)
    nav_item.dart                 + per-role color/icon/label
  data/
    dummy_data.dart              — all sample data (colleges, teachers,
                                    students, subjects, units, assessments,
                                    assignments, leave, payroll, placements,
                                    hourly attendance, timetables…)
  widgets/
    primitives.dart              — Card, Badge, Avatar, Button, PageHeader,
                                    StatTile, Tabs, ProgressBar, EmptyState,
                                    toast()
    list_page.dart               — generic searchable list screen (mirrors
                                    the web app's <ListPage/>)
    row_card.dart                — standard avatar/title/subtitle/trailing row
  screens/
    auth/                        — Landing, Portal Picker, Login, 2FA,
                                    Forgot Password
    shell/
      portal_shell.dart          — persistent scaffold: bottom nav (4 tabs)
                                    + full drawer menu, per role
    master/                      — Dashboard + Colleges, Directors, Branches,
                                    Student/Staff Stats, Attendance/Assessment/
                                    Performance/Revenue/Placement Reports,
                                    Payroll, Documents, Roles, Approvals,
                                    Settings, Notifications
    director/                    — Dashboard + Departments, Subjects,
                                    Teachers, Students, Materials, Assessments,
                                    Assignments, Attendance, Leaves, Payroll,
                                    Reports, Placements, Notifications
    teacher/                     — Dashboard, hourly face-selfie attendance,
                                    class/student attendance marking, leave +
                                    substitute-class application, Subjects,
                                    Materials, Question Bank, Assessments,
                                    Assignment evaluation, Performance,
                                    Remarks, student Leave approval,
                                    Notifications
    student/                     — Dashboard, Subjects, Materials, Videos,
                                    interactive Assessment flow (unit-unlock
                                    logic UI), Assignments, Timetable,
                                    Progress, Certificates, Resume,
                                    Internships, Placements, Newsletter,
                                    Attendance, Notifications
    shared/
      profile_screen.dart        — role-aware profile + KYC document list,
                                    used by all 4 portals
```

## Key flows to try

- **Portal Picker → any role → Login (any input works) → 2FA (any 4 digits) →
  Portal Shell.**
- **Teacher → Dashboard → "Mark My Attendance"** — face-selfie capture
  animation with GPS verification, then offers to continue straight into
  class attendance (same pattern as Sambalam's HRMS attendance).
- **Teacher → Dashboard → "Mark Class Attendance"** (or tap any timetable
  row) — roster with tap-to-toggle Present/Absent per student, "Mark All"
  shortcuts, submit.
- **Teacher → My Leave → Apply** — leave form with a toggle for "I need a
  substitute," revealing a class picker (which hour/section) and a
  suggested substitute teacher dropdown.
- **Director → Leaves** — approve/reject staff & student leave requests
  (including the substitution ones raised by teachers).
- **Student → Assessments → any item** — full question-by-question quiz
  flow with timer chip, single-select options, and a pass/fail result
  screen reflecting the 80% unit-unlock rule with certificate messaging.

## Notes

- This is a **UI-only** build: all actions (approve, submit, upload,
  publish) show a toast and do not persist — there is no backend, state is
  in-memory per screen only.
- Both cases discussed in the Work Order — Phase 1 core mobile (attendance
  with face recognition) and Phase 2 full parity across all 4 portals — are
  represented here in a single build for assessment purposes.
- Swap the demo names/avatars in `core/role.dart` and `dummy_data.dart` once
  real data/API integration begins.
