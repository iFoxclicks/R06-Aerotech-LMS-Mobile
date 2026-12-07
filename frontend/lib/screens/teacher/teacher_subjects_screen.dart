import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../services/teacher_api.dart';
import '../../services/teacher_timetable_service.dart';
import 'teacher_material_screens.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

class TeacherSubjectsScreen extends StatefulWidget {
  const TeacherSubjectsScreen({super.key});

  @override
  State<TeacherSubjectsScreen> createState() => _TeacherSubjectsScreenState();
}

class _TeacherSubjectsScreenState extends State<TeacherSubjectsScreen> {
  bool _isLoading = true;
  List<Map<String, dynamic>> _subjects = [];
  String? _error;
  String? _resolvedTeacherId;

  @override
  void initState() {
    super.initState();
    _fetchSubjects();
  }

  Future<void> _fetchSubjects() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final auth = context.read<AuthState>();

      // 1. Resolve the teacherId
      String? teacherId = auth.teacherId ?? auth.user?['teacherId']?.toString();

      if (teacherId == null || teacherId.isEmpty) {
        final userId = auth.user?['id']?.toString() ?? '';
        if (userId.isEmpty) throw Exception('User ID not found.');

        teacherId = await ApiService.getTeacherByUserId(userId);
        if (teacherId == null || teacherId.isEmpty) {
          throw Exception('Teacher profile not found.');
        }
      }

      _resolvedTeacherId = teacherId;

      // 2. Fetch the raw teacher record
      final rawTeacher = await ApiService.getTeacherRaw(teacherId);
      if (rawTeacher == null) throw Exception('Failed to load teacher data');

      // 3. Extract unique subjects from ALL possible sources
      final Set<String> uniqueSubjects = {};

      if (rawTeacher['subjectsTaught'] is List) {
        for (var sub in rawTeacher['subjectsTaught']) {
          if (sub != null && sub.toString().trim().isNotEmpty) {
            uniqueSubjects.add(sub.toString().trim());
          }
        }
      }

      if (rawTeacher['teachingAssignments'] is List) {
        for (var assign in rawTeacher['teachingAssignments']) {
          if (assign['subject'] != null &&
              assign['subject'].toString().trim().isNotEmpty) {
            uniqueSubjects.add(assign['subject'].toString().trim());
          }
        }
      }

      if (rawTeacher['timetableHistory'] is List) {
        for (var entry in rawTeacher['timetableHistory']) {
          if (entry['slots'] is List) {
            for (var slot in entry['slots']) {
              if (slot['subject'] != null &&
                  slot['subject'].toString().trim().isNotEmpty) {
                uniqueSubjects.add(slot['subject'].toString().trim());
              }
            }
          }
        }
      }

      if (uniqueSubjects.isEmpty) {
        final todaySlots = await TeacherTimetableService.getTodaySlots(teacherId);
        for (var slot in todaySlots) {
          if (slot.subject.trim().isNotEmpty) {
            uniqueSubjects.add(slot.subject.trim());
          }
        }
      }

      // 4. Build the display list matching with curriculum
      String norm(String v) => v.trim().toLowerCase();
      final Map<String, Map<String, dynamic>> curriculum = {};
      try {
        for (final m in await TeacherApi.getMySubjects()) {
          curriculum.putIfAbsent(norm('${m['name']}'), () => m);
        }
      } catch (e) {
        debugPrint('⚠️ my-subjects unavailable: $e');
      }

      final List<Map<String, dynamic>> parsedSubjects = [];
      for (var subName in uniqueSubjects) {
        final match = curriculum[norm(subName)];
        parsedSubjects.add({
          'subject': subName,
          'className': match?['classLabel'] ?? 'Assigned',
          'room': '—',
          'match': match, // null when not in the course curriculum yet
        });
      }

