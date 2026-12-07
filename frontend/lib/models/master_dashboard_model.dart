class MasterDashboardModel {
  final String? generatedAt;
  final PeopleData? people;
  final RevenueData? revenue;
  final StructureData? structure;
  final ApprovalsData? approvals;
  final Map<String, AttendanceDetail>? attendance;
  final PayrollData? payroll;
  final List<ProgrammeData>? programmes;
  final CrmData? crm;
  final AcademicsData? academics;
  final PlacementsData? placements;
  final List<ActivityData>? activity;

  MasterDashboardModel({
    this.generatedAt,
    this.people,
    this.revenue,
    this.structure,
    this.approvals,
    this.attendance,
    this.payroll,
    this.programmes,
    this.crm,
    this.academics,
    this.placements,
    this.activity,
  });

  factory MasterDashboardModel.fromJson(Map<String, dynamic> json) {
    return MasterDashboardModel(
      generatedAt: json['generatedAt'],
      people: json['people'] != null ? PeopleData.fromJson(json['people']) : null,
      revenue: json['revenue'] != null ? RevenueData.fromJson(json['revenue']) : null,
      structure: json['structure'] != null ? StructureData.fromJson(json['structure']) : null,
      approvals: json['approvals'] != null ? ApprovalsData.fromJson(json['approvals']) : null,
      attendance: json['attendance'] != null
          ? Map<String, AttendanceDetail>.from(json['attendance'].map(
              (key, value) => MapEntry(key, AttendanceDetail.fromJson(value))))
          : null,
      payroll: json['payroll'] != null ? PayrollData.fromJson(json['payroll']) : null,
      programmes: json['programmes'] != null
          ? (json['programmes'] as List).map((e) => ProgrammeData.fromJson(e)).toList()
          : [],
      crm: json['crm'] != null ? CrmData.fromJson(json['crm']) : null,
      academics: json['academics'] != null ? AcademicsData.fromJson(json['academics']) : null,
      placements: json['placements'] != null ? PlacementsData.fromJson(json['placements']) : null,
      activity: json['activity'] != null
          ? (json['activity'] as List).map((e) => ActivityData.fromJson(e)).toList()
          : [],
    );
  }
}

class PeopleData {
  final StudentData? students;
  final StaffData? staff;
  
  PeopleData({this.students, this.staff});
  factory PeopleData.fromJson(Map<String, dynamic> json) => PeopleData(
    students: json['students'] != null ? StudentData.fromJson(json['students']) : null,
    staff: json['staff'] != null ? StaffData.fromJson(json['staff']) : null,
  );
}

class StudentData {
  final int total;
  final int active;
  final int inactive;
  final int male;
  final int female;
  final int other;
  final int newThisMonth;
  
  StudentData({required this.total, required this.active, required this.inactive, required this.male, required this.female, required this.other, required this.newThisMonth});
  factory StudentData.fromJson(Map<String, dynamic> json) => StudentData(
    total: json['total'] ?? 0,
    active: json['active'] ?? 0,
    inactive: json['inactive'] ?? 0,
    male: json['male'] ?? 0,
    female: json['female'] ?? 0,
    other: json['other'] ?? 0,
    newThisMonth: json['newThisMonth'] ?? 0,
  );
}

class StaffData {
  final int total;
  final int active;
  final int inactive;
  final int newThisMonth;
  final List<DesignationData> byDesignation;
  
  StaffData({required this.total, required this.active, required this.inactive, required this.newThisMonth, required this.byDesignation});
  factory StaffData.fromJson(Map<String, dynamic> json) => StaffData(
    total: json['total'] ?? 0,
    active: json['active'] ?? 0,
    inactive: json['inactive'] ?? 0,
    newThisMonth: json['newThisMonth'] ?? 0,
    byDesignation: (json['byDesignation'] as List? ?? []).map((e) => DesignationData.fromJson(e)).toList(),
  );
}

class DesignationData {
  final String name;
  final int count;
  DesignationData({required this.name, required this.count});
  factory DesignationData.fromJson(Map<String, dynamic> json) => DesignationData(name: json['name'] ?? '', count: json['count'] ?? 0);
}

class RevenueData {
  final double totalCollected;
  final double totalBilled;
  final double outstanding;
  final double collectionRate;
  final double mtd;
  final double lastMonth;
  final double? deltaPct;
  final int receiptCount;
  final List<MonthlyRevenue> monthly;
  final List<FeeType> byType;
  
