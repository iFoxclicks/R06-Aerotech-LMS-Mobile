import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../services/api_client.dart';
import '../../models/college_model.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

class CreateTeacherScreen extends StatefulWidget {
  const CreateTeacherScreen({super.key});

  @override
  State<CreateTeacherScreen> createState() => _CreateTeacherScreenState();
}

class _CreateTeacherScreenState extends State<CreateTeacherScreen> {
  final _formKey = GlobalKey<FormState>();

  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _employeeIdCtrl = TextEditingController();
  // ──────────────────────────────────────────────────────────────
  // 🔁 CHANGE: Removed TextEditingControllers for designation & qualification.
  // Now using nullable strings with dropdowns.
  // ──────────────────────────────────────────────────────────────
  String? _selectedDesignation;
  String? _selectedQualification;
  final _subjectsCtrl = TextEditingController(); // comma-separated

  // ──────────────────────────────────────────────────────────────
  // 🔁 ADDED: Static lists that MUST match the backend enums.
  // ──────────────────────────────────────────────────────────────
  static const List<String> _designations = [
    'Professor',
    'Associate Professor',
    'Assistant Professor',
    'Lecturer',
    'Guest Faculty',
  ];

  static const List<String> _qualifications = [
    'Ph.D',
    'M.Tech',
    'M.Sc',
    'M.A',
    'M.Com',
    'MBA',
    'B.Tech',
    'Other',
  ];

  List<College> _colleges = [];
  bool _isLoading = true;
  bool _submitting = false;

  String? _selectedCollegeId;
  String? _selectedBranchId;
  final Set<String> _selectedDepartmentIds = {};
  bool _isHOD = false;

  College? get _selectedCollege {
    if (_selectedCollegeId == null) return null;
    try {
      return _colleges.firstWhere((c) => c.id == _selectedCollegeId);
    } catch (_) {
      return null;
    }
  }

  List<Map<String, dynamic>> get _branchesForSelectedCollege {
    final branches = _selectedCollege?.branches ?? [];
    return branches
        .whereType<Map>()
        .map((b) => b.map((k, v) => MapEntry(k.toString(), v)))
        .toList();
  }

  Map<String, dynamic>? get _selectedBranch {
    if (_selectedBranchId == null) return null;
    try {
      return _branchesForSelectedCollege
          .firstWhere((b) => b['_id']?.toString() == _selectedBranchId);
    } catch (_) {
      return null;
    }
  }

  List<Map<String, dynamic>> get _departmentsForSelectedBranch {
    final depts = _selectedBranch?['departments'] as List<dynamic>? ?? [];
    return depts
        .whereType<Map>()
        .map((d) => d.map((k, v) => MapEntry(k.toString(), v)))
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _loadColleges();
  }

  Future<void> _loadColleges() async {
    try {
      final colleges = await ApiService.getColleges();
      setState(() {
        _colleges = colleges;
        _isLoading = false;
      });
    } catch (e) {
      print('Error loading colleges: $e');
      setState(() => _isLoading = false);
    }
  }

  void _onCollegeChanged(String? collegeId) {
    setState(() {
      _selectedCollegeId = collegeId;
      _selectedBranchId = null;
      _selectedDepartmentIds.clear();
    });
  }

  void _onBranchChanged(String? branchId) {
    setState(() {
      _selectedBranchId = branchId;
      _selectedDepartmentIds.clear();
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    if (_selectedCollegeId == null) {
      _showError('Please select a college');
      return;
    }
    if (_selectedBranchId == null) {
      _showError('Please select a branch');
      return;
    }
    if (_selectedDepartmentIds.isEmpty) {
      _showError('Please select at least one department');
      return;
    }

    // ──────────────────────────────────────────────────────────────
    // 🔁 ADDED: Validate designation and qualification selections.
    // ──────────────────────────────────────────────────────────────
    if (_selectedDesignation == null) {
      _showError('Please select a designation');
      return;
    }
    if (_selectedQualification == null) {
      _showError('Please select a qualification');
      return;
    }

    final auth = context.read<AuthState>();
    // ✅ Safe fallback: try _id, then id
    final userId = (auth.user?['_id'] ?? auth.user?['id'])?.toString();
    if (userId == null || userId.isEmpty) {
      _showError('You must be logged in to perform this action.');
      return;
    }

    setState(() => _submitting = true);

    try {
      final subjectsTaught = _subjectsCtrl.text
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();

      // Employee ID is optional – only send if the user typed one.
      final employeeIdText = _employeeIdCtrl.text.trim();
      final teacherData = {
        'name': _nameCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'collegeId': _selectedCollegeId,
        'branchId': _selectedBranchId,
        'departmentIds': _selectedDepartmentIds.toList(),
        if (employeeIdText.isNotEmpty) 'employeeId': employeeIdText,
        // 🔁 CHANGE: Use selected dropdown values, not controllers.
        'designation': _selectedDesignation,
        'qualification': _selectedQualification,
        'subjectsTaught': subjectsTaught,
        'isHOD': _isHOD,
        'userId': userId,
      };

      await ApiService.createTeacher(teacherData);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Teacher created successfully!'), backgroundColor: Colors.green),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      print('Error creating teacher: $e');
      String errorMsg = e.toString();
      if (e is ApiException && e.data != null) {
        errorMsg = e.data!['message'] ?? e.message;
      }
      _showError(errorMsg);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.red),
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _employeeIdCtrl.dispose();
    // ──────────────────────────────────────────────────────────────
    // 🔁 REMOVED: _designationCtrl.dispose(); _qualificationCtrl.dispose();
    // ──────────────────────────────────────────────────────────────
    _subjectsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add Teacher')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: ListView(
                  children: [
                    _buildTextField(_nameCtrl, 'Full Name', Icons.person_outline, true),
                    const SizedBox(height: 14),
                    _buildTextField(
                      _emailCtrl,
                      'Email',
                      Icons.email_outlined,
                      true,
                      keyboardType: TextInputType.emailAddress,
                    ),
                    const SizedBox(height: 14),
                    _buildTextField(
                      _phoneCtrl,
                      'Phone',
                      Icons.phone_outlined,
                      true,
                      keyboardType: TextInputType.phone,
                    ),
                    const SizedBox(height: 14),
                    _buildTextField(
                      _employeeIdCtrl,
                      'Employee ID (leave blank to auto‑generate)',
                      Icons.badge_outlined,
                      false,
                    ),
                    const SizedBox(height: 14),

                    // ──────────────────────────────────────────────────────────
                    // 🔁 REPLACED: Designation text field → dropdown
                    // ──────────────────────────────────────────────────────────
                    DropdownButtonFormField<String>(
                      value: _selectedDesignation,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Designation',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(kRadiusMd),
                        ),
                        prefixIcon: const Icon(Icons.work_outline),
                      ),
                      items: _designations
                          .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                          .toList(),
                      onChanged: (v) => setState(() => _selectedDesignation = v),
                      validator: (value) => value == null ? 'Select a designation' : null,
                    ),
                    const SizedBox(height: 14),

                    // ──────────────────────────────────────────────────────────
                    // 🔁 REPLACED: Qualification text field → dropdown
                    // ──────────────────────────────────────────────────────────
                    DropdownButtonFormField<String>(
                      value: _selectedQualification,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Qualification',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(kRadiusMd),
                        ),
                        prefixIcon: const Icon(Icons.school_outlined),
                      ),
                      items: _qualifications
                          .map((q) => DropdownMenuItem(value: q, child: Text(q)))
                          .toList(),
                      onChanged: (v) => setState(() => _selectedQualification = v),
                      validator: (value) => value == null ? 'Select a qualification' : null,
                    ),
                    const SizedBox(height: 14),