      if (!mounted) return;
      setState(() {
        _subjects = parsedSubjects;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('❌ ERROR: $e');
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Map<String, dynamic>? _curriculumOf(Map<String, dynamic> sub) {
    final m = sub['match'];
    if (m is Map && m['subjectId'] != null && m['courseId'] != null) {
      return Map<String, dynamic>.from(m);
    }
    return null;
  }

  Future<void> _uploadMaterial(Map<String, dynamic> sub) async {
    final subject = _curriculumOf(sub);
    if (subject == null) return;
    final msg = await showUploadMaterialSheet(context, subject: subject);
    if (msg != null && mounted) {
      toast(context, msg);
      _fetchSubjects(); 
    }
  }

  Future<void> _manageUnits(Map<String, dynamic> sub) async {
    final subject = _curriculumOf(sub);
    if (subject == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
          builder: (_) => TeacherSubjectUnitsScreen(subject: subject)),
    );
    if (mounted) _fetchSubjects();
  }

  // Opens the bottom sheet to add a new subject
  void _showAddSubjectDialog() {
    if (_resolvedTeacherId == null || _resolvedTeacherId!.isEmpty) {
      toast(context, 'Cannot add subject: Teacher ID not resolved.', success: false);
      return;
    }

    final subjectController = TextEditingController();
    final classController = TextEditingController();
    final roomController = TextEditingController();
    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(kRadiusXl)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
                left: 16,
                right: 16,
                top: 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Add New Subject', style: AppTheme.display(size: 18)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: subjectController,
                    decoration: InputDecoration(
                      labelText: 'Subject Name',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(kRadiusMd)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: classController,
                    decoration: InputDecoration(
                      labelText: 'Class / Section (Optional)',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(kRadiusMd)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: roomController,
                    decoration: InputDecoration(
                      labelText: 'Room (Optional)',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(kRadiusMd)),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: isSaving
                        ? const Center(child: CircularProgressIndicator())
                        : AppButton(
                            label: 'Save Subject',
                            onPressed: () async {
                              if (subjectController.text.trim().isEmpty) {
                                toast(context, 'Please enter a subject name',
                                    success: false);
                                return;
                              }

                              setModalState(() => isSaving = true);

                              final success = await ApiService.addTeacherSubject(
                                teacherId: _resolvedTeacherId!,
                                subject: subjectController.text.trim(),
                                className: classController.text.trim().isEmpty
                                    ? null
                                    : classController.text.trim(),
                                room: roomController.text.trim().isEmpty
                                    ? null
                                    : roomController.text.trim(),
                              );

                              if (context.mounted) {
                                Navigator.pop(context);
                                if (success) {
                                  toast(context, 'Subject added successfully!',
                                      success: true);
                                  _fetchSubjects();
                                } else {
                                  toast(context, 'Failed to add subject.',
                                      success: false);
                                }
                              }
                            },
                          ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'TEACHING',
            style: AppTheme.body(
                size: 11,
                color: AppColors.gold600,
                weight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            'My Subjects',
            style: AppTheme.display(size: 24, weight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            'Subjects allocated to you this semester.',
            style: AppTheme.body(size: 13, color: AppColors.ink500),
          ),
        ],
      ),
    );
  }

  Widget _buildSubjectCard(Map<String, dynamic> sub) {
    final match = sub['match'];
    final isMatched = match != null;
    final units = (match?['units'] as List?)?.length ?? 0;

    // Real values from GET /api/teachers/my-subjects (same fields the web card shows).
    // Nothing is hard-coded: if the subject isn't in the curriculum yet, the
    // missing pieces are simply left out.
    final code = (match?['code'] ?? '').toString();
    final semesterLabel = (match?['semesterLabel'] ?? '').toString();
    final students = match?['students'];
    final classInfo = (match?['classLabel'] ?? '').toString();
    final courseName = (match?['courseName'] ?? '').toString();
    final semesterLine = [
      if (semesterLabel.isNotEmpty) semesterLabel,
      if (students != null) '$students students',
    ].join(' · ');

    return AppCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (code.isNotEmpty)
                        Text(code,
                            style: AppTheme.mono(size: 11, color: AppColors.gold600)),
                      Text(
                        sub['subject'],
                        style: AppTheme.display(size: 15, weight: FontWeight.w700),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Container(
                  margin: const EdgeInsets.only(left: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.gold100,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$units units',
                    style: AppTheme.body(size: 10, color: AppColors.gold600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (semesterLine.isNotEmpty)
              Text(
                semesterLine,
                style: AppTheme.body(size: 12, color: AppColors.ink500),
              ),
            if (courseName.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                courseName,
                style: AppTheme.body(size: 12, color: AppColors.ink500),
              ),
            ],
            if (classInfo.isNotEmpty && classInfo != 'Assigned') ...[
              const SizedBox(height: 2),
              Text(
                classInfo,
                style: AppTheme.body(size: 11.5, color: AppColors.ink400),
              ),
            ],
            
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Opacity(
                    opacity: isMatched ? 1.0 : 0.5, // Faded look for disabled state
                    child: AppButton(
                      label: 'Upload Material',
                      icon: Icons.upload_file_rounded,
                      variant: AppBtnVariant.secondary,
                      small: true,
                      onPressed: isMatched ? () => _uploadMaterial(sub) : null,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Opacity(
                    opacity: isMatched ? 1.0 : 0.5,
                    child: AppButton(
                      label: 'Manage Units',
                      icon: Icons.settings_rounded,
                      variant: AppBtnVariant.secondary,
                      small: true,
                      onPressed: isMatched ? () => _manageUnits(sub) : null,
                    ),
                  ),
                ),
              ],
            ),
            if (!isMatched) ...[
              const SizedBox(height: 12),
              Text(
                'Not found in the course curriculum yet — ask the master to add it in Course Builder.',
                style: AppTheme.body(size: 11, color: AppColors.ink500),
              ),
            ]
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface100),
      body: SafeArea(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.error_outline,
                            color: AppColors.signalRed, size: 48),
                        const SizedBox(height: 12),
                        Text('Error loading subjects',
                            style: AppTheme.display(size: 16)),
                        Text(
                          _error!,
                          style:
                              AppTheme.body(size: 12, color: AppColors.ink500),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton(
                            onPressed: _fetchSubjects, child: const Text('Retry')),
                      ],
                    ),
                  )
                : _subjects.isEmpty
                    ? RefreshIndicator(
                        onRefresh: _fetchSubjects,
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.only(bottom: 96),
                          children: [
                            _buildHeader(),
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 24),
                              child: EmptyState(
                                icon: Icons.menu_book_rounded,
                                title: 'No subjects assigned',
                                subtitle:
                                    'Subjects allocated to you this semester will appear here. Tap Add Subject to add one yourself.',
                              ),
                            ),
                          ],
                        ),
                      )
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          // Responsive grid: 2 columns on wider screens (web/tablet), 1 on mobile
                          int crossAxisCount = constraints.maxWidth > 850 ? 2 : 1;

                          return RefreshIndicator(
                            onRefresh: _fetchSubjects,
                            child: CustomScrollView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            slivers: [
                              SliverToBoxAdapter(child: _buildHeader()),
                              SliverPadding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 24, vertical: 8),
                                sliver: crossAxisCount == 1
                                    ? SliverList(
                                        delegate: SliverChildBuilderDelegate(
                                          (context, index) => Padding(
                                            padding: const EdgeInsets.only(
                                                bottom: 16),
                                            child: _buildSubjectCard(
                                                _subjects[index]),
                                          ),
                                          childCount: _subjects.length,
                                        ),
                                      )
                                    : SliverGrid(
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: crossAxisCount,
                                    crossAxisSpacing: 16,
                                    mainAxisSpacing: 16,
                                    // Fixed height to mimic the web layout 
                                    mainAxisExtent: _getCardHeight(crossAxisCount),
                                  ),
                                  delegate: SliverChildBuilderDelegate(
                                    (context, index) =>
                                        _buildSubjectCard(_subjects[index]),
                                    childCount: _subjects.length,
                                  ),
                                ),
                              ),
                              const SliverToBoxAdapter(
                                  child: SizedBox(height: 80)), // Space for FAB
                            ],
                          ),
                          );
                        },
                      ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddSubjectDialog,
        backgroundColor: AppColors.navy900,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: Text(
          'Add Subject',
          style: AppTheme.body(
              size: 13, color: Colors.white, weight: FontWeight.w600),
        ),
      ),
    );
  }

  // Helper to calculate a flexible fixed height for the cards so they don't overflow 
  // but remain consistent like in the web screenshot.
  double _getCardHeight(int crossAxisCount) {
    // Only used by the wide (2-column) grid; mobile uses a natural-height list.
    return crossAxisCount == 1 ? 250 : 260;
  }
}