  RevenueData({required this.totalCollected, required this.totalBilled, required this.outstanding, required this.collectionRate, required this.mtd, required this.lastMonth, this.deltaPct, required this.receiptCount, required this.monthly, required this.byType});
  factory RevenueData.fromJson(Map<String, dynamic> json) => RevenueData(
    totalCollected: (json['totalCollected'] ?? 0).toDouble(),
    totalBilled: (json['totalBilled'] ?? 0).toDouble(),
    outstanding: (json['outstanding'] ?? 0).toDouble(),
    collectionRate: (json['collectionRate'] ?? 0).toDouble(),
    mtd: (json['mtd'] ?? 0).toDouble(),
    lastMonth: (json['lastMonth'] ?? 0).toDouble(),
    deltaPct: (json['deltaPct'] as num?)?.toDouble(),
    receiptCount: json['receiptCount'] ?? 0,
    monthly: (json['monthly'] as List? ?? []).map((e) => MonthlyRevenue.fromJson(e)).toList(),
    byType: (json['byType'] as List? ?? []).map((e) => FeeType.fromJson(e)).toList(),
  );
}

class MonthlyRevenue {
  final String label;
  final int year;
  final double collected;
  MonthlyRevenue({required this.label, required this.year, required this.collected});
  factory MonthlyRevenue.fromJson(Map<String, dynamic> json) => MonthlyRevenue(label: json['label'] ?? '', year: json['year'] ?? 0, collected: (json['collected'] ?? 0).toDouble());
}

class FeeType {
  final String name;
  final double total;
  FeeType({required this.name, required this.total});
  factory FeeType.fromJson(Map<String, dynamic> json) => FeeType(name: json['name'] ?? '', total: (json['total'] ?? 0).toDouble());
}

class ApprovalsData {
  final int feeReceipts;
  final int studentLeaves;
  final int staffLeaves;
  final int staffPermissions;
  final int assignments;
  
  ApprovalsData({required this.feeReceipts, required this.studentLeaves, required this.staffLeaves, required this.staffPermissions, required this.assignments});
  factory ApprovalsData.fromJson(Map<String, dynamic> json) => ApprovalsData(
    feeReceipts: json['feeReceipts'] ?? 0,
    studentLeaves: json['studentLeaves'] ?? 0,
    staffLeaves: json['staffLeaves'] ?? 0,
    staffPermissions: json['staffPermissions'] ?? 0,
    assignments: json['assignments'] ?? 0,
  );
}

class AttendanceDetail {
  final List<AttendanceDay> days;
  final AttendanceDay? latest;
  final double avg7;
  
  AttendanceDetail({required this.days, this.latest, required this.avg7});
  factory AttendanceDetail.fromJson(Map<String, dynamic> json) => AttendanceDetail(
    days: (json['days'] as List? ?? []).map((e) => AttendanceDay.fromJson(e)).toList(),
    latest: json['latest'] != null ? AttendanceDay.fromJson(json['latest']) : null,
    avg7: (json['avg7'] ?? 0).toDouble(),
  );
}

class AttendanceDay {
  final String date;
  final double? rate;
  final int? present;
  final int? absent;
  
  AttendanceDay({required this.date, this.rate, this.present, this.absent});
  factory AttendanceDay.fromJson(Map<String, dynamic> json) => AttendanceDay(
    date: json['date'] ?? '',
    rate: (json['rate'] as num?)?.toDouble(),
    present: json['present'],
    absent: json['absent'],
  );
}

class PayrollData {
  final PayrollCurrent? current;
  final List<PayrollMonth> months;
  
  PayrollData({this.current, required this.months});
  factory PayrollData.fromJson(Map<String, dynamic> json) => PayrollData(
    current: json['current'] != null ? PayrollCurrent.fromJson(json['current']) : null,
    months: (json['months'] as List? ?? []).map((e) => PayrollMonth.fromJson(e)).toList(),
  );
}

class PayrollCurrent {
  final String key;
  final String label;
  final double net;
  final double paid;
  final double pending;
  final int count;
  final int paidCount;
  final double paidRate;
  
  PayrollCurrent({required this.key, required this.label, required this.net, required this.paid, required this.pending, required this.count, required this.paidCount, required this.paidRate});
  factory PayrollCurrent.fromJson(Map<String, dynamic> json) => PayrollCurrent(
    key: json['key'] ?? '', label: json['label'] ?? '', net: (json['net'] ?? 0).toDouble(),
    paid: (json['paid'] ?? 0).toDouble(), pending: (json['pending'] ?? 0).toDouble(),
    count: json['count'] ?? 0, paidCount: json['paidCount'] ?? 0, paidRate: (json['paidRate'] ?? 0).toDouble(),
  );
}

class PayrollMonth {
  final String key;
  final String label;
  final double net;
  PayrollMonth({required this.key, required this.label, required this.net});
  factory PayrollMonth.fromJson(Map<String, dynamic> json) => PayrollMonth(key: json['key'] ?? '', label: json['label'] ?? '', net: (json['net'] ?? 0).toDouble());
}

