class Director {
  final String id;
  final String name;
  final String email;
  final String phone;
  final String college;
  final String status;

  Director({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.college,
    required this.status,
  });

  factory Director.fromJson(Map<String, dynamic> json) {
    return Director(
      id: json['_id'] ?? '',
      name: json['name'] ?? '',
      email: json['email'] ?? '',
      phone: json['phone'] ?? '',
      college: json['college'] ?? json['collegeName'] ?? '',
      status: json['status'] ?? 'Active',
    );
  }
}