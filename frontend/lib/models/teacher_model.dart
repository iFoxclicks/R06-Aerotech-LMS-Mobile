// lib/models/teacher_model.dart

class TeacherPersonal {
  final String? dob;         // ISO "YYYY-MM-DD" or full timestamp
  final String? gender;
  final String? bloodGroup;
  final String? staffProfile; // path like "/uploads/staff/xyz.jpg"

  TeacherPersonal({
    this.dob,
    this.gender,
    this.bloodGroup,
    this.staffProfile,
  });

  factory TeacherPersonal.fromJson(Map<String, dynamic> json) => TeacherPersonal(
        dob: json['dob'] as String?,
        gender: json['gender'] as String?,
        bloodGroup: json['bloodGroup'] as String?,
        staffProfile: json['staffProfile'] as String?,
      );
}

class TeacherDocument {
  final String? name;
  final String? category;
  final String? type;
  final String? size;
  final String? filePath;
  final String? side;              // 'front' | 'back' for dual-sided docs
  final bool verified;
  final bool reuploadRequested;
  final String? reuploadReason;

  TeacherDocument({
    this.name,
    this.category,
    this.type,
    this.size,
    this.filePath,
    this.side,
    this.verified = false,
    this.reuploadRequested = false,
    this.reuploadReason,
  });

  factory TeacherDocument.fromJson(Map<String, dynamic> json) => TeacherDocument(
        name: json['name'] as String?,
        category: json['category'] as String?,
        type: json['type'] as String?,
        size: json['size'] as String?,
        filePath: json['filePath'] as String?,
        side: json['side'] as String?,
        verified: json['verified'] == true,
        reuploadRequested: json['reuploadRequested'] == true,
        reuploadReason: json['reuploadReason'] as String?,
      );
}

class Teacher {
  final String id;
  final String name;
  final String email;
  final String phone;
  final String dept;
  final String subject;
  final String status;
  final String? employeeId;
  final String? designation;
  final String? collegeId;
  final TeacherPersonal? personal;
  final List<TeacherDocument>? documents;

  Teacher({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.dept,
    required this.subject,
    required this.status,
    this.employeeId,
    this.designation,
    this.collegeId,
    this.personal,
    this.documents,
  });

  factory Teacher.fromJson(Map<String, dynamic> json) {
    return Teacher(
      id: json['_id'] ?? '',
      name: json['name'] ?? '',
      email: json['email'] ?? '',
      phone: json['phone'] ?? '',
      dept: json['department'] ?? json['dept'] ?? '',
      subject: json['subject'] ?? '',
      status: json['status'] ?? 'Active',
      employeeId: json['employeeId'] as String?,
      designation: json['designation'] as String?,
      collegeId: json['collegeId']?.toString(),
      personal: json['personal'] != null
          ? TeacherPersonal.fromJson(json['personal'] as Map<String, dynamic>)
          : null,
      documents: (json['documents'] as List?)
          ?.map((d) => TeacherDocument.fromJson(d as Map<String, dynamic>))
          .toList(),
    );
  }
}