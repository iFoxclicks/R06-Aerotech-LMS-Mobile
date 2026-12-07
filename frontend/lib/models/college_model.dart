class College {
  final String id;
  final String name;
  final String? legalName;
  final String type;
  final String affiliation;
  final String headOfficeCity;
  final String headOfficeState;
  final String headOfficePinCode;
  final String status;
  final String? directorId;
  final String? directorName;
  final int studentCount;
  final int staffCount;
  final String? courseId;
  final String? createdAt;
  final List<dynamic> branches;

  // Computed getters for dashboard compatibility
  String get city => headOfficeCity;
  int get students => studentCount;
  int get staff => staffCount;

  College({
    required this.id,
    required this.name,
    this.legalName,
    required this.type,
    required this.affiliation,
    required this.headOfficeCity,
    required this.headOfficeState,
    required this.headOfficePinCode,
    required this.status,
    this.directorId,
    this.directorName,
    this.courseId,
    this.createdAt,
    this.branches = const [],
    this.studentCount = 0,
    this.staffCount = 0,
  });

  factory College.fromJson(Map<String, dynamic> json) {
    // GET /api/colleges populates directorId (object with userId.name);
    // other endpoints return a bare id string.
    final dir = json['directorId'];
    String? dirId;
    String? dirName;
    if (dir is Map) {
      dirId = dir['_id']?.toString();
      final u = dir['userId'];
      dirName = (u is Map ? u['name'] : null)?.toString();
    } else {
      dirId = dir?.toString();
    }
    return College(
      id: json['_id'] ?? '',
      name: json['name'] ?? '',
      legalName: json['legalName'],
      type: json['type'] ?? '',
      affiliation: json['affiliation'] ?? '',
      headOfficeCity: json['headOfficeCity'] ?? '',
      headOfficeState: json['headOfficeState'] ?? '',
      headOfficePinCode: json['headOfficePinCode'] ?? '',
      status: json['status'] ?? 'Inactive',
      directorId: dirId,
      directorName: dirName,
      courseId: json['courseId']?.toString(),
      createdAt: json['createdAt']?.toString(),
      branches: json['branches'] ?? [],
      studentCount: (json['studentCount'] as num?)?.toInt() ?? 0,
      staffCount: (json['staffCount'] as num?)?.toInt() ?? 0,
    );
  }
}