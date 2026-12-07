import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

// ---------- Model ----------
class LeaveApplication {
  String type;
  String dates;
  String reason;
  String status;
  String? substituteClass;
  String? substituteTeacher;

  LeaveApplication({
    required this.type,
    required this.dates,
    required this.reason,
    required this.status,
    this.substituteClass,
    this.substituteTeacher,
  });
}

// ---------- Sample Data ----------
final _myLeaves = <LeaveApplication>[
  LeaveApplication(
    type: 'Casual Leave',
    dates: '29 Jul 2026',
    reason: 'Personal work',
    status: 'Approved',
  ),
  LeaveApplication(
    type: 'Sick Leave',
    dates: '25 Jul 2026',
    reason: 'Fever',
    status: 'Pending',
    substituteClass: 'AE-5C · Propulsion Systems, 11:15–12:15',
    substituteTeacher: 'Prof. Arvind Bose',
  ),
];

// ---------- Main Screen ----------
class TeacherMyLeaveScreen extends StatefulWidget {
  const TeacherMyLeaveScreen({super.key});

  @override
  State<TeacherMyLeaveScreen> createState() => _TeacherMyLeaveScreenState();
}

class _TeacherMyLeaveScreenState extends State<TeacherMyLeaveScreen> {
  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final horizontalPad = screenWidth * 0.05;

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final created = await Navigator.of(context).push<LeaveApplication>(
            MaterialPageRoute(builder: (_) => const _ApplyLeaveScreen()),
          );
          if (created != null) {
            setState(() => _myLeaves.insert(0, created));
          }
        },
        icon: const Icon(Icons.add_rounded),
        label: const Text('Apply'),
        backgroundColor: AppColors.gold500,
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ---------- Header ----------
            Padding(
              padding: EdgeInsets.fromLTRB(horizontalPad, 20, horizontalPad, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'My Leave Requests',
                    style: AppTheme.body(
                      size: 26,
                      weight: FontWeight.w700,
                      color: AppColors.ink900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Apply for leave. It goes automatically to the right person to approve.',
                    style: AppTheme.body(
                      size: 15,
                      color: AppColors.ink500,
                    ),
                  ),
                ],
              ),
            ),
            // ---------- List / Empty State ----------
            Expanded(
              child: _myLeaves.isEmpty
                  ? _buildEmptyState()
                  : ListView.separated(
                      padding: EdgeInsets.symmetric(horizontal: horizontalPad),
                      itemCount: _myLeaves.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final l = _myLeaves[index];
                        return _LeaveCard(leave: l);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.beach_access_rounded, size: 64, color: AppTheme.adaptText(AppColors.ink400)),
          const SizedBox(height: 16),
          Text(
            'No leave requests yet',
            style: AppTheme.body(
              size: 18,
              weight: FontWeight.w600,
              color: AppColors.ink700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Tap Apply to submit your first request.',
            style: AppTheme.body(
              size: 15,
              color: AppColors.ink400,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------- Leave Card (compact) ----------
class _LeaveCard extends StatelessWidget {
  final LeaveApplication leave;
  const _LeaveCard({required this.leave});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  leave.type,
                  style: AppTheme.body(
                    size: 16,
                    weight: FontWeight.w700,
                    color: AppColors.ink900,
                  ),
                ),
              ),
              // Removed explicit tone: null – just pass text
              AppBadge(leave.status),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            leave.dates,
            style: AppTheme.body(
              size: 14,
              color: AppColors.ink500,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            leave.reason,
            style: AppTheme.body(
              size: 14,
              color: AppColors.ink700,
            ),
          ),
          if (leave.substituteClass != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.gold50,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.gold200),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.swap_horiz_rounded, size: 14, color: AppColors.gold600),
                  const SizedBox(width: 4),
                  Text(
                    'Substitute: ${leave.substituteClass!}',
                    style: AppTheme.body(
                      size: 12,
                      color: AppColors.gold700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------- Apply Screen ----------
class _ApplyLeaveScreen extends StatefulWidget {
  const _ApplyLeaveScreen();

  @override
  State<_ApplyLeaveScreen> createState() => _ApplyLeaveScreenState();
}

class _ApplyLeaveScreenState extends State<_ApplyLeaveScreen> {
  String type = 'Casual Leave';
  bool needsSubstitute = false;
  String substituteClass = 'AE-5A · Aircraft Structures, 09:00–10:00';
  String substituteTeacher = 'Prof. Arvind Bose';
  final reasonCtrl = TextEditingController();
  final datesCtrl = TextEditingController();

  final leaveTypes = const [
    'Casual Leave',
    'Sick Leave',
    'On Duty',
    'Compensatory Off'
  ];
  final classOptions = const [
    'AE-5A · Aircraft Structures, 09:00–10:00',
    'AE-5B · Aircraft Structures, 10:00–11:00',
    'AE-5C · Propulsion Systems, 11:15–12:15',
  ];
  final teacherOptions = const [
    'Prof. Arvind Bose',
    'Dr. Kavya Nair',
    'Dr. Nithya Raghavan',
  ];

  // ---------- Date Picker ----------
  void _selectDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) {
      datesCtrl.text = DateFormat('d MMM yyyy').format(picked);
    }
  }

  // ---------- Bottom Sheet Dropdown (removed unused 'current' param) ----------
  void _showDropdown(
    List<String> options,
    ValueChanged<String> onSelected,
  ) {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: options.map((o) => ListTile(
                title: Text(
                  o,
                  style: AppTheme.body(size: 16),
                ),
                onTap: () {
                  Navigator.pop(context);
                  onSelected(o);
                },
              )).toList(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final horizontalPad = screenWidth * 0.05;

    return Scaffold(
      appBar: AppBar(title: const Text('Apply for Leave')),
      body: ListView(
        padding: EdgeInsets.all(horizontalPad),
        children: [
          _label('Leave Type'),
          const SizedBox(height: 6),
          _dropdownTile(type, () => _showDropdown(leaveTypes, (v) => setState(() => type = v))),
          const SizedBox(height: 16),
          _label('Dates'),
          const SizedBox(height: 6),
          _datePickerTile(datesCtrl),
          const SizedBox(height: 16),
          _label('Reason'),
          const SizedBox(height: 6),
          _textField(reasonCtrl, 'Briefly describe the reason', lines: 3),
          const SizedBox(height: 18),
          _substituteToggle(),
          const SizedBox(height: 22),
          AppButton(
            label: 'Submit Request',
            fullWidth: true,
            icon: Icons.send_rounded,
            onPressed: () {
              final leave = LeaveApplication(
                type: type,
                dates: datesCtrl.text.isEmpty ? 'Not specified' : datesCtrl.text,
                reason: reasonCtrl.text.isEmpty ? 'No reason provided' : reasonCtrl.text,
                status: 'Pending',
                substituteClass: needsSubstitute ? substituteClass : null,
                substituteTeacher: needsSubstitute ? substituteTeacher : null,
              );
              Navigator.pop(context, leave);
            },
          ),
        ],
      ),
    );
  }

  // ---------- Helper Widgets ----------
  Widget _label(String t) => Text(
        t,
        style: AppTheme.body(
          size: 15,
          weight: FontWeight.w600,
          color: AppColors.ink700,
        ),
      );

  Widget _dropdownTile(String value, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: AppTheme.adapt(AppColors.surface0),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                value,
                style: AppTheme.body(
                  size: 16,
                  color: AppColors.ink900,
                ),
              ),
            ),
            Icon(Icons.expand_more_rounded, color: AppColors.ink500),
          ],
        ),
      ),
    );
  }

  Widget _datePickerTile(TextEditingController c) {
    return GestureDetector(
      onTap: _selectDate,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: AppTheme.adapt(AppColors.surface0),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                c.text.isEmpty ? 'Select date' : c.text,
                style: AppTheme.body(
                  size: 16,
                  color: c.text.isEmpty ? AppColors.ink400 : AppColors.ink900,
                ),
              ),
            ),
            Icon(Icons.calendar_today_rounded, size: 20, color: AppTheme.adaptText(AppColors.ink400)),
          ],
        ),
      ),
    );
  }

  Widget _textField(TextEditingController c, String hint, {int lines = 1}) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.adapt(AppColors.surface0),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
      ),
      child: TextField(
        controller: c,
        maxLines: lines,
        style: AppTheme.body(
          size: 16,
          color: AppColors.ink900,
        ),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: AppTheme.body(
            size: 15,
            color: AppColors.ink400,
          ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          focusedErrorBorder: InputBorder.none,
          filled: false,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        ),
      ),
    );
  }

  Widget _substituteToggle() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.adapt(AppColors.surface0),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'I need a substitute for my class(es)',
                  style: AppTheme.body(
                    size: 15,
                    weight: FontWeight.w600,
                    color: AppColors.ink800,
                  ),
                ),
              ),
              Switch(
                value: needsSubstitute,
                activeColor: AppColors.gold500,
                onChanged: (v) => setState(() => needsSubstitute = v),
              ),
            ],
          ),
          if (needsSubstitute) ...[
            const SizedBox(height: 12),
            _label('Which class?'),
            const SizedBox(height: 6),
            _dropdownTile(
              substituteClass,
              () => _showDropdown(
                classOptions,
                (v) => setState(() => substituteClass = v),
              ),
            ),
            const SizedBox(height: 14),
            _label('Suggested substitute (optional)'),
            const SizedBox(height: 6),
            _dropdownTile(
              substituteTeacher,
              () => _showDropdown(
                teacherOptions,
                (v) => setState(() => substituteTeacher = v),
              ),
            ),
          ],
        ],
      ),
    );
  }
}