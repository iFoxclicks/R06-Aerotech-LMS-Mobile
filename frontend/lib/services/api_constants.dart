// lib/services/api_constants.dart
class ApiConstants {
  // Base URL – adjust to your server (e.g., localhost, deployed IP)
  //
  // 'localhost' only works when the app itself runs on the same machine
  // as the backend (Chrome/desktop debug). Testing on a physical phone,
  // 'localhost' resolves to the phone itself, not your desktop — so the
  // phone can never reach the server and every request just times out.
  // Point this at your desktop's LAN IP instead (find it with `ipconfig`
  // on Windows / `ifconfig` on Mac/Linux — an address like 192.168.x.x),
  // and make sure the phone is on the same Wi-Fi network, and that your
  // desktop firewall allows inbound connections on this port.
  // Override per build: flutter run --dart-define=API_BASE_URL=https://api.example.com
  // static const String baseUrl =
  //     String.fromEnvironment('API_BASE_URL', defaultValue: 'http://192.168.1.11:8080');
  static const String baseUrl = 'https://mobile.r06aerotech.in';

  // Website server: uploaded files & images (/uploads/...) are only reachable here.
  // Everything else (API calls) keeps using [baseUrl].
  static const String fileBaseUrl = 'https://lms.r06aerotech.in';
  // static const String baseUrl = 'http://localhost:8080'; // uncomment for Chrome/desktop testing

  // ===== Auth =====
  static const String auth = '/api/auth';   // <-- ADD THIS

  // ===== Core resources =====
  static const String colleges = '/api/colleges';
  static const String teachers = '/api/teachers';
  static const String students = '/api/students';
  static const String directors = '/api/directors';
  static const String courses = '/api/courses';
  static const String semesters = '/api/semesters';
  static const String teacherDashboard = '/api/teacher-dashboard';
  static const String studentRemarks = '/api/student-remarks';

  // ===== Teacher attendance =====
  static const String teacherAttendance = '/api/teacher-attendance';

  // ===== Users =====
  static const String users = '/api/users';

  // ===== Payroll / salary / leave =====
  static const String teacherSalary = '/api/teacher-salary';
  static const String teacherPayroll = '/api/teacher-payroll';
  static const String salaryTemplates = '/api/salary-templates';
  static const String leaveTypes = '/api/leave-types';
  static const String teacherLeave = '/api/teacher-leave';
  // Unified student -> teacher -> director -> master leave approval chain.
  // Separate from teacherLeave above, which is the older per-teacher
  // policy/balance system.
  static const String leaveRequests = '/api/leave-requests';
  static const String teacherPenaltyOvertime = '/api/teacher-penalty-overtime';

  // ===== Student attendance / timetable =====
  static const String studentAttendance = '/api/student-attendance';
  static const String classTimetables = '/api/class-timetables';

  // ===== Assessments / progress =====
  static const String assessments = '/api/assessments';
  static const String unitUnlocks = '/api/unit-unlocks';
  static const String studentProgress = '/api/student-progress';
  static const String studentAssignments = '/api/student-assignments';

// In your api_constants.dart
static const String masterDashboard = '/api/master-dashboard'; // Replace with your exact backend route
  static const String masterStudentStats = '/api/master-dashboard/student-stats';
  static const String masterStaffStats = '/api/master-dashboard/staff-stats';
}