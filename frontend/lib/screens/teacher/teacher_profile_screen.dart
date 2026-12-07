import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../../services/api_client.dart';
import '../../services/teacher_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../widgets/document_viewer.dart';
import 'teacher_ctx.dart';

/// Same mandatory list as the web portal (data/teacherKycDocs.js).
class _KycItem {
  final String category;
  final String label;
  final bool dualSided;
  const _KycItem(this.category, this.label, {this.dualSided = false});
}

const List<_KycItem> _kycDocs = [
  _KycItem('Identity Proof', 'Aadhar Card', dualSided: true),
  _KycItem('Identity Proof', 'PAN Card', dualSided: true),
  _KycItem('Bank Proof', 'Bank Document (Passbook/Cheque Leaf)'),
  _KycItem('Experience Letter', 'Experience Certificate'),
  _KycItem('Experience Letter', 'Latest Relieving Letter'),
  _KycItem('Other', 'Salary Slip'),
  _KycItem('Photo', 'Passport Size Photograph'),
  _KycItem('Offer Letter', 'Offer Letter'),
];

const _genders = ['Male', 'Female', 'Other'];
const _bloodGroups = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];

String _mimeFor(String ext) {
  switch (ext.toLowerCase()) {
    case 'pdf':
      return 'application/pdf';
    case 'png':
      return 'image/png';
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    default:
      return 'application/octet-stream';
  }
}

String _errMsg(Object e, String fallback) {
  if (e is ApiException) {
    if (e.status == 423) {
      return 'Accept the Code of Ethics on the web portal first, then try again.';
    }
    return e.message;
  }
  return fallback;
}

/// Profile (details + photo) and KYC (document upload) in one screen.
class TeacherProfileScreen extends StatefulWidget {
  const TeacherProfileScreen({super.key});

  @override
  State<TeacherProfileScreen> createState() => _TeacherProfileScreenState();
}

