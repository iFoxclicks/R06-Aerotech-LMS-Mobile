import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/api_service.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart' hide toast;
import 'student_pages.dart' show toast;

String _userIdOf(AuthState auth) =>
    (auth.user?['id'] ?? auth.user?['_id'] ?? '').toString();

// ════════════════════════════════════════════════════════════════
//  EDIT PROFILE  (same fields + rules as the web profile tab)
// ════════════════════════════════════════════════════════════════
class StudentEditProfileScreen extends StatefulWidget {
  const StudentEditProfileScreen({super.key});

  @override
  State<StudentEditProfileScreen> createState() => _StudentEditProfileScreenState();
}

class _StudentEditProfileScreenState extends State<StudentEditProfileScreen> {
  static const _genders = ['Male', 'Female', 'Other'];
  static const _bloodGroups = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];

  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  String _dob = ''; // yyyy-MM-dd
  String? _gender;
  String? _blood;
  String? _photoPath;
  String _studentId = '';

  bool _loading = true;
  bool _saving = false;
  bool _uploadingPhoto = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final sid = context.read<AuthState>().studentId;
    if (sid == null) {
      setState(() {
        _loading = false;
        _loadError = 'Student record not linked. Please contact your college admin.';
      });
      return;
    }
    _studentId = sid;
    try {
      final s = await ApiService.getStudentRaw(sid);
      if (!mounted) return;
      setState(() {
        _name.text = '${s['name'] ?? ''}';
        _email.text = '${s['email'] ?? ''}';
        _phone.text = '${s['phone'] ?? ''}';
        final dob = '${s['dateOfBirth'] ?? ''}';
        _dob = dob.length >= 10 ? dob.substring(0, 10) : '';
        final g = '${s['gender'] ?? ''}';
        _gender = _genders.contains(g) ? g : null;
        final b = '${s['bloodGroup'] ?? ''}';
        _blood = _bloodGroups.contains(b) ? b : null;
        final p = '${s['studentProfile'] ?? ''}';
        _photoPath = p.isEmpty ? null : p;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = e.toString();
      });
    }
  }

  int? _ageOf(String dob) {
    final d = DateTime.tryParse(dob);
    if (d == null) return null;
    final now = DateTime.now();
    var age = now.year - d.year;
    if (now.month < d.month || (now.month == d.month && now.day < d.day)) age--;
    return age;
  }

  Future<void> _pickDob() async {
    final initial = DateTime.tryParse(_dob) ?? DateTime(DateTime.now().year - 18, 1, 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1950),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() => _dob = DateFormat('yyyy-MM-dd').format(picked));
    }
  }

  Future<void> _changePhoto() async {
    final shot = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
      maxWidth: 1024,
    );
    if (shot == null) return;
    setState(() => _uploadingPhoto = true);
    try {
      final auth = context.read<AuthState>();
      final res = await ApiService.uploadStudentProfilePhoto(
        studentId: _studentId,
        userId: _userIdOf(auth),
        file: shot,
      );
      if (!mounted) return;
      final p = '${res['studentProfile'] ?? ''}';
      setState(() {
        if (p.isNotEmpty) _photoPath = p;
        _uploadingPhoto = false;
      });
      toast(context, 'Profile photo updated');
    } catch (e) {
      if (!mounted) return;
      setState(() => _uploadingPhoto = false);
      toast(context, e.toString(), success: false);
    }
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      toast(context, 'Name cannot be empty', success: false);
      return;
    }
    if (_dob.isNotEmpty) {
      final age = _ageOf(_dob);
      if (age == null || age < 16) {
        toast(context, 'Student age must be above 16.', success: false);
        return;
      }
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save changes?'),
        content: const Text('Your profile details will be updated.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _saving = true);
    try {
      final auth = context.read<AuthState>();
      await ApiService.updateStudentDetails(
        studentId: _studentId,
        userId: _userIdOf(auth),
        fields: {
          'name': _name.text.trim(),
          'dateOfBirth': _dob,
          'email': _email.text.trim(),
          'phone': _phone.text.trim(),
          'gender': _gender ?? '',
          'bloodGroup': _blood ?? '',
        },
      );
      if (!mounted) return;
      setState(() => _saving = false);
      toast(context, 'Changes saved successfully');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      toast(context, e.toString(), success: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(title: const Text('Edit Profile')),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_loadError!,
                          textAlign: TextAlign.center,
                          style: AppTheme.body(size: 13, color: AppColors.ink500)),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Center(
                        child: GestureDetector(
                          onTap: _uploadingPhoto ? null : _changePhoto,
                          child: Stack(
                            alignment: Alignment.bottomRight,
                            children: [
                              ClipOval(
                                child: SizedBox(
                                  width: 84,
                                  height: 84,
                                  child: _uploadingPhoto
                                      ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                                      : (_photoPath != null
                                          ? Image.network(
                                              ApiService.uploadUrl(_photoPath!),
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, __, ___) =>
                                                  AppAvatar(_name.text, size: 84),
                                            )
                                          : AppAvatar(_name.text, size: 84)),
                                ),
                              ),
                              CircleAvatar(
                                radius: 12,
                                backgroundColor: AppColors.gold600,
                                child: Icon(Icons.camera_alt_rounded, size: 13, color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      TextField(
                        controller: _name,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(labelText: 'Full name', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 12),
                      InkWell(
                        onTap: _pickDob,
                        child: InputDecorator(
                          decoration: const InputDecoration(labelText: 'Date of birth', border: OutlineInputBorder()),
                          child: Text(_dob.isEmpty ? 'Select date' : _dob,
                              style: AppTheme.body(size: 14, color: AppColors.ink900)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(labelText: 'Phone', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: _gender,
                        items: [for (final g in _genders) DropdownMenuItem(value: g, child: Text(g))],
                        onChanged: (v) => setState(() => _gender = v),
                        decoration: const InputDecoration(labelText: 'Gender', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: _blood,
                        items: [for (final b in _bloodGroups) DropdownMenuItem(value: b, child: Text(b))],
                        onChanged: (v) => setState(() => _blood = v),
                        decoration: const InputDecoration(labelText: 'Blood group', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton(
                        onPressed: _saving ? null : _save,
                        child: _saving
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('Save changes'),
                      ),
                    ],
                  ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════
//  FEES  (mirrors web StudentFeesTab + StudentFeeSubmitModal)
// ════════════════════════════════════════════════════════════════
double _n(dynamic v) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);
String _inr(double v) => '₹${NumberFormat.decimalPattern('en_IN').format(v.round())}';

String _receiptStatus(Map r) => (r['status'] ?? 'Confirmed').toString();

double _paid(Map item) => ((item['receipts'] as List?) ?? [])
    .whereType<Map>()
    .where((r) => _receiptStatus(r) == 'Confirmed')
    .fold(0.0, (a, r) => a + _n(r['amount']));

double _pending(Map item) => ((item['receipts'] as List?) ?? [])
    .whereType<Map>()
    .where((r) => _receiptStatus(r) == 'Pending Review')
    .fold(0.0, (a, r) => a + _n(r['amount']));

double _payable(Map item) => _n(item['amount']) - _paid(item) - _pending(item);

String _itemStatus(Map item) {
  final amount = _n(item['amount']);
  final paid = _paid(item);
  if (amount <= 0) return 'Not Set';
  if (paid >= amount) return 'Paid';
  if (paid > 0) return 'Partial';
  if (_pending(item) > 0) return 'In Review';
  return 'Pending';
}

Color _statusTone(String s) {
  switch (s) {
    case 'Paid':
    case 'Confirmed':
      return AppColors.signalGreen;
    case 'Partial':
    case 'In Review':
    case 'Pending Review':
      return AppColors.signalAmber;
    case 'Rejected':
      return AppColors.signalRed;
    default:
      return AppColors.ink400;
  }
}

class _FeeEntry {
  final Map<String, dynamic> item;
  final int semesterNumber;
  _FeeEntry(this.item, this.semesterNumber);
}

class _FeeGroup {
  final String title;
  final double sortKey;
  final List<_FeeEntry> entries = [];
  _FeeGroup(this.title, this.sortKey);
}

List<_FeeGroup> _buildGroups(List fees) {
  final groups = <_FeeGroup>[];
  final yearMap = <int, _FeeGroup>{};
  for (final sem in fees.whereType<Map>()) {
    final semNo = (sem['semesterNumber'] as num?)?.toInt() ?? 0;
    final items = ((sem['items'] as List?) ?? []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    final semEntries = <_FeeEntry>[];
    for (final item in items) {
      if (item['feeScope'] == 'Year') {
        final yn = (item['yearNumber'] as num?)?.toInt() ?? ((semNo + 1) ~/ 2);
        final g = yearMap.putIfAbsent(yn, () {
          final ng = _FeeGroup('Year $yn', (yn - 1) * 2 + 0.5);
          groups.add(ng);
          return ng;
        });
        g.entries.add(_FeeEntry(item, semNo));
      } else {
        semEntries.add(_FeeEntry(item, semNo));
      }
    }
    if (semEntries.isNotEmpty || items.isEmpty) {
      final g = _FeeGroup('Semester $semNo', semNo.toDouble());
      g.entries.addAll(semEntries);
      groups.add(g);
    }
  }
  groups.sort((a, b) => a.sortKey.compareTo(b.sortKey));
  return groups;
}

class StudentFeesScreen extends StatefulWidget {
  const StudentFeesScreen({super.key});

  @override
  State<StudentFeesScreen> createState() => _StudentFeesScreenState();
}

class _StudentFeesScreenState extends State<StudentFeesScreen> {
  bool _loading = true;
  String? _error;
  String _studentId = '';
  List _fees = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final sid = context.read<AuthState>().studentId;
    if (sid == null) {
      setState(() {
        _loading = false;
        _error = 'Student record not linked. Please contact your college admin.';
      });
      return;
    }
    _studentId = sid;
    try {
      final s = await ApiService.getStudentRaw(sid);
      if (!mounted) return;
      setState(() {
        _fees = (s['fees'] as List?) ?? [];
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _openPay(_FeeEntry entry, {Map<String, dynamic>? receipt}) async {
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FeePaymentSheet(
        studentId: _studentId,
        item: entry.item,
        semesterNumber: entry.semesterNumber,
        receipt: receipt,
      ),
    );
    if (done == true) _load();
  }

  Future<void> _viewReceipt(String path) async {
    bool ok = false;
    try {
      ok = await launchUrl(Uri.parse(ApiService.uploadUrl(path)), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok && mounted) toast(context, 'Could not open the receipt', success: false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error!, textAlign: TextAlign.center, style: AppTheme.body(size: 13, color: AppColors.ink500)),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: () {
                setState(() {
                  _loading = true;
                  _error = null;
                });
                _load();
              },
              child: const Text('Retry'),
            ),
          ]),
        ),
      );
    }

    double total = 0, paid = 0, pending = 0;
    for (final sem in _fees.whereType<Map>()) {
      for (final it in ((sem['items'] as List?) ?? []).whereType<Map>()) {
        total += _n(it['amount']);
        paid += _paid(it);
        pending += _pending(it);
      }
    }
    final due = total - paid;
    final groups = _buildGroups(_fees);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Text('Fees', style: AppTheme.display(size: 20)),
          const SizedBox(height: 4),
          Text('Add your payment proof — it counts once verified by the office.',
              style: AppTheme.body(size: 12, color: AppColors.ink500)),
          const SizedBox(height: 14),
          AppCard(
            child: Column(children: [
              _sumRow('Total fees', _inr(total)),
              _sumRow('Paid (verified)', _inr(paid), color: AppColors.signalGreen),
              _sumRow('Awaiting verification', _inr(pending), color: AppColors.signalAmber),
              _sumRow('Balance due', _inr(due), color: due > 0 ? AppColors.signalRed : AppColors.signalGreen),
            ]),
          ),
          const SizedBox(height: 12),
          if (_fees.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('No fee records on file yet.',
                  style: AppTheme.body(size: 12.5, color: AppColors.ink500)),
            ),
          for (final g in groups) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
              child: Text(g.title, style: AppTheme.display(size: 14)),
            ),
            if (g.entries.isEmpty)
              Text('No fee items.', style: AppTheme.body(size: 12, color: AppColors.ink500)),
            for (final e in g.entries) _itemCard(e),
          ],
        ],
      ),
    );
  }

  Widget _sumRow(String label, String value, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(label, style: AppTheme.body(size: 12.5, color: AppColors.ink500))),
          Text(value, style: AppTheme.body(size: 13, weight: FontWeight.w700, color: color ?? AppColors.ink900)),
        ]),
      );

  Widget _itemCard(_FeeEntry e) {
    final item = e.item;
    final amount = _n(item['amount']);
    final status = _itemStatus(item);
    final receipts = ((item['receipts'] as List?) ?? []).whereType<Map>().map((r) => r.cast<String, dynamic>()).toList();
    final canPay = amount > 0 && _payable(item) > 0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text('${item['feeType'] ?? 'Fee'}',
                  style: AppTheme.body(size: 13, weight: FontWeight.w700, color: AppColors.ink900)),
            ),
            AppBadge(status, tone: _statusTone(status)),
          ]),
          const SizedBox(height: 4),
          Text(
            '${_inr(amount)} · Paid ${_inr(_paid(item))}'
            '${_pending(item) > 0 ? ' · In review ${_inr(_pending(item))}' : ''}',
            style: AppTheme.body(size: 11.5, color: AppColors.ink500),
          ),
          for (final r in receipts) ...[
            const Divider(height: 18),
            Row(children: [
              Expanded(
                child: Text(
                  '${_inr(_n(r['amount']))} · ${r['mode'] ?? ''} · ${('${r['date'] ?? ''}').length >= 10 ? ('${r['date']}').substring(0, 10) : ''}',
                  style: AppTheme.body(size: 12, color: AppColors.ink900),
                ),
              ),
              AppBadge(
                _receiptStatus(r) == 'Confirmed'
                    ? 'Verified'
                    : _receiptStatus(r) == 'Rejected'
                        ? 'Reupload requested'
                        : 'Awaiting verification',
                tone: _statusTone(_receiptStatus(r)),
              ),
            ]),
            if (_receiptStatus(r) == 'Rejected' && '${r['reuploadReason'] ?? ''}'.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Reason: ${r['reuploadReason']}',
                    style: AppTheme.body(size: 11, color: AppColors.signalRed)),
              ),
            Row(children: [
              if ('${r['receiptFileUrl'] ?? ''}'.isNotEmpty)
                TextButton(
                  onPressed: () => _viewReceipt('${r['receiptFileUrl']}'),
                  child: const Text('View receipt'),
                ),
              if (_receiptStatus(r) == 'Rejected')
                TextButton(
                  onPressed: () => _openPay(e, receipt: r),
                  child: const Text('Re-upload'),
                ),
            ]),
          ],
          if (canPay) ...[
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _openPay(e),
                icon: const Icon(Icons.add_rounded),
                label: Text('Add payment (up to ${_inr(_payable(item))})'),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

class _FeePaymentSheet extends StatefulWidget {
  final String studentId;
  final Map<String, dynamic> item;
  final int semesterNumber;
  final Map<String, dynamic>? receipt; // non-null => resubmit
  const _FeePaymentSheet({
    required this.studentId,
    required this.item,
    required this.semesterNumber,
    this.receipt,
  });

  @override
  State<_FeePaymentSheet> createState() => _FeePaymentSheetState();
}

class _FeePaymentSheetState extends State<_FeePaymentSheet> {
  static const _modes = ['UPI', 'Cash', 'Bank Transfer', 'Cheque', 'Card', 'Other'];

  late final TextEditingController _amount;
  late String _date;
  late String _mode;
  XFile? _file;
  bool _busy = false;
  String? _error;

  bool get _isResubmit => widget.receipt != null;

  double get _maxAmount {
    final r = widget.receipt;
    return _payable(widget.item) +
        (_isResubmit && r != null && _receiptStatus(r) == 'Pending Review' ? _n(r['amount']) : 0);
  }

  @override
  void initState() {
    super.initState();
    final r = widget.receipt;
    _amount = TextEditingController(text: r != null ? '${_n(r['amount'])}' : '');
    final rd = '${r?['date'] ?? ''}';
    _date = (r != null && rd.length >= 10) ? rd.substring(0, 10) : DateFormat('yyyy-MM-dd').format(DateTime.now());
    final m = '${r?['mode'] ?? 'UPI'}';
    _mode = _modes.contains(m) ? m : 'UPI';
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_date) ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (picked != null) setState(() => _date = DateFormat('yyyy-MM-dd').format(picked));
  }

  Future<void> _pickFile() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
    );
    final path = res?.files.single.path;
    if (path == null) return;
    final f = XFile(path, name: res!.files.single.name);
    if (await f.length() > 5 * 1024 * 1024) {
      setState(() => _error = 'File must be under 5MB.');
      return;
    }
    setState(() {
      _file = f;
      _error = null;
    });
  }

  Future<void> _submit() async {
    final amt = double.tryParse(_amount.text.trim()) ?? 0;
    if (amt <= 0) return setState(() => _error = 'Enter a valid amount.');
    if (amt > _maxAmount) {
      return setState(() => _error = 'Amount exceeds remaining balance of ${_inr(_maxAmount)}.');
    }
    if (!_isResubmit && _file == null) {
      return setState(() => _error = 'Upload your payment receipt or proof.');
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final userId = _userIdOf(context.read<AuthState>());
      Map<String, dynamic>? uploaded;
      if (_file != null) {
        uploaded = await ApiService.uploadStudentFile(
          studentId: widget.studentId,
          file: _file!,
          userId: userId,
        );
      }
      if (_isResubmit) {
        await ApiService.resubmitStudentFeeReceipt(
          studentId: widget.studentId,
          receiptId: '${widget.receipt!['_id'] ?? widget.receipt!['id']}',
          amount: amt,
          date: _date,
          mode: _mode,
          receiptFileUrl: uploaded?['fileUrl']?.toString(),
          receiptFileName: uploaded?['fileName']?.toString(),
          userId: userId,
        );
      } else {
        await ApiService.submitStudentFeePayment(
          studentId: widget.studentId,
          semesterNumber: widget.semesterNumber,
          itemId: '${widget.item['id'] ?? widget.item['_id']}',
          amount: amt,
          date: _date,
          mode: _mode,
          receiptFileUrl: '${uploaded?['fileUrl'] ?? ''}',
          receiptFileName: '${uploaded?['fileName'] ?? ''}',
          userId: userId,
        );
      }
      if (!mounted) return;
      toast(context, _isResubmit
          ? 'Receipt re-submitted — awaiting verification'
          : 'Payment submitted — awaiting verification');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_isResubmit ? 'Re-upload receipt' : 'Add payment', style: AppTheme.display(size: 16)),
            const SizedBox(height: 4),
            Text('${widget.item['feeType'] ?? 'Fee'} — you can still pay ${_inr(_maxAmount)}',
                style: AppTheme.body(size: 12, color: AppColors.ink500)),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'Amount paid', prefixText: '₹ ', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: InkWell(
                  onTap: _busy ? null : _pickDate,
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: 'Date', border: OutlineInputBorder()),
                    child: Text(_date),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _mode,
                  items: [for (final m in _modes) DropdownMenuItem(value: m, child: Text(m))],
                  onChanged: _busy ? null : (v) => setState(() => _mode = v ?? 'UPI'),
                  decoration: const InputDecoration(labelText: 'Mode', border: OutlineInputBorder()),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickFile,
              icon: const Icon(Icons.attach_file_rounded),
              label: Text(
                _file?.name ??
                    (_isResubmit
                        ? (widget.receipt!['receiptFileName']?.toString() ?? 'Keep current file')
                        : 'Choose receipt (PDF, JPG, PNG)'),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: AppTheme.body(size: 12, color: AppColors.signalRed)),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(_isResubmit ? 'Re-submit' : 'Submit'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
