import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../widgets/student/flutter__async_screen.dart';
import 'master_person_attendance_screen.dart';
import '../../utils/attendance_exporter.dart';

// Staff Statistics lives in its own file; re-exported so existing imports keep working.
export 'master_staff_stats_screen.dart';
export 'master_assessment_reports_screen.dart';

// ════════════════════════════════════════════════════════════════
//  Shared helpers
// ════════════════════════════════════════════════════════════════
double? _d(dynamic v) => v is num ? v.toDouble() : null;
int _i(dynamic v) => v is num ? v.toInt() : 0;
String _s(dynamic v) => v == null ? '' : v.toString();
String _pct(double? v, {int digits = 1}) =>
    v == null ? '—' : '${v.toStringAsFixed(digits)}%';

Color _pctColor(double? v) {
  if (v == null) return AppColors.ink400;
  if (v >= 95) return AppColors.signalGreen;
  if (v >= 85) return const Color(0xFF21B5B8); // teal
  if (v >= 75) return AppColors.gold600;
  return AppColors.signalRed;
}

Color _statusTone(String s) {
  switch (s.toLowerCase()) {
    case 'present':
      return AppColors.signalGreen;
    case 'absent':
      return AppColors.signalRed;
    case 'late':
      return AppColors.signalAmber;
    case 'leave':
      return AppColors.gold600;
    case 'half':
      return const Color(0xFF21B5B8);
    default:
      return AppColors.ink400;
  }
}

List<Map<String, dynamic>> _maps(dynamic v) => (v is List ? v : const [])
    .whereType<Map>()
    .map((e) => e.cast<String, dynamic>())
    .toList();

bool _isYmd(String? s) =>
    s != null && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s);

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

String _istToday() => _ymd(DateTime.now());

String _shiftAnchor(String win, String anchor, int dir) {
  final now = DateTime.now();
  var base = (_isYmd(anchor))
      ? DateTime.parse(anchor)
      : DateTime(now.year, now.month, now.day);
  switch (win) {
    case 'today':
    case 'hourly':
      base = base.add(Duration(days: dir));
      break;
    case 'weekly':
      base = base.add(Duration(days: 7 * dir));
      break;
    case 'monthly':
      base = DateTime(base.year, base.month + dir, 1);
      break;
    case 'quarterly':
      base = DateTime(base.year, base.month + 3 * dir, 1);
      break;
    case 'annual':
      base = DateTime(base.year + dir, 1, 1);
      break;
  }
  return _ymd(base);
}

String _fmtTime(dynamic t) {
  final s = _s(t);
  if (s.isEmpty) return '';
  // Accept "HH:mm" or full ISO. Show a compact "h:mm AM/PM".
  try {
    final dt =
        DateTime.parse(s.length > 5 && s.contains('T') ? s : '1970-01-01T$s');
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final m = dt.minute.toString().padLeft(2, '0');
    final ap = dt.hour >= 12 ? 'PM' : 'AM';
    return '$h:$m $ap';
  } catch (_) {
    return s;
  }
}

// ════════════════════════════════════════════════════════════════
//  Constants
// ════════════════════════════════════════════════════════════════
const _kinds = <String, String>{
  'teacher': 'Teachers',
  'student': 'Students',
  'director': 'Directors',
};

const _windows = <(String, String)>[
  ('today', 'Today'),
  ('weekly', 'Weekly'),
  ('monthly', 'Monthly'),
  ('quarterly', 'Quarterly'),
  ('annual', 'Annual'),
  ('custom', 'Custom'),
  ('hourly', 'Hourly'),
];

const _sorts = <(String, String)>[
  ('name', 'Name A to Z'),
  ('pct_asc', 'Lowest attendance'),
  ('pct_desc', 'Highest attendance'),
  ('absent', 'Most absences'),
];

const _pageSize = 10;
const _teal = Color(0xFF21B5B8);
const _lateColor = Color(0xFFC08E58);
const _hairline = Color(0x14000000);
const _pageBg = Color(0xFFF6F7F9);

// ════════════════════════════════════════════════════════════════
//  Shared UI widgets
// ════════════════════════════════════════════════════════════════

