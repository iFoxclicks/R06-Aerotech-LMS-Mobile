/// All dummy/sample data for the frontend-only build.
/// Mirrors the shapes used in the web app's src/data/dummyData.js
/// so both surfaces show consistent sample content.
library dummy_data;

class College {
  final String name, city, director, plan, status;
  final int students, staff;
  const College(this.name, this.city, this.director, this.plan, this.status,
      this.students, this.staff);
}

const colleges = [
  College('R06 Arts College', 'Chennai', 'Dr. Anand Rajan', 'Enterprise', 'Active', 1240, 86),
  College('St. Xavier Institute', 'Coimbatore', 'Dr. Lavanya Iyer', 'Enterprise', 'Active', 980, 64),
  College('Meridian University', 'Madurai', 'Dr. Karthik Subramaniam', 'Standard', 'Active', 1980, 132),
  College('Aerotech College of Engg.', 'Chennai', 'Dr. Priya Ramesh', 'Enterprise', 'Active', 1680, 110),
];

class Teacher {
  final String name, dept, subject, status, phone, email;
  const Teacher(this.name, this.dept, this.subject, this.status, this.phone, this.email);
}

const teachers = [
  Teacher('Dr. Meera Krishnan', 'Aerospace Engg.', 'Aircraft Structures & Materials', 'Active', '+91 98410 22301', 'meera.k@r06.edu'),
  Teacher('Prof. Arvind Bose', 'Computer Science', 'Data Structures & Algorithms', 'Active', '+91 98410 22302', 'arvind.b@r06.edu'),
  Teacher('Dr. Kavya Nair', 'Mechanical Engg.', 'Thermodynamics', 'Active', '+91 98410 22303', 'kavya.n@r06.edu'),
  Teacher('Prof. Suresh Iyer', 'Aerospace Engg.', 'Propulsion Systems', 'On Leave', '+91 98410 22304', 'suresh.i@r06.edu'),
  Teacher('Dr. Nithya Raghavan', 'Computer Science', 'Operating Systems', 'Active', '+91 98410 22305', 'nithya.r@r06.edu'),
];

class Student {
  final String name, roll, dept, semester, status, cgpa, attendance;
  const Student(this.name, this.roll, this.dept, this.semester, this.status, this.cgpa, this.attendance);
}

const students = [
  Student('Sneha Varma', 'AE21B045', 'Aerospace Engg.', 'Semester 5', 'At Risk', '6.8', '76%'),
  Student('Priya Natarajan', 'AE21B012', 'Aerospace Engg.', 'Semester 5', 'Good Standing', '8.9', '95%'),
  Student('Rahul Menon', 'AE21B078', 'Aerospace Engg.', 'Semester 5', 'Flagged', '7.2', '82%'),
  Student('Kiran Kumar', 'AE21B033', 'Aerospace Engg.', 'Semester 5', 'Good Standing', '8.1', '91%'),
  Student('Divya Sundaram', 'AE21B056', 'Aerospace Engg.', 'Semester 5', 'Good Standing', '9.0', '97%'),
  Student('Ashwin Prakash', 'AE21B061', 'Aerospace Engg.', 'Semester 5', 'Good Standing', '7.6', '88%'),
];

class Subject {
  final String code, name, semester, teacher;
  final int units, studentsCount;
  const Subject(this.code, this.name, this.semester, this.teacher, this.units, this.studentsCount);
}

const subjects = [
  Subject('AE301', 'Aircraft Structures & Materials', 'Semester 5', 'Dr. Meera Krishnan', 6, 62),
  Subject('AE305', 'Propulsion Systems', 'Semester 5', 'Prof. Suresh Iyer', 5, 62),
  Subject('CS201', 'Data Structures & Algorithms', 'Semester 3', 'Prof. Arvind Bose', 6, 74),
  Subject('CS305', 'Operating Systems', 'Semester 5', 'Dr. Nithya Raghavan', 5, 58),
];

class Unit {
  final String title, status;
  final int videoMins;
  const Unit(this.title, this.videoMins, this.status);
}

const units = [
  Unit('Unit 1 — Introduction to Stress & Strain', 42, 'Published'),
  Unit('Unit 2 — Beams & Bending Moments', 55, 'Published'),
  Unit('Unit 3 — Torsion of Shafts', 38, 'Published'),
  Unit('Unit 4 — Composite Materials', 47, 'Draft'),
  Unit('Unit 5 — Fatigue & Fracture', 33, 'Locked'),
];

