# R06 LMS – Mobile Backend

Standalone API for the Flutter app (`r06_lms_mobile`). Extracted from `r06-lms/backend`:
only the routes the mobile app calls are mounted, plus the controllers/models/utils they need.

## Run
```
npm install
cp .env.example .env     # fill MONGO_URI, JWT_SECRET, etc.
npm run seed             # optional: create initial users
npm start                # http://localhost:5000
```
Point the app at it: `flutter run --dart-define=API_BASE_URL=http://<your-LAN-IP>:5000`

## Mounted routes
/api/auth, users, colleges, teachers, students, directors, courses, semesters,
teacher-dashboard, teacher-attendance, teacher-salary, teacher-payroll, salary-templates,
leave-types, teacher-leave, leave-requests, teacher-penalty-overtime, student-attendance,
class-timetables, assessments, unit-unlocks, student-progress, student-assignments,
master-dashboard, material-submissions, question-bank-submissions, manuals,
notifications, teacher-ethics

## Left out (web-only)
/api/hr, /api/crm (+public), /api/search, /api/master/profile, /api/student-leaves

## Notes
- Use the SAME MONGO_URI and JWT_SECRET as the web backend if both should share data and logins.
- Mobile calls `/api/student-dashboard/extras/:id`, which does not exist in the web backend either.
- CORS already allows native apps and localhost / 192.168.x.x origins.