/// Full-width segmented control (equal-width segments, thumb friendly).
class _Segmented extends StatelessWidget {
  final List<(String, String)> items;
  final String active;
  final ValueChanged<String> onChanged;
  const _Segmented(
      {required this.items, required this.active, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFE9ECF1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (final it in items)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(it.$1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: active == it.$1 ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                    boxShadow: active == it.$1
                        ? [
                            BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 4,
                                offset: const Offset(0, 1))
                          ]
                        : null,
                  ),
                  child: Text(
                    it.$2,
                    style: AppTheme.body(
                      size: 13,
                      weight:
                          active == it.$1 ? FontWeight.w700 : FontWeight.w500,
                      color:
                          active == it.$1 ? AppColors.ink900 : AppColors.ink500,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Horizontally scrolling pill chips.
class _ChipRow extends StatelessWidget {
  final List<(String, String)> items;
  final String active;
  final ValueChanged<String> onChanged;
  const _ChipRow(
      {required this.items, required this.active, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, idx) {
          final it = items[idx];
          final on = it.$1 == active;
          return GestureDetector(
            onTap: () => onChanged(it.$1),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? AppColors.ink900 : Colors.white,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(
                    color: on ? AppColors.ink900 : const Color(0x1F000000)),
              ),
              child: Text(
                it.$2,
                style: AppTheme.body(
                  size: 13,
                  weight: on ? FontWeight.w600 : FontWeight.w500,
                  color: on ? Colors.white : AppColors.ink500,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Custom square checkbox.
class _CheckBox extends StatelessWidget {
  final bool checked;
  final bool partial;
  final String label;
  final ValueChanged<bool> onChange;
  const _CheckBox({
    required this.checked,
    required this.onChange,
    required this.label,
    this.partial = false,
  });

  @override
  Widget build(BuildContext context) {
    final on = checked || partial;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChange(!checked),
      child: Semantics(
        label: label,
        checked: partial ? false : checked,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: on ? AppColors.ink900 : Colors.white,
              border: Border.all(
                  color: on ? AppColors.ink900 : const Color(0xFFD1D5DB),
                  width: 1.5),
              borderRadius: BorderRadius.circular(7),
            ),
            child: on
                ? Icon(
                    partial ? Icons.remove_rounded : Icons.check_rounded,
                    size: 15,
                    color: Colors.white,
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

/// Compact prev / next pagination.
class _Pager extends StatelessWidget {
  final int page;
  final int totalPages;
  final ValueChanged<int> onChange;
  const _Pager(
      {required this.page, required this.totalPages, required this.onChange});

  @override
  Widget build(BuildContext context) {
    if (totalPages <= 1) return const SizedBox.shrink();
    Widget btn(IconData icon, String label, bool enabled, VoidCallback tap,
        {bool iconRight = false}) {
      final fg = enabled ? AppColors.ink900 : AppColors.ink400;
      return Expanded(
        child: GestureDetector(
          onTap: enabled ? tap : null,
          child: Container(
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _hairline),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!iconRight) Icon(icon, size: 18, color: fg),
                if (!iconRight) const SizedBox(width: 4),
                Text(label,
                    style: AppTheme.body(
                        size: 13, weight: FontWeight.w600, color: fg)),
                if (iconRight) const SizedBox(width: 4),
                if (iconRight) Icon(icon, size: 18, color: fg),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        children: [
          btn(Icons.chevron_left_rounded, 'Prev', page > 1,
              () => onChange(page - 1)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text('$page / $totalPages',
                style: AppTheme.body(
                    size: 12.5,
                    weight: FontWeight.w600,
                    color: AppColors.ink500)),
          ),
          btn(Icons.chevron_right_rounded, 'Next', page < totalPages,
              () => onChange(page + 1),
              iconRight: true),
        ],
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════
//  ATTENDANCE REPORTS
//  GET /api/master-dashboard/attendance-report
// ════════════════════════════════════════════════════════════════
class MasterAttendanceReportsScreen extends StatefulWidget {
  const MasterAttendanceReportsScreen({super.key});

  @override
  State<MasterAttendanceReportsScreen> createState() =>
      _MasterAttendanceReportsScreenState();
}

class _MasterAttendanceReportsScreenState
    extends State<MasterAttendanceReportsScreen> {
  // ── filters / navigation state ────────────────────────────────
  String _kind = 'teacher';
  String _win = 'today';
  String _anchor = ''; // yyyy-mm-dd, empty = "current"
  String _from = '';
  String _to = '';
  String? _periodParam; // null = auto, 'all' = every period, else label
  String _collegeId = '';
  String _query = '';
  String _sort = 'name';

  // ── paging / data ─────────────────────────────────────────────
  int _page = 1;
  int _total = 0;
  List<Map<String, dynamic>> _rows = [];
  Map<String, dynamic> _summary = {};
  Map<String, dynamic> _range = {};
  String _today = '';
  List<Map<String, dynamic>> _periods = [];
  String _periodLabel = '';
  int _unscheduled = 0;

  // ── UI state ──────────────────────────────────────────────────
  bool _loading = true;
  String? _error;
  bool _selectMode = false;
  Set<String> _selected = {};
  String _busy = '';

  // ── misc ──────────────────────────────────────────────────────
  List<Map<String, dynamic>> _colleges = [];
  final _search = TextEditingController();
  final _listTop = GlobalKey();

  bool get _tracked => _kind != 'director';
  bool get _hourly => _win == 'hourly';
  bool get _filtersActive => _collegeId.isNotEmpty || _sort != 'name';

  bool get _atLatest {
    if (_win == 'custom') return true;
    final to = _s(_range['to']);
    final today = _today.isNotEmpty ? _today : _istToday();
    if (to.isEmpty) return true;
    return to.compareTo(today) >= 0;
  }

  @override
  void initState() {
    super.initState();
    _today = _istToday();
    _loadColleges();
    _load(reset: true);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  // ── data loading ──────────────────────────────────────────────
  Future<void> _loadColleges() async {
    try {
      final cs = await ApiService.getColleges();
      if (!mounted) return;
      setState(() => _colleges = [
            for (final c in cs) {'id': c.id, 'name': c.name}
          ]);
    } catch (_) {}
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _page = 1;
      });
    }
    try {
      final res = await ApiService.getMasterAttendanceReport(
        kind: _kind,
        window: _win,
        date: _anchor.isNotEmpty ? _anchor : null,
        from: _win == 'custom' && _from.isNotEmpty ? _from : null,
        to: _win == 'custom' && _to.isNotEmpty ? _to : null,
        period: _hourly
            ? (_periodParam == null
                ? null
                : (_periodParam == 'all' ? '__all__' : _periodParam))
            : null,
        collegeId: _collegeId.isNotEmpty ? _collegeId : null,
        q: _query.isNotEmpty ? _query : null,
        sort: _sort,
        page: _page,
        limit: _pageSize,
      );
      if (!mounted) return;
      final r = (res is Map) ? res : const <String, dynamic>{};
      final incoming = _maps(r['rows']);
      setState(() {
        _rows = incoming;
        _summary = (r['summary'] as Map?)?.cast<String, dynamic>() ?? {};
        _range = (r['range'] as Map?)?.cast<String, dynamic>() ?? {};
        _today = _s(r['today']).isEmpty ? _istToday() : _s(r['today']);
        _periods = _maps(r['periods']);
        _periodLabel = _s(r['period']);
        _unscheduled = _i(r['unscheduled']);
        _total = _i(r['total']).clamp(0, 1 << 30);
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

  // ── tiny state helpers ────────────────────────────────────────
  void _setKind(String k) {
    if (k == _kind) return;
    setState(() {
      _kind = k;
      _page = 1;
      _selected = {};
      _selectMode = false;
    });
    _load(reset: true);
  }

  void _setWindow(String w) {
    setState(() {
      _win = w;
      _anchor = '';
      _from = '';
      _to = '';
      _periodParam = null;
      _page = 1;
    });
    _load(reset: true);
  }

  void _stepWindow(int dir) {
    setState(() {
      _anchor = _shiftAnchor(_win, _anchor, dir);
      _page = 1;
    });
    _load(reset: true);
  }

  void _goNow() {
    setState(() {
      _anchor = '';
      _page = 1;
    });
    _load(reset: true);
  }

  void _setPeriod(String? label) {
    setState(() {
      _periodParam = label;
      _page = 1;
    });
    _load(reset: true);
  }

  Future<void> _pickAnchorDate() async {
    final now = DateTime.now();
    final initial = _isYmd(_anchor)
        ? DateTime.parse(_anchor)
        : DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (picked == null) return;
    setState(() {
      _anchor = _ymd(picked);
      _page = 1;
    });
    _load(reset: true);
  }

  Future<void> _pickCustomDate({required bool isFrom}) async {
    final now = DateTime.now();
    final cur = isFrom ? _from : _to;
    final initial = _isYmd(cur) ? DateTime.parse(cur) : now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (picked == null) return;
    final s = _ymd(picked);
    setState(() {
      if (isFrom) {
        _from = s;
      } else {
        _to = s;
      }
      _page = 1;
    });
    _load(reset: true);
  }

  void _applyFilters(String sort, String collegeId) {
    setState(() {
      _sort = sort;
      _collegeId = collegeId;
      _page = 1;
    });
    _load(reset: true);
  }

  void _submitSearch(String v) {
    setState(() {
      _query = v.trim();
      _page = 1;
    });
    _load(reset: true);
  }

  void _clearSearch() {
    _search.clear();
    setState(() {
      _query = '';
      _page = 1;
    });
    _load(reset: true);
  }

  Future<void> _setPage(int p) async {
    if (p == _page) return;
    setState(() => _page = p);
    await _load();
    final c = _listTop.currentContext;
    if (c != null && c.mounted) {
      Scrollable.ensureVisible(c,
          duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  // ── selection ─────────────────────────────────────────────────
  List<String> get _pageIds =>
      _rows.map((r) => _s(r['id'])).where((id) => id.isNotEmpty).toList();

  bool get _allOnPage =>
      _pageIds.isNotEmpty && _pageIds.every(_selected.contains);
  bool get _someOnPage => _pageIds.any(_selected.contains) && !_allOnPage;

  void _toggleOne(String id, bool on) {
    if (id.isEmpty) return;
    setState(() {
      final n = Set<String>.from(_selected);
      on ? n.add(id) : n.remove(id);
      _selected = n;
    });
  }

  void _toggleAllOnPage(bool on) {
    setState(() {
      final n = Set<String>.from(_selected);
      for (final id in _pageIds) {
        on ? n.add(id) : n.remove(id);
      }
      _selected = n;
    });
  }

  // ── filter sheet (sort + college) ─────────────────────────────
  void _showFilterSheet() {
    var sort = _sort;
    var college = _collegeId;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          Widget choice(String label, bool on, VoidCallback tap) => GestureDetector(
                onTap: () => setSheet(tap),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: on ? AppColors.ink900 : Colors.white,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                        color:
                            on ? AppColors.ink900 : const Color(0x1F000000)),
                  ),
                  child: Text(label,
                      style: AppTheme.body(
                          size: 13,
                          weight: on ? FontWeight.w600 : FontWeight.w500,
                          color: on ? Colors.white : AppColors.ink500)),
                ),
              );

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      margin: const EdgeInsets.only(top: 10, bottom: 6),
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFD1D5DB),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('Filters',
                              style: AppTheme.body(
                                  size: 17,
                                  weight: FontWeight.w700,
                                  color: AppColors.ink900)),
                        ),
                        TextButton(
                          onPressed: () => setSheet(() {
                            sort = 'name';
                            college = '';
                          }),
                          child: const Text('Reset'),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_tracked && !_hourly) ...[
                            Text('Sort by',
                                style: AppTheme.body(
                                    size: 12,
                                    weight: FontWeight.w600,
                                    color: AppColors.ink500)),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final s in _sorts)
                                  choice(s.$2, sort == s.$1,
                                      () => sort = s.$1),
                              ],
                            ),
                            const SizedBox(height: 20),
                          ],
                          Text('College',
                              style: AppTheme.body(
                                  size: 12,
                                  weight: FontWeight.w600,
                                  color: AppColors.ink500)),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              choice('All colleges', college.isEmpty,
                                  () => college = ''),
                              for (final c in _colleges)
                                choice(_s(c['name']), college == _s(c['id']),
                                    () => college = _s(c['id'])),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.ink900,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _applyFilters(sort, college);
                        },
                        child: Text('Apply filters',
                            style: AppTheme.body(
                                size: 14,
                                weight: FontWeight.w600,
                                color: Colors.white)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ── export ────────────────────────────────────────────────────
  void _showExportSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 6),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD1D5DB),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 2),
                child: Text(
                  _selected.isNotEmpty
                      ? '${_selected.length} selected ${_kinds[_kind]!.toLowerCase()}'
                      : '$_total ${_hourly ? 'records' : _kinds[_kind]!.toLowerCase()} matching filters',
                  style: AppTheme.body(
                      size: 14,
                      weight: FontWeight.w700,
                      color: AppColors.ink900),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  _hourly
                      ? '${_s(_range['label'])}${_periodLabel.isNotEmpty ? ' | $_periodLabel' : ' | all periods'}'
                      : _s(_range['label']),
                  style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.grid_on_rounded,
                    color: AppColors.signalGreen),
                title: Text('Excel (.xlsx)',
                    style: AppTheme.body(size: 14, weight: FontWeight.w600)),
                onTap: () {
                  Navigator.pop(ctx);
                  _doExport('xlsx');
                },
              ),
              ListTile(
                leading: const Icon(Icons.picture_as_pdf_outlined,
                    color: AppColors.signalRed),
                title: Text('PDF (.pdf)',
                    style: AppTheme.body(size: 14, weight: FontWeight.w600)),
                onTap: () {
                  Navigator.pop(ctx);
                  _doExport('pdf');
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Downloads exactly what the master is looking at (same filters), or only
  /// the ticked people. Mirrors the web `doExport` in MasterAttendanceReports.
  Future<void> _doExport(String fmt) async {
    if (_busy.isNotEmpty) return;
    setState(() => _busy = fmt);
    try {
      final picked = _selected.isNotEmpty;
      // pin the exact period on screen (an empty period means "all periods")
      final pinned = _hourly ? (_periodLabel.isNotEmpty ? _periodLabel : '__all__') : null;
      final res = await ApiService.getMasterAttendanceReport(
        kind: _kind,
        window: _win,
        date: _anchor.isNotEmpty ? _anchor : null,
        from: _win == 'custom' && _from.isNotEmpty ? _from : null,
        to: _win == 'custom' && _to.isNotEmpty ? _to : null,
        period: pinned,
        collegeId: !picked && _collegeId.isNotEmpty ? _collegeId : null,
        q: !picked && _query.isNotEmpty ? _query : null,
        ids: picked ? _selected.join(',') : null,
        sort: _sort,
        all: true,
      );
      final rows = _maps(res['rows']);
      if (rows.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('There are no records to download for this selection.')),
          );
        }
        return;
      }
      final range = (res['range'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
      final summary = (res['summary'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
      final collegeName = _colleges
          .firstWhere((c) => _s(c['id']) == _collegeId, orElse: () => const <String, dynamic>{})['name'];
      final scope = <String>[
        if (_collegeId.isNotEmpty && _s(collegeName).isNotEmpty) _s(collegeName),
        if (_query.isNotEmpty) 'Search "$_query"',
      ];
      final windowLabel = _windows.firstWhere((w) => w.$1 == _win, orElse: () => (_win, _win)).$2;
      await exportAttendanceReport(
        format: fmt,
        mode: _hourly ? 'hourly' : 'range',
        kind: _kind,
        rows: rows,
        meta: AttendanceReportMeta(
          kindLabel: _kinds[_kind] == null ? _kind : _s(_kinds[_kind]).replaceAll(RegExp(r's$'), ''),
          windowLabel: windowLabel,
          rangeLabel: _s(range['label']),
          period: _hourly ? _s(res['period']) : '',
          scope: scope,
          selectedCount: picked ? _selected.length : 0,
          count: rows.length,
          avgPct: summary['avgPct'] is num ? summary['avgPct'] as num : null,
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${fmt == 'xlsx' ? 'Excel' : 'PDF'} report ready (${rows.length} records).')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Download failed. Check your connection and try again.')),
      );
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  // ── row tap ───────────────────────────────────────────────────
  void _openPerson(Map<String, dynamic> r) {
    if (!_tracked) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MasterPersonAttendanceScreen(
          kind: _kind,
          personId: _s(r['id']),
        ),
      ),
    );
  }

  // ════════════════════════════════════════════════════════════════
  //  BUILD
  // ════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final showBar = _selectMode && _selected.isNotEmpty;
    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: () => _load(reset: true),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // 1. Header
              const SliverToBoxAdapter(
                child: PageHeader(
                  eyebrow: 'Insights',
                  title: 'Attendance Reports',
                  description:
                      'Live attendance across every college. Pick a window, filter, then download exactly what you see.',
                ),
              ),

              // 2. Controls
              SliverToBoxAdapter(child: _buildControls()),

              // 4. Director notice
              if (_kind == 'director')
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: _buildDirectorNotice(),
                  ),
                ),

              // 5. List header (count + actions)
              SliverToBoxAdapter(
                  child: Container(key: _listTop, child: _buildListHeader())),

              // 6. Body
              ..._buildBody(),

              // 7. Pagination
              if (!_loading && _error == null && _total > _pageSize)
                SliverToBoxAdapter(
                  child: _Pager(
                    page: _page,
                    totalPages: (_total / _pageSize).ceil(),
                    onChange: _setPage,
                  ),
                ),

              SliverToBoxAdapter(child: SizedBox(height: showBar ? 96 : 28)),
            ],
          ),
        ),
        if (showBar)
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: _buildSelectionBar(),
          ),
      ],
    );
  }

  // ── Controls block ────────────────────────────────────────────
  Widget _buildControls() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // person type
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _Segmented(
            items: const [
              ('teacher', 'Teachers'),
              ('student', 'Students'),
              ('director', 'Directors'),
            ],
            active: _kind,
            onChanged: _setKind,
          ),
        ),
        const SizedBox(height: 12),

        // search + filter button
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 46,
                  child: TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    onSubmitted: _submitSearch,
                    style: AppTheme.body(size: 13.5, color: AppColors.ink900),
                    decoration: InputDecoration(
                      hintText: _kind == 'teacher'
                          ? 'Search teacher name or ID'
                          : _kind == 'student'
                              ? 'Search student name or roll no'
                              : 'Search director name',
                      hintStyle:
                          AppTheme.body(size: 13, color: AppColors.ink400),
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: _clearSearch,
                            ),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: EdgeInsets.zero,
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: _hairline),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                            color: AppColors.ink900, width: 1.2),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: _showFilterSheet,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: _filtersActive ? AppColors.ink900 : Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: _filtersActive
                                ? AppColors.ink900
                                : _hairline),
                      ),
                      child: Icon(Icons.tune_rounded,
                          size: 20,
                          color: _filtersActive
                              ? Colors.white
                              : AppColors.ink900),
                    ),
                    if (_filtersActive)
                      Positioned(
                        right: -2,
                        top: -2,
                        child: Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(
                            color: AppColors.gold600,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),

        if (_tracked) ...[
          const SizedBox(height: 12),
          _ChipRow(items: _windows, active: _win, onChanged: _setWindow),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _buildWindowNavigator(),
          ),
          if (_hourly) ...[
            const SizedBox(height: 12),
            _ChipRow(
              items: [
                ('all', 'All periods'),
                for (final p in _periods)
                  (_s(p['label']), '${_s(p['label'])} · ${_i(p['count'])}'),
              ],
              active: _periodLabel.isEmpty ? 'all' : _periodLabel,
              onChanged: (v) => _setPeriod(v),
            ),
          ],
        ],
      ],
    );
  }

  // ── Window navigator (prev / label / next / now) ──────────────
  Widget _buildWindowNavigator() {
    final rangeLabel = _s(_range['label']);
    final from = _s(_range['from']);
    final today = _today.isEmpty ? _istToday() : _today;
    final subLabel = _hourly || _win == 'today'
        ? (from == today ? 'Today' : 'Past day')
        : (_atLatest ? 'Current' : 'Past');
    final canPick = _hourly || _win == 'today';

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _hairline),
      ),
      child: _win == 'custom'
          ? _buildCustomRange()
          : Row(
              children: [
                _NavArrow(
                  icon: Icons.chevron_left_rounded,
                  onTap: () => _stepWindow(-1),
                ),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: canPick ? _pickAnchorDate : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (canPick) ...[
                                const Icon(Icons.calendar_today_rounded,
                                    size: 13, color: AppColors.gold600),
                                const SizedBox(width: 6),
                              ],
                              Flexible(
                                child: Text(
                                  rangeLabel.isEmpty ? '—' : rangeLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: AppTheme.body(
                                      size: 14,
                                      weight: FontWeight.w700,
                                      color: AppColors.ink900),
                                ),
                              ),
                            ],
                          ),
                          Text(subLabel,
                              style: AppTheme.body(
                                  size: 11, color: AppColors.ink500)),
                        ],
                      ),
                    ),
                  ),
                ),
                if (!_atLatest)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: GestureDetector(
                      onTap: _goNow,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: AppColors.gold600.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text('Now',
                            style: AppTheme.body(
                                size: 12,
                                weight: FontWeight.w700,
                                color: AppColors.gold600)),
                      ),
                    ),
                  ),
                _NavArrow(
                  icon: Icons.chevron_right_rounded,
                  onTap: _atLatest ? null : () => _stepWindow(1),
                ),
              ],
            ),
    );
  }

  Widget _buildCustomRange() {
    Widget field(String label, String value, {required bool isFrom}) {
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _pickCustomDate(isFrom: isFrom),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFF6F7F9),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              const Icon(Icons.calendar_today_rounded,
                  size: 16, color: AppColors.gold600),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label.toUpperCase(),
                        style:
                            AppTheme.body(size: 9.5, color: AppColors.ink500)),
                    Text(value.isEmpty ? 'Select date' : value,
                        style: AppTheme.body(
                            size: 13,
                            weight: FontWeight.w600,
                            color: AppColors.ink900)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: field('From', _from, isFrom: true)),
            const SizedBox(width: 8),
            Expanded(child: field('To', _to, isFrom: false)),
          ],
        ),
        if (_from.isEmpty || _to.isEmpty) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 2),
            child: Text('Pick both dates. Until then the last 7 days are shown.',
                style: AppTheme.body(size: 11, color: AppColors.ink400)),
          ),
        ],
      ],
    );
  }

  // ── List header ───────────────────────────────────────────────
  Widget _buildListHeader() {
    final start = _total == 0 ? 0 : (_page - 1) * _pageSize + 1;
    final end = (_page * _pageSize).clamp(0, _total);
    final countLabel = _total == 0
        ? '0 results'
        : '$start-$end of $_total ${_hourly ? 'records' : _kinds[_kind]!.toLowerCase()}';
    final exporting = _busy == 'xlsx' || _busy == 'pdf';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(countLabel,
                    style: AppTheme.body(
                        size: 12.5,
                        weight: FontWeight.w600,
                        color: AppColors.ink500)),
              ),
              _ActionButton(
                icon: _selectMode
                    ? Icons.check_box_rounded
                    : Icons.check_box_outlined,
                label: _selectMode ? 'Done' : 'Select',
                primary: false,
                enabled: !_loading && _tracked,
                onTap: () => setState(() {
                  _selectMode = !_selectMode;
                  if (!_selectMode) _selected = {};
                }),
              ),
              const SizedBox(width: 8),
              _ActionButton(
                icon: exporting ? null : Icons.download_rounded,
                label: 'Export',
                busy: exporting,
                primary: true,
                enabled: !_loading && _error == null && _total > 0,
                onTap: _showExportSheet,
              ),
            ],
          ),
          if (_selectMode && _rows.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _hairline),
              ),
              child: Row(
                children: [
                  _CheckBox(
                    checked: _allOnPage,
                    partial: _someOnPage,
                    label: 'Select all on this page',
                    onChange: _toggleAllOnPage,
                  ),
                  const SizedBox(width: 8),
                  Text('Select all on this page',
                      style: AppTheme.body(
                          size: 12.5,
                          weight: FontWeight.w600,
                          color: AppColors.ink900)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ── Selection bar (floating bottom) ───────────────────────────
  Widget _buildSelectionBar() {
    return Material(
      color: AppColors.ink900,
      elevation: 8,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${_selected.length} selected',
                style: AppTheme.body(
                    size: 13, weight: FontWeight.w600, color: Colors.white),
              ),
            ),
            TextButton.icon(
              onPressed: _busy.isEmpty ? () => _doExport('xlsx') : null,
              icon: const Icon(Icons.grid_on_rounded,
                  size: 15, color: Colors.white),
              label: Text('Excel',
                  style: AppTheme.body(
                      size: 12, weight: FontWeight.w600, color: Colors.white)),
            ),
            TextButton.icon(
              onPressed: _busy.isEmpty ? () => _doExport('pdf') : null,
              icon: const Icon(Icons.picture_as_pdf_outlined,
                  size: 15, color: AppColors.gold600),
              label: Text('PDF',
                  style: AppTheme.body(
                      size: 12,
                      weight: FontWeight.w600,
                      color: AppColors.gold600)),
            ),
            IconButton(
              onPressed: () => setState(() => _selected = {}),
              icon: Icon(Icons.close_rounded,
                  size: 18, color: Colors.white.withValues(alpha: 0.7)),
            ),
          ],
        ),
      ),
    );
  }

  // ── Director notice ───────────────────────────────────────────
  Widget _buildDirectorNotice() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF9EC),
        border: Border.all(color: AppColors.gold600.withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded,
              size: 18, color: AppColors.gold600),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Attendance is not recorded for directors yet, so there are no percentages to report. '
              'The roster is listed so it can be downloaded.',
              style: AppTheme.body(size: 12, color: AppColors.ink500),
            ),
          ),
        ],
      ),
    );
  }

  // ── Body slivers ──────────────────────────────────────────────
  List<Widget> _buildBody() {
    if (_loading) {
      return const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          ),
        ),
      ];
    }
    if (_error != null) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Icon(Icons.cloud_off_rounded,
                    size: 36, color: AppColors.ink400),
                const SizedBox(height: 10),
                Text(_error!,
                    textAlign: TextAlign.center,
                    style: AppTheme.body(size: 13, color: AppColors.ink500)),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: () => _load(reset: true),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ];
    }
    if (_rows.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
            child: Column(
              children: [
                const Icon(Icons.search_off_rounded,
                    size: 38, color: AppColors.ink400),
                const SizedBox(height: 10),
                Text(
                  _hourly
                      ? 'No classes were scheduled for this period.'
                      : 'No ${_kinds[_kind]!.toLowerCase()} match the current filters.',
                  textAlign: TextAlign.center,
                  style: AppTheme.body(size: 13, color: AppColors.ink500),
                ),
              ],
            ),
          ),
        ),
      ];
    }
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _hairline),
            ),
            child: Column(
              children: [
                for (var idx = 0; idx < _rows.length; idx++) ...[
                  if (idx > 0)
                    const Divider(
                        height: 1,
                        thickness: 1,
                        indent: 70,
                        color: _hairline),
                  _RowCard(
                    row: _rows[idx],
                    kind: _kind,
                    hourly: _hourly,
                    tracked: _tracked,
                    selectMode: _selectMode,
                    selected: _selected.contains(_s(_rows[idx]['id'])),
                    onTap: _tracked ? () => _openPerson(_rows[idx]) : null,
                    onSelect: (v) => _toggleOne(_s(_rows[idx]['id']), v),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ];
  }
}

// ════════════════════════════════════════════════════════════════
//  Row card
// ════════════════════════════════════════════════════════════════
class _RowCard extends StatelessWidget {
  final Map<String, dynamic> row;
  final String kind;
  final bool hourly;
  final bool tracked;
  final bool selectMode;
  final bool selected;
  final VoidCallback? onTap;
  final ValueChanged<bool> onSelect;

  const _RowCard({
    required this.row,
    required this.kind,
    required this.hourly,
    required this.tracked,
    required this.selectMode,
    required this.selected,
    required this.onTap,
    required this.onSelect,
  });

  InlineSpan _cnt(String label, dynamic v, Color c) => TextSpan(children: [
        TextSpan(
            text: '${v ?? 0} ',
            style: AppTheme.body(
                size: 11, weight: FontWeight.w700, color: AppColors.ink900)),
        TextSpan(
            text: label,
            style: AppTheme.body(size: 11, weight: FontWeight.w600, color: c)),
      ]);

  @override
  Widget build(BuildContext context) {
    final name = _s(row['name']);
    final code = _s(row['code']);
    final college = _s(row['college']);
    final branch = _s(row['branch']);
    final dept = kind == 'student' ? _s(row['extra']) : _s(row['department']);
    final today = _s(row['todayStatus']);
    final status = _s(row['status']);
    final pct = _d(row['pct']);
    final meta = [code, college].where((s) => s.isNotEmpty).join(' · ');
    final second = [branch, dept].where((s) => s.isNotEmpty).join(' · ');
    final dotStatus = hourly ? status : today;
    final todayLabel = today.isEmpty
        ? ''
        : today[0].toUpperCase() + today.substring(1).toLowerCase();

    const gap = TextSpan(text: '   ');

    return InkWell(
      onTap: selectMode ? () => onSelect(!selected) : onTap,
      child: Container(
        color: selected ? const Color(0xFFFFF9EC) : Colors.transparent,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (selectMode) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: _CheckBox(
                  checked: selected,
                  onChange: onSelect,
                  label: 'Select $name',
                ),
              ),
              const SizedBox(width: 6),
            ],

            // Avatar + today's status dot
            Stack(
              clipBehavior: Clip.none,
              children: [
                _Avatar(name: name),
                if (dotStatus.isNotEmpty)
                  Positioned(
                    right: -1,
                    bottom: -1,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: _statusTone(dotStatus),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 12),

            // Middle column
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(
                          size: 14.5,
                          weight: FontWeight.w700,
                          color: AppColors.ink900)),
                  if (meta.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.body(
                              size: 11.5, color: AppColors.ink500)),
                    ),
                  if (second.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(second,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.body(
                              size: 11, color: AppColors.ink400)),
                    ),

                  // Window attendance: thin bar + compact counts
                  if (tracked && !hourly) ...[
                    const SizedBox(height: 8),
                    if (pct == null)
                      Text('No attendance recorded in this window',
                          style: AppTheme.body(
                              size: 11.5, color: AppColors.ink400))
                    else ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: SizedBox(
                          height: 5,
                          child: Stack(
                            children: [
                              Container(color: const Color(0xFFEFF1F5)),
                              FractionallySizedBox(
                                widthFactor: (pct.clamp(0, 100)) / 100,
                                child: Container(color: _pctColor(pct)),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (row['workingDays'] != null) ...[
                        const SizedBox(height: 7),
                        Text.rich(TextSpan(children: [
                          _cnt('P', row['present'], AppColors.signalGreen),
                          gap,
                          _cnt('H', row['half'], _teal),
                          gap,
                          _cnt('L', row['leave'], AppColors.gold600),
                          gap,
                          _cnt('A', row['absent'], AppColors.signalRed),
                          gap,
                          _cnt('Late', row['late'], _lateColor),
                        ])),
                      ],
                    ],
                  ],

                  // Hourly details
                  if (hourly) ...[
                    const SizedBox(height: 6),
                    Text(
                      [row['period'], row['subject'], row['room']]
                          .map(_s)
                          .where((s) => s.isNotEmpty)
                          .join(' · '),
                      style: AppTheme.body(
                          size: 11.5,
                          weight: FontWeight.w600,
                          color: AppColors.ink900),
                    ),
                    if (_i(row['late']) > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text('${_i(row['late'])} min late',
                            style: AppTheme.body(
                                size: 11, color: AppColors.signalAmber)),
                      ),
                    if (_s(row['markedBy']).isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          'Marked by ${_s(row['markedBy'])}'
                          '${_s(row['time']).isNotEmpty ? ' · ${_fmtTime(row['time'])}' : ''}',
                          style: AppTheme.body(
                              size: 11, color: AppColors.ink500),
                        ),
                      ),
                  ],
                ],
              ),
            ),

            // Trailing
            if (tracked && !hourly) ...[
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    pct == null ? '—' : '${pct.toStringAsFixed(0)}%',
                    style: AppTheme.body(
                        size: 18,
                        weight: FontWeight.w800,
                        color: _pctColor(pct)),
                  ),
                  if (todayLabel.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(todayLabel,
                          style: AppTheme.body(
                              size: 10.5,
                              weight: FontWeight.w600,
                              color: _statusTone(today))),
                    ),
                ],
              ),
              if (!selectMode)
                const Padding(
                  padding: EdgeInsets.only(top: 2, left: 2),
                  child: Icon(Icons.chevron_right_rounded,
                      size: 20, color: AppColors.ink400),
                ),
            ],
            if (hourly && status.isNotEmpty) ...[
              const SizedBox(width: 8),
              AppBadge(status, tone: _statusTone(status)),
            ],
          ],
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════
//  Small building blocks used above
// ════════════════════════════════════════════════════════════════
class _NavArrow extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  const _NavArrow({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFFF6F7F9),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon,
              size: 20,
              color: onTap == null ? AppColors.ink400 : AppColors.ink900),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData? icon;
  final String label;
  final bool primary;
  final bool busy;
  final bool enabled;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.primary,
    required this.enabled,
    required this.onTap,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final bg = primary ? AppColors.ink900 : Colors.white;
    final fg = primary ? Colors.white : AppColors.ink900;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              border: Border.all(
                  color: primary ? AppColors.ink900 : const Color(0x22000000)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (busy)
                  SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                  )
                else if (icon != null)
                  Icon(icon, size: 16, color: fg),
                const SizedBox(width: 6),
                Text(label,
                    style: AppTheme.body(
                        size: 12.5, weight: FontWeight.w600, color: fg)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  final String name;
  const _Avatar({required this.name});

  @override
  Widget build(BuildContext context) {
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s[0].toUpperCase())
        .join();
    return Container(
      width: 42,
      height: 42,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Color(0xFFEEF2F8),
        shape: BoxShape.circle,
      ),
      child: Text(
        initials.isEmpty ? '?' : initials,
        style: AppTheme.body(
            size: 13, weight: FontWeight.w700, color: AppColors.ink900),
      ),
    );
  }
}