class Assessment {
  final String title, type, questions, duration, attempts, avgScore;
  const Assessment(this.title, this.type, this.questions, this.duration, this.attempts, this.avgScore);
}

const assessments = [
  Assessment('Unit 1 — Stress & Strain Quiz', 'MCQ', '20', '25 min', '186', '78%'),
  Assessment('Unit 2 — Beams Assessment', 'Mixed', '25', '35 min', '164', '71%'),
  Assessment('Unit 3 — Torsion Test', 'MCQ', '15', '20 min', '158', '84%'),
];

class Assignment {
  final String student, title, status, submitted;
  final int aiScore;
  final bool flagged;
  const Assignment(this.student, this.title, this.status, this.submitted, this.aiScore, this.flagged);
}

const assignments = [
  Assignment('Sneha Varma', 'Stress Analysis Report', 'In Review', '2 days ago', 82, false),
  Assignment('Rahul Menon', 'Beam Deflection Calculation', 'Flagged', '3 days ago', 74, true),
  Assignment('Kiran Kumar', 'Torsion Lab Report', 'In Review', '1 day ago', 91, false),
  Assignment('Divya Sundaram', 'Composite Materials Essay', 'Approved', '5 days ago', 88, false),
];

class LeaveRequest {
  final String name, role, type, dates, status;
  const LeaveRequest(this.name, this.role, this.type, this.dates, this.status);
}

const leaveRequests = [
  LeaveRequest('Sneha Varma', 'Student', 'Medical Leave', '24–26 Jul 2026', 'Pending'),
  LeaveRequest('Rahul Menon', 'Student', 'Casual Leave', '29 Jul 2026', 'Approved'),
  LeaveRequest('Dr. Meera Krishnan', 'Teacher', 'Casual Leave', '30 Jul 2026', 'Pending'),
  LeaveRequest('Prof. Arvind Bose', 'Teacher', 'Substitution — Sick Leave', '25 Jul 2026', 'Pending'),
];

class Notif {
  final String title, time;
  final bool unread;
  const Notif(this.title, this.time, this.unread);
}

const notifications = [
  Notif('New assignment submitted by Sneha Varma', '10 min ago', true),
  Notif('Leave request awaiting your approval', '1 hr ago', true),
  Notif('Assessment results published for Unit 2', '3 hrs ago', false),
  Notif('Payroll processed for July 2026', 'Yesterday', false),
];

class PayrollRow {
  final String name, dept, basic, netPay, status;
  const PayrollRow(this.name, this.dept, this.basic, this.netPay, this.status);
}

const payroll = [
  PayrollRow('Dr. Meera Krishnan', 'Aerospace Engg.', '₹68,000', '₹61,200', 'Processed'),
  PayrollRow('Prof. Arvind Bose', 'Computer Science', '₹62,000', '₹55,900', 'Processed'),
  PayrollRow('Dr. Kavya Nair', 'Mechanical Engg.', '₹64,500', '₹58,300', 'Pending'),
];

class Placement {
  final String student, company, role, package, status;
  const Placement(this.student, this.company, this.role, this.package, this.status);
}

const placements = [
  Placement('Divya Sundaram', 'HAL Aerospace', 'Design Engineer', '₹9.2 LPA', 'Offer Released'),
  Placement('Kiran Kumar', 'TCS', 'Systems Analyst', '₹5.8 LPA', 'Joined'),
  Placement('Ashwin Prakash', 'Boeing India', 'Structures Engineer', '₹11.4 LPA', 'In Process'),
];

class HourlyAttendanceRow {
  final String staff, hour, subject, className, status;
  const HourlyAttendanceRow(this.staff, this.hour, this.subject, this.className, this.status);
}

const hourlyAttendance = [
  HourlyAttendanceRow('Dr. Meera Krishnan', '09:00 – 10:00', 'Aircraft Structures', 'AE-5A', 'Present'),
  HourlyAttendanceRow('Prof. Arvind Bose', '10:00 – 11:00', 'Data Structures', 'CS-3B', 'Present'),
  HourlyAttendanceRow('Dr. Kavya Nair', '11:00 – 12:00', 'Thermodynamics', 'ME-4A', 'Missed Punch'),
  HourlyAttendanceRow('Prof. Suresh Iyer', '12:00 – 13:00', 'Propulsion Systems', 'AE-5B', 'Present'),
];

class Director {
  final String name, college, email, phone;
  const Director(this.name, this.college, this.email, this.phone);
}

