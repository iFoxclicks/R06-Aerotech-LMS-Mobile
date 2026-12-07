class Student {
  final String id;
  final String name;
  final String email;
  final String phone;
  final String roll;
  final String dept;
  final String status;
  final String attendance;
  final String cgpa;
  final List<dynamic>? documents; // <-- ADDED THIS

  Student({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.roll,
    required this.dept,
    required this.status,
    required this.attendance,
    required this.cgpa,
    this.documents, // <-- ADDED THIS
  });

  factory Student.fromJson(Map<String, dynamic> json) {
    return Student(
      id: json['_id'] ?? '',
      name: json['name'] ?? '',
      email: json['email'] ?? '',
      phone: json['phone'] ?? '',
      roll: json['roll'] ?? json['rollNumber'] ?? '',
      dept: json['department'] ?? json['dept'] ?? '',
      status: json['status'] ?? 'Active',
      attendance: json['attendance'] ?? '0%',
      cgpa: json['cgpa']?.toString() ?? '0.0',
      documents: json['documents'] ?? [], // <-- ADDED THIS
    );
  }
}