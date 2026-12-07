import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:cross_file/cross_file.dart';

import '../../core/role.dart';
import '../../state/auth_state.dart';
import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../widgets/user_avatar.dart';
import '../../widgets/document_viewer.dart';
import '../auth/landing_screen.dart';
import '../student/student_profile_fees_screens.dart';

import 'change_password_screen.dart';
import 'app_preferences_screen.dart';

class ProfileScreen extends StatefulWidget {
  final AppRole role;
  const ProfileScreen({super.key, required this.role});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  // Enrichment fields
  String? _phone;
  String? _rollOrEmployeeId;
  String? _department;
  bool _loadingDetails = false;

  String _studentId = '';
  List<dynamic> _documents = [];
  String? _uploadingCategory;

  // Match the exact structure from your React app
  final List<Map<String, dynamic>> _requiredKycDocs = [
    {'category': 'Identity Proof', 'label': 'Aadhaar Card', 'dualSided': true},
    {'category': 'Other', 'label': 'Passport', 'matchName': 'PAN Card'},
    {'category': 'Photo', 'label': 'Passport Size Photograph'},
    {'category': '10th Marksheet', 'label': '10th Mark Sheet'},
    {'category': '12th Marksheet', 'label': '12th Mark Sheet'},
    {'category': 'Transfer Certificate', 'label': 'Transfer Certificate'},
    {'category': 'Community Certificate', 'label': 'Community Certificate'},
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDetails());
  }

  Future<void> _loadDetails() async {
    final auth = context.read<AuthState>();
    setState(() => _loadingDetails = true);
    try {
      if (widget.role == AppRole.student && auth.studentId != null) {
        _studentId = auth.studentId!;
        final s = await ApiService.getStudentById(auth.studentId!);
        if (!mounted) return;
        setState(() {
          _phone = s.phone;
          _rollOrEmployeeId = s.roll;
          _department = s.dept;
          _documents = s.documents ?? [];
        });
      } else if (widget.role == AppRole.teacher && auth.teacherId != null) {
        final t = await ApiService.getTeacherById(auth.teacherId!);
        if (!mounted) return;
        setState(() {
          _phone = t.phone;
          _department = t.dept;
        });
      }
    } catch (e) {
      debugPrint('Profile: could not load extra details: $e');
    } finally {
      if (mounted) setState(() => _loadingDetails = false);
    }
  }

  // Helper to find a saved doc matching the web logic
  Map<String, dynamic>? _findSavedDoc(
    Map<String, dynamic> item, [
    String? side,
  ]) {
    if (_documents.isEmpty) return null;

    final matchName = item['matchName'] ?? item['label'];

    try {
      return _documents.firstWhere((doc) {
        final isCategoryMatch = doc['category'] == item['category'];
        final isNameMatch =
            doc['name'] == item['label'] || doc['name'] == matchName;
        final isSideMatch = side == null || doc['side'] == side;
        return isCategoryMatch && isNameMatch && isSideMatch;
      }) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  // Derive status exactly like the React web app
  Map<String, String> _getDocStatus(Map<String, dynamic> item) {
    if (item['dualSided'] == true) {
      final front = _findSavedDoc(item, 'front');
      final back = _findSavedDoc(item, 'back');

      final bool frontVerified = front?['verified'] == true;
      final bool backVerified = back?['verified'] == true;
      final bool anyReupload = front?['reuploadRequested'] == true ||
          back?['reuploadRequested'] == true;

      if (anyReupload) {
        return {
          'status': 'Reupload Requested',
          'reason': (front?['reuploadReason'] ??
                  back?['reuploadReason'] ??
                  '')
              .toString(),
        };
      }
      if (frontVerified && backVerified) {
        return {'status': 'Verified', 'reason': ''};
      }
      if (front != null || back != null) {
        return {'status': 'Pending Review', 'reason': ''};
      }
      return {'status': 'Not Uploaded', 'reason': ''};
    } else {
      final doc = _findSavedDoc(item);
      if (doc == null) return {'status': 'Not Uploaded', 'reason': ''};
      if (doc['reuploadRequested'] == true) {
        return {
          'status': 'Reupload Requested',
          'reason': (doc['reuploadReason'] ?? '').toString(),
        };
      }
      return {
        'status': doc['verified'] == true ? 'Verified' : 'Pending Review',
        'reason': '',
      };
    }
  }

  // Same as the web portal: only students self-upload KYC here.
  // Teachers use TeacherProfileScreen; master / director have no KYC section.
  bool get _hasKyc => widget.role == AppRole.student;

  static const int _maxKycBytes = 5 * 1024 * 1024; // server limit (5 MB)

  // Picker wrapped in try/catch so failures show a message instead of
  // silently doing nothing.
  Future<PlatformFile?> _pickKycFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
      );
      if (result == null || result.files.isEmpty) return null;
      final f = result.files.single;
      if (f.path == null) {
        if (mounted) toast(context, 'Could not read the selected file');
        return null;
      }
      if (f.size > _maxKycBytes) {
        if (mounted) toast(context, 'File must be under 5 MB');
        return null;
      }
      return f;
    } catch (e) {
      debugPrint('FilePicker error: $e');
      if (mounted) toast(context, 'Could not open file picker: $e');
      return null;
    }
  }

  bool _ensureStudentLoaded() {
    if (_studentId.isNotEmpty) return true;
    toast(context, 'Student profile not loaded. Please try again.');
    return false;
  }

  // Handle single file upload
  Future<void> _handleSingleUpload(Map<String, dynamic> item) async {
    if (!_ensureStudentLoaded()) return;
    final picked = await _pickKycFile();
    if (picked == null) return;

    setState(() => _uploadingCategory = item['category']);
    final auth = context.read<AuthState>();

    try {
      final file = XFile(picked.path!);

      final uploadRes = await ApiService.uploadStudentFile(
        studentId: _studentId,
        file: file,
        userId: auth.user?['_id'] ?? '',
      );

      final newDoc = {
        'name': item['label'],
        'category': item['category'],
        'fileUrl': uploadRes['fileUrl'],
        'fileName': uploadRes['fileName'],
        'verified': false,
        'reuploadRequested': false,
      };

      _documents
          .removeWhere((d) => d['category'] == item['category'] && d['side'] == null);
      _documents.add(newDoc);

      await ApiService.updateStudentDocuments(
        studentId: _studentId,
        documents: _documents,
        userId: auth.user?['_id'] ?? '',
      );

      await _loadDetails();
      if (mounted) toast(context, 'Document uploaded successfully');
    } catch (e) {
      if (mounted) toast(context, 'Upload failed: $e');
    } finally {
      if (mounted) setState(() => _uploadingCategory = null);
    }
  }

  // Handle dual-sided upload (Aadhaar)
  Future<void> _handleDualUpload(Map<String, dynamic> item) async {
    if (!_ensureStudentLoaded()) return;
    final frontPicked = await _pickKycFile();
    if (frontPicked == null) return;

    if (!mounted) return;

    final backPicked = await _pickKycFile();
    if (backPicked == null) return;

    setState(() => _uploadingCategory = item['category']);
    final auth = context.read<AuthState>();

    try {
      final frontUpload = await ApiService.uploadStudentFile(
        studentId: _studentId,
        file: XFile(frontPicked.path!),
        userId: auth.user?['_id'] ?? '',
      );

      final backUpload = await ApiService.uploadStudentFile(
        studentId: _studentId,
        file: XFile(backPicked.path!),
        userId: auth.user?['_id'] ?? '',
      );

      _documents.removeWhere((d) => d['category'] == item['category']);

      _documents.add({
        'name': item['label'],
        'category': item['category'],
        'side': 'front',
        'fileUrl': frontUpload['fileUrl'],
        'fileName': frontUpload['fileName'],
        'verified': false,
        'reuploadRequested': false,
      });
      _documents.add({
        'name': item['label'],
        'category': item['category'],
        'side': 'back',
        'fileUrl': backUpload['fileUrl'],
        'fileName': backUpload['fileName'],
        'verified': false,
        'reuploadRequested': false,
      });

      await ApiService.updateStudentDocuments(
        studentId: _studentId,
        documents: _documents,
        userId: auth.user?['_id'] ?? '',
      );

      await _loadDetails();
      if (mounted) toast(context, 'Documents uploaded successfully');
    } catch (e) {
      if (mounted) toast(context, 'Upload failed: $e');
    } finally {
      if (mounted) setState(() => _uploadingCategory = null);
    }
  }

  void _openDocumentUrl(String? fileUrl, [String? title]) =>
      openDocument(context, fileUrl, title: title);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthState>();
    final displayName = (auth.user?['name'] as String?)?.trim();
    final displayEmail = (auth.user?['email'] as String?)?.trim();
    final name = (displayName != null && displayName.isNotEmpty)
        ? displayName
        : widget.role.label;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 26),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [widget.role.color, AppColors.navy700],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Column(
              children: [
                UserAvatar(role: widget.role, name: name, size: 74),
                const SizedBox(height: 12),
                Text(name,
                    style: AppTheme.display(size: 18, color: Colors.white)),
                const SizedBox(height: 3),
                Text(widget.role.subtitle,
                    style:
                        AppTheme.body(size: 12, color: AppColors.mist300)),
                const SizedBox(height: 10),
                AppBadge(widget.role.label, tone: AppColors.gold300),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Personal Information',
                      style: AppTheme.display(size: 14)),
                  const SizedBox(height: 12),
                  _row(
                      'Email',
                      (displayEmail != null && displayEmail.isNotEmpty)
                          ? displayEmail
                          : '—'),
                  _row('Phone',
                      _phone ?? (_loadingDetails ? 'Loading...' : '—')),
                  if (widget.role == AppRole.student)
                    _row(
                        'Roll No.',
                        _rollOrEmployeeId ??
                            (_loadingDetails ? 'Loading...' : '—')),
                  if (_department != null) _row('Department', _department!),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (widget.role == AppRole.student) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Edit profile'),
                      onPressed: () async {
                        final changed =
                            await Navigator.of(context).push<bool>(
                          MaterialPageRoute(
                              builder: (_) =>
                                  const StudentEditProfileScreen()),
                        );
                        if (changed == true && mounted) _loadDetails();
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.payments_outlined, size: 18),
                      label: const Text('Fees'),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => Scaffold(
                            backgroundColor: AppTheme.adapt(AppColors.surface50),
                            appBar: AppBar(title: const Text('Fees')),
                            body: const SafeArea(child: StudentFeesScreen()),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          // === DYNAMIC KYC DOCUMENTS SECTION (students only, as on web) ===
          if (_hasKyc)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Documents / KYC',
                      style: AppTheme.display(size: 14)),
                  const SizedBox(height: 10),
                  if (_loadingDetails && _documents.isEmpty)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(16.0),
                        child: CircularProgressIndicator(),
                      ),
                    ),
                  if (!_loadingDetails)
                    ..._requiredKycDocs.map((item) {
                      final statusData = _getDocStatus(item);
                      final status = statusData['status']!;
                      final reason = statusData['reason'];

                      final front = _findSavedDoc(item, 'front');
                      final back = _findSavedDoc(item, 'back');
                      final single = _findSavedDoc(item);

                      final isUploadingThis =
                          _uploadingCategory == item['category'];

                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  status == 'Reupload Requested'
                                      ? Icons.warning_amber_rounded
                                      : Icons.description_outlined,
                                  size: 16,
                                  color: status == 'Reupload Requested'
                                      ? AppColors.signalRed
                                      : AppColors.ink500,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${item['label']}${item['dualSided'] == true ? ' (Front & Back)' : ''}',
                                    style: AppTheme.body(
                                        size: 12.5,
                                        color: AppColors.ink700),
                                  ),
                                ),
                                if (front != null || single != null)
                                  IconButton(
                                    icon: const Icon(
                                        Icons.visibility_outlined,
                                        size: 18),
                                    tooltip: item['dualSided'] == true
                                        ? 'View front'
                                        : 'View document',
                                    onPressed: () => _openDocumentUrl(
                                        front?['fileUrl'] ??
                                            single?['fileUrl'],
                                        '${item['label']}'),
                                  ),
                                if (back != null)
                                  IconButton(
                                    icon: const Icon(
                                        Icons.visibility_outlined,
                                        size: 18),
                                    color: AppColors.ink400,
                                    tooltip: 'View back',
                                    onPressed: () => _openDocumentUrl(
                                        back['fileUrl'],
                                        '${item['label']} (back)'),
                                  ),
                                AppBadge(
                                  status == 'Verified'
                                      ? 'Verified'
                                      : status == 'Pending Review'
                                          ? 'Pending'
                                          : status == 'Reupload Requested'
                                              ? 'Rejected'
                                              : 'Not Uploaded',
                                  tone: status == 'Verified'
                                      ? Colors.green
                                      : status == 'Reupload Requested'
                                          ? Colors.red
                                          : Colors.orange,
                                ),
                              ],
                            ),
                            if (reason != null && reason.isNotEmpty)
                              Padding(
                                padding:
                                    const EdgeInsets.only(left: 24, top: 4),
                                child: Text(
                                  'Reason: $reason',
                                  style: AppTheme.body(
                                      size: 10,
                                      color: AppColors.signalRed),
                                ),
                              ),
                            if (status != 'Verified')
                              Padding(
                                padding:
                                    const EdgeInsets.only(left: 24, top: 6),
                                child: AppButton(
                                  label: isUploadingThis
                                      ? 'Uploading...'
                                      : (status == 'Not Uploaded'
                                          ? 'Upload'
                                          : 'Re-upload'),
                                  small: true,
                                  icon: Icons.upload_file_rounded,
                                  variant: AppBtnVariant.secondary,
                                  onPressed: isUploadingThis
                                      ? null
                                      : () {
                                          if (item['dualSided'] == true) {
                                            _handleDualUpload(item);
                                          } else {
                                            _handleSingleUpload(item);
                                          }
                                        },
                                ),
                              ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                _actionTile(
                  context,
                  Icons.lock_outline_rounded,
                  'Change Password',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const ChangePasswordScreen(),
                    ),
                  ),
                ),
                _actionTile(
                  context,
                  Icons.dark_mode_outlined,
                  'App Preferences',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const AppPreferencesScreen(),
                    ),
                  ),
                ),
                _actionTile(
                  context,
                  Icons.logout_rounded,
                  'Log Out',
                  danger: true,
                  onTap: () {
                    context.read<AuthState>().logout();
                    Navigator.of(context).pushAndRemoveUntil(
                      MaterialPageRoute(
                          builder: (_) => const LandingScreen()),
                      (route) => false,
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: Text(label,
                style: AppTheme.body(size: 11.5, color: theme.brightness == Brightness.dark ? const Color(0xFF8A8D99) : AppColors.ink500)),
          ),
          Expanded(
            child: Text(
              value,
              style: AppTheme.body(
                  size: 12.5,
                  weight: FontWeight.w600,
                  color: theme.brightness == Brightness.dark ? const Color(0xFFF5F5F5) : AppColors.ink900),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionTile(
    BuildContext context,
    IconData icon,
    String label, {
    bool danger = false,
    VoidCallback? onTap,
  }) {
    final color = danger ? AppColors.signalRed : AppColors.ink800;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onTap: onTap ?? () => toast(context, '$label — demo action'),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: AppTheme.body(
                    size: 13, weight: FontWeight.w600, color: color),
              ),
            ),
            Icon(Icons.chevron_right_rounded,
                color: color.withOpacity(0.6)),
          ],
        ),
      ),
    );
  }
}