const directors = [
  Director('Dr. Anand Rajan', 'R06 Arts College', 'anand.rajan@r06.edu', '+91 98400 11001'),
  Director('Dr. Lavanya Iyer', 'St. Xavier Institute', 'lavanya.iyer@r06.edu', '+91 98400 11002'),
  Director('Dr. Karthik Subramaniam', 'Meridian University', 'karthik.s@r06.edu', '+91 98400 11003'),
];

/// My today's timetable — used for teacher's own hourly attendance flow.
class TimetableSlot {
  final String periodId;  // <-- ADDED
  final String hour, subject, className, room;
  String status; // Not Marked / Present / Missed

  // Real system IDs needed to save STUDENT attendance against this period
  // via the backend's bulk-mark endpoint. These are null for the dummy/demo
  // timetable below — they only get populated once the timetable is loaded
  // from the real /api/class-timetables API instead of this hardcoded list.
  final String? classId;
  final String? collegeId;
  final String? branchId;
  final String? departmentId;
  final String? batchId;
  final String? sectionId;
  final String? subjectId;
  final int? yearNumber;
  final String? semesterLabel;

  TimetableSlot({
    required this.periodId,  // <-- required
    required this.hour,
    required this.subject,
    required this.className,
    required this.room,
    required this.status,
    this.classId,
    this.collegeId,
    this.branchId,
    this.departmentId,
    this.batchId,
    this.sectionId,
    this.subjectId,
    this.yearNumber,
    this.semesterLabel,
  });
}

final myTimetableToday = [
  TimetableSlot(
    periodId: 'period_1',
    hour: '09:00 – 10:00',
    subject: 'Aircraft Structures & Materials',
    className: 'AE-5A',
    room: 'Room AE-201',
    status: 'Present',
  ),
  TimetableSlot(
    periodId: 'period_2',
    hour: '10:00 – 11:00',
    subject: 'Aircraft Structures & Materials',
    className: 'AE-5B',
    room: 'Room AE-202',
    status: 'Present',
  ),
  TimetableSlot(
    periodId: 'period_3',
    hour: '11:15 – 12:15',
    subject: 'Propulsion Systems (Substitute)',
    className: 'AE-5C',
    room: 'Room AE-105',
    status: 'Not Marked',
  ),
  TimetableSlot(
    periodId: 'period_4',
    hour: '13:15 – 14:15',
    subject: 'Aircraft Structures & Materials',
    className: 'AE-5A',
    room: 'Room AE-201',
    status: 'Not Marked',
  ),
  TimetableSlot(
    periodId: 'period_5',
    hour: '14:15 – 15:15',
    subject: 'Free Period / Prep',
    className: '—',
    room: '—',
    status: 'Not Marked',
  ),
];

// =====================================================================
// REMOVED: duplicate StudentAttendanceRow and classAttendanceRoster()
// They now exist in models/student_attendance_row.dart
// =====================================================================

class StudentMaterial {
  final String title, type, size;
  const StudentMaterial(this.title, this.type, this.size);
}

const studentMaterials = [
  StudentMaterial('Unit 1 — Stress & Strain Notes.pdf', 'PDF', '2.4 MB'),
  StudentMaterial('Unit 1 — Lecture Recording', 'Video · 42 min', ''),
  StudentMaterial('Unit 2 — Beams & Bending PPT.pdf', 'PDF', '5.1 MB'),
  StudentMaterial('Reference — Aircraft Materials Handbook.pdf', 'PDF', '11.8 MB'),
];

class StudentAssignmentRow {
  final String title, subject, dueDate, status;
  const StudentAssignmentRow(this.title, this.subject, this.dueDate, this.status);
}

const studentAssignments = [
  StudentAssignmentRow('Stress Analysis Report', 'Aircraft Structures', '26 Jul 2026', 'Submitted'),
  StudentAssignmentRow('Beam Deflection Calculation', 'Aircraft Structures', '02 Aug 2026', 'Pending'),
  StudentAssignmentRow('Thermo Lab Worksheet', 'Thermodynamics', '30 Jul 2026', 'Approved'),
];

class TimelineItem {
  final String hour, subject, room;
  const TimelineItem(this.hour, this.subject, this.room);
}

const studentTimetableToday = [
  TimelineItem('09:00 – 10:00', 'Aircraft Structures & Materials', 'AE-201'),
  TimelineItem('10:00 – 11:00', 'Propulsion Systems', 'AE-105'),
  TimelineItem('11:15 – 12:15', 'Thermodynamics', 'ME-301'),
  TimelineItem('13:15 – 14:15', 'Data Structures Lab', 'CS-Lab 2'),
];