                    _buildTextField(
                      _subjectsCtrl,
                      'Subjects Taught (comma‑separated)',
                      Icons.menu_book_outlined,
                      false,
                    ),
                    const SizedBox(height: 20),

                    // ---- College ----
                    DropdownButtonFormField<String>(
                      value: _selectedCollegeId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'College',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(kRadiusMd),
                        ),
                        prefixIcon: const Icon(Icons.apartment_rounded),
                      ),
                      items: _colleges.map((c) {
                        return DropdownMenuItem(
                          value: c.id,
                          child: Text(c.name),
                        );
                      }).toList(),
                      onChanged: _onCollegeChanged,
                      validator: (value) => value == null ? 'Select a college' : null,
                    ),
                    const SizedBox(height: 14),

                    // ---- Branch (depends on college) ----
                    DropdownButtonFormField<String>(
                      value: _selectedBranchId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Branch',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(kRadiusMd),
                        ),
                        prefixIcon: const Icon(Icons.location_city_rounded),
                      ),
                      items: _branchesForSelectedCollege.map((b) {
                        final label = b['label']?.toString() ?? b['name']?.toString() ?? 'Branch';
                        return DropdownMenuItem(
                          value: b['_id']?.toString(),
                          child: Text(label),
                        );
                      }).toList(),
                      onChanged: _selectedCollegeId == null ? null : _onBranchChanged,
                      validator: (value) => value == null ? 'Select a branch' : null,
                    ),
                    const SizedBox(height: 14),

                    // ---- Departments (depends on branch, multi-select) ----
                    Text('Departments', style: AppTheme.body(size: 13, weight: FontWeight.w600, color: AppColors.ink900)),
                    const SizedBox(height: 8),
                    if (_selectedBranchId == null)
                      Text(
                        'Select a branch first',
                        style: AppTheme.body(size: 12, color: AppColors.ink400),
                      )
                    else if (_departmentsForSelectedBranch.isEmpty)
                      Text(
                        'No departments found for this branch',
                        style: AppTheme.body(size: 12, color: AppColors.ink400),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _departmentsForSelectedBranch.map((d) {
                          final id = d['_id']?.toString() ?? '';
                          final label = d['label']?.toString() ?? d['name']?.toString() ?? 'Department';
                          final selected = _selectedDepartmentIds.contains(id);
                          return FilterChip(
                            label: Text(label),
                            selected: selected,
                            onSelected: (val) {
                              setState(() {
                                if (val) {
                                  _selectedDepartmentIds.add(id);
                                } else {
                                  _selectedDepartmentIds.remove(id);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    const SizedBox(height: 14),

                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Head of Department (HOD)', style: AppTheme.body(size: 13.5)),
                      value: _isHOD,
                      onChanged: (v) => setState(() => _isHOD = v),
                    ),

                    const SizedBox(height: 24),
                    AppButton(
                      label: _submitting ? 'Creating...' : 'Create Teacher',
                      fullWidth: true,
                      icon: Icons.add_rounded,
                      onPressed: _submitting ? null : _submit,
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildTextField(
    TextEditingController controller,
    String label,
    IconData icon,
    bool required, {
    TextInputType? keyboardType,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      style: AppTheme.body(size: 14, color: AppColors.ink900),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: AppColors.ink500),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(kRadiusMd),
        ),
      ),
      validator: (value) {
        if (required && (value == null || value.trim().isEmpty)) {
          return 'Please enter $label';
        }
        return null;
      },
    );
  }
}