class _TeacherProfileScreenState extends State<TeacherProfileScreen> {
  String _userId = '';
  Map<String, dynamic> _me = {};
  bool _loading = true;
  String? _error;
  String _tab = 'Profile';

  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  DateTime? _dob;
  String? _gender;
  String? _blood;
  bool _saving = false;
  bool _photoBusy = false;
  String? _uploadingKey;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  String get _teacherId => '${_me['_id'] ?? ''}';

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      _userId = userIdOf(context);
      if (_userId.isEmpty) throw ApiException(message: 'You are not signed in.');
      final me = await TeacherApi.getMe(_userId);
      if (!mounted) return;
      final personal = (me['personal'] as Map?)?.cast<String, dynamic>() ?? {};
      setState(() {
        _me = me;
        _name.text = '${me['name'] ?? ''}';
        _email.text = '${me['email'] ?? ''}';
        _phone.text = '${me['phone'] ?? ''}';
        _dob = DateTime.tryParse('${personal['dob'] ?? ''}')?.toLocal();
        final g = personal['gender']?.toString();
        _gender = _genders.contains(g) ? g : null;
        final b = personal['bloodGroup']?.toString();
        _blood = _bloodGroups.contains(b) ? b : null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _errMsg(e, 'Could not load your profile.');
      });
    }
  }

  // ------------------------------------------------------------- profile
  Future<void> _saveProfile() async {
    if (_name.text.trim().isEmpty) {
      return toast(context, 'Name is required.', success: false);
    }
    setState(() => _saving = true);
    try {
      await TeacherApi.updateSelf(
        teacherId: _teacherId,
        userId: _userId,
        name: _name.text.trim(),
        email: _email.text.trim(),
        phone: _phone.text.trim(),
      );
      await TeacherApi.updatePersonal(
        teacherId: _teacherId,
        userId: _userId,
        dob: _dob == null ? null : DateFormat('yyyy-MM-dd').format(_dob!),
        gender: _gender,
        bloodGroup: _blood,
      );
      if (!mounted) return;
      toast(context, 'Profile updated');
      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      toast(context, _errMsg(e, 'Could not save your profile.'), success: false);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _changePhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_rounded),
            title: const Text('Take a photo'),
            onTap: () => Navigator.pop(ctx, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_rounded),
            title: const Text('Choose from gallery'),
            onTap: () => Navigator.pop(ctx, ImageSource.gallery),
          ),
        ]),
      ),
    );
    if (source == null) return;
    final x = await ImagePicker().pickImage(source: source, maxWidth: 1200, imageQuality: 85);
    if (x == null) return;
    setState(() => _photoBusy = true);
    try {
      final bytes = await x.readAsBytes();
      await TeacherApi.uploadProfilePhoto(
        teacherId: _teacherId,
        userId: _userId,
        bytes: bytes,
        filename: x.name.isNotEmpty ? x.name : 'profile.jpg',
        contentType: x.mimeType ?? 'image/jpeg',
      );
      if (!mounted) return;
      toast(context, 'Photo updated');
      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      toast(context, _errMsg(e, 'Could not upload the photo.'), success: false);
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  // ----------------------------------------------------------------- KYC
  Map<String, dynamic>? _saved(_KycItem item, String? side) {
    final docs = _me['documents'];
    if (docs is! List) return null;
    for (final d in docs.whereType<Map>()) {
      final m = d.cast<String, dynamic>();
      if (m['category'] == item.category &&
          '${m['name']}'.toLowerCase() == item.label.toLowerCase() &&
          (!item.dualSided || m['side'] == side)) {
        return m;
      }
    }
    return null;
  }

  Future<void> _uploadKyc(_KycItem item, String? side) async {
    final key = '${item.label}|${side ?? ''}';
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      withData: true,
    );
    if (res == null || res.files.isEmpty) return;
    final f = res.files.single;
    if (f.bytes == null) {
      toast(context, 'Could not read that file.', success: false);
      return;
    }
    if (f.size > 10 * 1024 * 1024) {
      toast(context, 'File is too large (max 10 MB).', success: false);
      return;
    }
    setState(() => _uploadingKey = key);
    try {
      await TeacherApi.uploadKycDocument(
        teacherId: _teacherId,
        userId: _userId,
        name: item.label,
        category: item.category,
        bytes: f.bytes!,
        filename: f.name,
        contentType: _mimeFor(f.extension ?? ''),
        side: side,
      );
      if (!mounted) return;
      toast(context, '${item.label}${side != null ? ' ($side)' : ''} uploaded');
      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      toast(context, _errMsg(e, 'Upload failed. Try again.'), success: false);
    } finally {
      if (mounted) setState(() => _uploadingKey = null);
    }
  }

  // ------------------------------------------------------------------ UI
  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      );

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error!, textAlign: TextAlign.center, style: AppTheme.body(color: AppColors.signalRed)),
          const SizedBox(height: 8),
          AppButton(label: 'Retry', small: true, onPressed: _load),
        ]),
      );
    }

    final total = _kycDocs.fold<int>(0, (n, d) => n + (d.dualSided ? 2 : 1));
    var done = 0;
    for (final d in _kycDocs) {
      if (d.dualSided) {
        if (_saved(d, 'front') != null) done++;
        if (_saved(d, 'back') != null) done++;
      } else if (_saved(d, null) != null) {
        done++;
      }
    }

    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          _header(),
          const SizedBox(height: 14),
          Row(children: [
            for (final t in const ['Profile', 'KYC'])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(t == 'KYC' ? 'KYC ($done/$total)' : t),
                  selected: _tab == t,
                  onSelected: (_) => setState(() => _tab = t),
                ),
              ),
          ]),
          const SizedBox(height: 12),
          if (_tab == 'Profile') _profileForm() else _kycList(done, total),
        ],
      ),
    );
  }

  Widget _header() {
    final personal = (_me['personal'] as Map?)?.cast<String, dynamic>() ?? {};
    final photo = TeacherApi.fileUrl(personal['staffProfile']?.toString());
    return AppCard(
      child: Row(children: [
        Stack(children: [
          CircleAvatar(
            radius: 34,
            backgroundColor: AppTheme.adapt(AppColors.mist100),
            backgroundImage: photo != null ? NetworkImage(photo) : null,
            child: photo == null ? AppAvatar('${_me['name'] ?? 'T'}', size: 68) : null,
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: GestureDetector(
              onTap: _photoBusy ? null : _changePhoto,
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: const BoxDecoration(color: AppColors.navy900, shape: BoxShape.circle),
                child: _photoBusy
                    ? SizedBox(
                        width: 14, height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Icon(Icons.camera_alt_rounded, size: 14, color: Colors.white),
              ),
            ),
          ),
        ]),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${_me['name'] ?? ''}', style: AppTheme.display(size: 17)),
            if ('${_me['designation'] ?? ''}'.isNotEmpty)
              Text('${_me['designation']}', style: AppTheme.body(size: 12.5, color: AppColors.ink600)),
            if ('${_me['employeeId'] ?? ''}'.isNotEmpty)
              Text('ID: ${_me['employeeId']}', style: AppTheme.body(size: 12, color: AppColors.ink500)),
          ]),
        ),
      ]),
    );
  }

  Widget _profileForm() {
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Personal details', style: AppTheme.display(size: 15)),
        const SizedBox(height: 12),
        TextField(controller: _name, decoration: _dec('Full name')),
        const SizedBox(height: 12),
        TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: _dec('Email')),
        const SizedBox(height: 12),
        TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: _dec('Phone')),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () async {
            final now = DateTime.now();
            final d = await showDatePicker(
              context: context,
              initialDate: _dob ?? DateTime(now.year - 30),
              firstDate: DateTime(1940),
              lastDate: now,
            );
            if (d != null) setState(() => _dob = d);
          },
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('Date of birth: ${_dob == null ? 'Select' : DateFormat('d MMM yyyy').format(_dob!)}'),
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: _gender,
          decoration: _dec('Gender'),
          items: [for (final g in _genders) DropdownMenuItem(value: g, child: Text(g))],
          onChanged: (v) => setState(() => _gender = v),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: _blood,
          decoration: _dec('Blood group'),
          items: [for (final b in _bloodGroups) DropdownMenuItem(value: b, child: Text(b))],
          onChanged: (v) => setState(() => _blood = v),
        ),
        const SizedBox(height: 16),
        AppButton(
          label: _saving ? 'Saving…' : 'Save changes',
          icon: Icons.check_rounded,
          fullWidth: true,
          onPressed: _saving ? null : _saveProfile,
        ),
      ]),
    );
  }

  Widget _kycList(int done, int total) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$done of $total documents uploaded', style: AppTheme.display(size: 15)),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : done / total,
              minHeight: 8,
              backgroundColor: AppTheme.adapt(AppColors.mist100),
              color: AppColors.signalGreen,
            ),
          ),
          const SizedBox(height: 6),
          Text('PDF, JPG or PNG up to 10 MB each.',
              style: AppTheme.body(size: 12, color: AppColors.ink500)),
        ]),
      ),
      const SizedBox(height: 10),
      for (final item in _kycDocs) ...[
        AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.label, style: AppTheme.display(size: 14.5)),
            Text(item.category, style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
            const SizedBox(height: 8),
            if (item.dualSided) ...[
              _kycRow(item, 'front', 'Front side'),
              _kycRow(item, 'back', 'Back side'),
            ] else
              _kycRow(item, null, 'Document'),
          ]),
        ),
        const SizedBox(height: 10),
      ],
    ]);
  }

  Widget _kycRow(_KycItem item, String? side, String label) {
    final saved = _saved(item, side);
    final key = '${item.label}|${side ?? ''}';
    final busy = _uploadingKey == key;
    final verified = saved?['verified'] == true;
    final reupload = saved?['reuploadRequested'] == true;

    String status;
    Color tone;
    if (saved == null) {
      status = 'Missing';
      tone = AppColors.signalRed;
    } else if (reupload) {
      status = 'Re-upload';
      tone = AppColors.signalAmber;
    } else if (verified) {
      status = 'Verified';
      tone = AppColors.signalGreen;
    } else {
      status = 'Uploaded';
      tone = AppColors.signalBlue;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label, style: AppTheme.body(size: 13, color: AppColors.ink800))),
          AppBadge(status, tone: tone),
          if (saved != null)
            IconButton(
              tooltip: 'View document',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.visibility_outlined, size: 18),
              onPressed: () => openDocument(
                context,
                '${saved['filePath'] ?? saved['fileUrl'] ?? ''}',
                title: item.label + (side != null ? ' ($side)' : ''),
              ),
            ),
          const SizedBox(width: 8),
          AppButton(
            label: busy ? '…' : (saved == null ? 'Upload' : 'Replace'),
            icon: Icons.upload_rounded,
            small: true,
            variant: AppBtnVariant.secondary,
            onPressed: (busy || _uploadingKey != null) ? null : () => _uploadKyc(item, side),
          ),
        ]),
        if (reupload && '${saved?['reuploadReason'] ?? ''}'.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Reason: ${saved!['reuploadReason']}',
                style: AppTheme.body(size: 11.5, color: AppColors.signalAmber)),
          ),
        if (saved != null && '${saved['size'] ?? ''}'.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text('${saved['size']}', style: AppTheme.body(size: 11, color: AppColors.ink500)),
          ),
      ]),
    );
  }
}