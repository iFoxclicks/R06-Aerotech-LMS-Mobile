class StudentAttendanceRow {
  final String id;       // student ID (matches your Student.id)
  final String name;
  final String roll;
  String status;         // 'Present' or 'Absent' – mutable for toggling

  StudentAttendanceRow({
    required this.id,
    required this.name,
    required this.roll,
    required this.status,
  });
}