class ProgrammeData {
  final String name;
  final int students;
  ProgrammeData({required this.name, required this.students});
  factory ProgrammeData.fromJson(Map<String, dynamic> json) => ProgrammeData(name: json['name'] ?? '', students: json['students'] ?? 0);
}

class CrmData {
  final int total;
  final int open;
  final double conversion;
  final List<CrmStatus> byStatus;
  
  CrmData({required this.total, required this.open, required this.conversion, required this.byStatus});
  factory CrmData.fromJson(Map<String, dynamic> json) => CrmData(
    total: json['total'] ?? 0, open: json['open'] ?? 0, conversion: (json['conversion'] ?? 0).toDouble(),
    byStatus: (json['byStatus'] as List? ?? []).map((e) => CrmStatus.fromJson(e)).toList(),
  );
}

class CrmStatus {
  final String name;
  final int count;
  CrmStatus({required this.name, required this.count});
  factory CrmStatus.fromJson(Map<String, dynamic> json) => CrmStatus(name: json['name'] ?? '', count: json['count'] ?? 0);
}

class AcademicsData {
  final AcademicProgress progress;
  final int courses;
  final int manuals;
  final AssessmentsData assessments;
  final AssignmentsData assignments;
  
  AcademicsData({required this.progress, required this.courses, required this.manuals, required this.assessments, required this.assignments});
  factory AcademicsData.fromJson(Map<String, dynamic> json) => AcademicsData(
    progress: AcademicProgress.fromJson(json['progress'] ?? {}),
    courses: json['courses'] ?? 0, manuals: json['manuals'] ?? 0,
    assessments: AssessmentsData.fromJson(json['assessments'] ?? {}),
    assignments: AssignmentsData.fromJson(json['assignments'] ?? {}),
  );
}

class AcademicProgress {
  final double avg;
  final int tracked;
  final int completed;
  AcademicProgress({required this.avg, required this.tracked, required this.completed});
  factory AcademicProgress.fromJson(Map<String, dynamic> json) => AcademicProgress(
    avg: (json['avg'] ?? 0).toDouble(), tracked: json['tracked'] ?? 0, completed: json['completed'] ?? 0,
  );
}

class AssessmentsData {
  final int published;
  final int draft;
  AssessmentsData({required this.published, required this.draft});
  factory AssessmentsData.fromJson(Map<String, dynamic> json) => AssessmentsData(published: json['published'] ?? 0, draft: json['draft'] ?? 0);
}

class AssignmentsData {
  final int submitted;
  final int approved;
  final int rejected;
  final int correction;
  AssignmentsData({required this.submitted, required this.approved, required this.rejected, required this.correction});
  factory AssignmentsData.fromJson(Map<String, dynamic> json) => AssignmentsData(
    submitted: json['submitted'] ?? 0, approved: json['approved'] ?? 0, rejected: json['rejected'] ?? 0, correction: json['correction'] ?? 0,
  );
}

class PlacementsData {
  final int placed;
  final int eligible;
  final int offers;
  final int companies;
  final double avgPackageLpa;
  final List<RecruiterData> recruiters;
  
  PlacementsData({required this.placed, required this.eligible, required this.offers, required this.companies, required this.avgPackageLpa, required this.recruiters});
  factory PlacementsData.fromJson(Map<String, dynamic> json) => PlacementsData(
    placed: json['placed'] ?? 0, eligible: json['eligible'] ?? 0, offers: json['offers'] ?? 0, companies: json['companies'] ?? 0,
    avgPackageLpa: (json['avgPackageLpa'] ?? 0).toDouble(),
    recruiters: (json['recruiters'] as List? ?? []).map((e) => RecruiterData.fromJson(e)).toList(),
  );
}

class RecruiterData {
  final String name;
  final int offers;
  RecruiterData({required this.name, required this.offers});
  factory RecruiterData.fromJson(Map<String, dynamic> json) => RecruiterData(name: json['name'] ?? '', offers: json['offers'] ?? 0);
}

class ActivityData {
  final String id;
  final String type;
  final String title;
  final String time;
  ActivityData({required this.id, required this.type, required this.title, required this.time});
  factory ActivityData.fromJson(Map<String, dynamic> json) => ActivityData(
    id: json['id'] ?? '', type: json['type'] ?? '', title: json['title'] ?? '', time: json['time'] ?? '',
  );
}

class StructureData {
  final int branches;
  final int departments;
  StructureData({required this.branches, required this.departments});
  factory StructureData.fromJson(Map<String, dynamic> json) => StructureData(
    branches: json['branches'] ?? 0, departments: json['departments'] ?? 0,
  );
}