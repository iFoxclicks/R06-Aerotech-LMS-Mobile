import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_phone_direct_caller/flutter_phone_direct_caller.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/crm_api.dart';
import '../../state/crm_session.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import 'crm_ui.dart';

/// One saved phone number on a lead. [shown] is what the UI may display:
/// masked for executives (the server masks it), the plain number for CRM admins.
class CrmPhone {
  final int slot; // 1..4  (mobile, mobile2, mobile3, mobile4)
  final String label;
  final String shown;
  const CrmPhone(this.slot, this.label, this.shown);
}

String _pretty(String raw) {
  final d = raw.replaceAll(RegExp(r'\D'), '');
  if (d.length == 10 && raw.replaceAll(RegExp(r'[0-9\s+-]'), '').isEmpty) return '+91 ${d.substring(0, 5)} ${d.substring(5)}';
  return raw;
}

List<CrmPhone> phonesOf(J lead) {
  const keys = ['mobile', 'mobile2', 'mobile3', 'mobile4'];
  const labels = ['Primary', 'Alternate', 'Parent / Guardian', 'Other'];
  final out = <CrmPhone>[];
  for (int i = 0; i < 4; i++) {
    final v = sv(lead[keys[i]]);
    if (v.isNotEmpty) out.add(CrmPhone(i + 1, labels[i], _pretty(v)));
  }
  return out;
}

Future<CrmPhone?> _pickPhone(BuildContext context, J lead, String title) async {
  final phones = phonesOf(lead);
  if (phones.isEmpty) {
    crmToast(context, 'No number saved for this lead', error: true);
    return null;
  }
  if (phones.length == 1) return phones.first;
  return crmSheet<CrmPhone>(
    context,
    builder: (ctx) => CrmSheetBody(
      title: title,
      sub: 'Choose which number to use',
      children: [
        for (final p in phones)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: CrmCard(
              onTap: () => Navigator.pop(ctx, p),
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                const CrmRoundAction(icon: CrmIcons.phone, color: CrmC.violet, size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.label, style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: AppColors.ink900)),
                    const SizedBox(height: 3),
                    CrmMasked(p.shown),
                  ]),
                ),
                Icon(CrmIcons.chevronRight, size: 18, color: CrmC.muted()),
              ]),
            ),
          ),
      ],
    ),
  );
}

/// Opens the in-app dialer for a lead. Returns true if a call was logged.
Future<bool> crmStartCall(BuildContext context, J lead) async {
  final pick = await _pickPhone(context, lead, 'Call ${sv(lead['name'])}');
  if (pick == null || !context.mounted) return false;
  return crmCallPhone(context, lead, pick);
}

Future<bool> crmCallPhone(BuildContext context, J lead, CrmPhone pick) async {
  final r = await Navigator.of(context).push<bool>(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => CrmDialerScreen(lead: lead, phone: pick)),
  );
  return r == true;
}

Future<void> crmStartWhatsApp(BuildContext context, J lead) async {
  final pick = await _pickPhone(context, lead, 'WhatsApp ${sv(lead['name'])}');
  if (pick == null || !context.mounted) return;
  return crmWhatsAppPhone(context, lead, pick);
}

Future<void> crmWhatsAppPhone(BuildContext context, J lead, CrmPhone pick) async {
  try {
    final r = await CrmApi.instance.post('/leads/${sv(lead['_id'])}/reveal', body: {'slot': pick.slot, 'channel': 'whatsapp'});
    String? n = sv(asMap(r)['number']).replaceAll(RegExp(r'[^0-9]'), '');
    final first = sv(lead['name']).split(' ').first;
    final text = Uri.encodeComponent('Hi $first, this is ${CrmSession.instance.name} from R06 Aerotech. ');
    final ok = await launchUrl(Uri.parse('https://wa.me/$n?text=$text'), mode: LaunchMode.externalApplication);
    n = null; // never kept
    if (!ok && context.mounted) crmToast(context, 'WhatsApp is not installed on this phone', error: true);
  } on CrmApiException catch (e) {
    if (context.mounted) crmToast(context, e.message, error: true);
  }
}

enum _Stage { ready, dialing, wrapUp, saved }

class CrmDialerScreen extends StatefulWidget {
  final J lead;
  final CrmPhone phone;
  const CrmDialerScreen({super.key, required this.lead, required this.phone});

  @override
  State<CrmDialerScreen> createState() => _CrmDialerScreenState();
}

class _CrmDialerScreenState extends State<CrmDialerScreen> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const outcomes = ['Connected', 'No answer', 'Busy', 'Wrong number', 'Call back later', 'Not interested'];

  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..repeat();
  final _note = TextEditingController();
  _Stage _stage = _Stage.ready;
  DateTime? _startedAt;
  Duration _elapsed = Duration.zero;
  Timer? _ticker;
  bool _wentBackground = false;
  bool _busy = false;
  String? _error;
  String _outcome = 'Connected';
  DateTime? _followAt;
  late String _status = sv(widget.lead['status']);
  bool _called = false;

  String get _id => sv(widget.lead['_id']);
  String get _name => sv(widget.lead['name']);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _pulse.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (_stage != _Stage.dialing) return;
    if (s == AppLifecycleState.paused) _wentBackground = true;
    if (s == AppLifecycleState.resumed && _wentBackground) _endCall();
  }

  void _endCall() {
    _ticker?.cancel();
    if (_startedAt != null) _elapsed = DateTime.now().difference(_startedAt!);
    if (!mounted) return;
    setState(() => _stage = _Stage.wrapUp);
  }

  Future<void> _dial() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // the number is requested at this moment only, used once, and dropped
      final r = await CrmApi.instance.post('/leads/$_id/reveal', body: {'slot': widget.phone.slot, 'channel': 'call'});
      String? number = sv(asMap(r)['number']);
      if (number.isEmpty) throw CrmApiException('Number unavailable');
      _called = true;
      _startedAt = DateTime.now();
      _wentBackground = false;
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _startedAt != null) setState(() => _elapsed = DateTime.now().difference(_startedAt!));
      });
      setState(() {
        _stage = _Stage.dialing;
        _busy = false;
      });
      bool ok = false;
      try {
        ok = (await FlutterPhoneDirectCaller.callNumber(number)) ?? false;
      } catch (_) {
        ok = false;
      }
      if (!ok) ok = await launchUrl(Uri(scheme: 'tel', path: number));
      number = null; // dropped
      if (!ok && mounted) {
        _ticker?.cancel();
        setState(() {
          _stage = _Stage.ready;
          _error = 'Could not open the phone. Check the Call permission for this app.';
        });
      }
    } on CrmApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _pickFollow() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _followAt ?? now.add(const Duration(days: 1)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 11, minute: 0));
    if (t == null) return;
    setState(() => _followAt = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final secs = _elapsed.inSeconds;
      final dur = '${secs ~/ 60}m ${(secs % 60).toString().padLeft(2, '0')}s';
      final n = _note.text.trim();
      await CrmApi.instance.post('/leads/$_id/notes', body: {'type': 'call', 'text': '$_outcome · about $dur${n.isEmpty ? '' : ' — $n'}'});
      if (_outcome == 'Call back later' && _followAt == null) {
        final t = DateTime.now().add(const Duration(days: 1));
        _followAt = DateTime(t.year, t.month, t.day, 11);
      }
      if (_followAt != null) {
        await CrmApi.instance.post('/leads/$_id/followups',
            body: {'dueAt': _followAt!.toUtc().toIso8601String(), 'type': 'Call', 'note': n.isEmpty ? 'Call back' : n});
      }
      if (_status != sv(widget.lead['status'])) {
        await CrmApi.instance.patch('/leads/$_id', body: {'status': _status});
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _stage = _Stage.saved;
      });
      await Future.delayed(const Duration(milliseconds: 1100));
      if (mounted) Navigator.pop(context, true);
    } on CrmApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  String _clock() {
    final m = _elapsed.inMinutes.toString().padLeft(2, '0');
    final s = (_elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return CrmSecure(
      child: PopScope(
        canPop: _stage == _Stage.ready || _stage == _Stage.saved,
        child: Scaffold(
          backgroundColor: CrmC.hero1,
          body: Container(
            decoration: const BoxDecoration(gradient: CrmC.heroGradient),
            child: SafeArea(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                child: switch (_stage) {
                  _Stage.ready => _ready(),
                  _Stage.dialing => _dialing(),
                  _Stage.wrapUp => _wrapUp(),
                  _Stage.saved => _saved(),
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _hero({required String status}) {
    return Column(children: [
      const SizedBox(height: 18),
      SizedBox(
        width: 190,
        height: 190,
        child: Stack(alignment: Alignment.center, children: [
          AnimatedBuilder(
            animation: _pulse,
            builder: (_, __) => Stack(alignment: Alignment.center, children: [
              for (int i = 0; i < 3; i++)
                Builder(builder: (_) {
                  final t = ((_pulse.value + i / 3) % 1);
                  return Container(
                    width: 96 + 94 * t,
                    height: 96 + 94 * t,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white.withOpacity((1 - t) * .35), width: 1.6),
                    ),
                  );
                }),
            ]),
          ),
          CrmAvatar(_name, size: 96),
        ]),
      ),
      const SizedBox(height: 14),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Text(_name,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.display(size: 25, weight: FontWeight.w700, color: Colors.white)),
      ),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(color: Colors.white.withOpacity(.1), borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(CrmIcons.lock, size: 13, color: CrmC.violet),
          const SizedBox(width: 7),
          Flexible(
            child: Text('${widget.phone.label} · ${widget.phone.shown}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.mono(size: 12.5, weight: FontWeight.w600, color: Colors.white)),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      Text(status, style: AppTheme.body(size: 13, color: Colors.white70)),
    ]);
  }

  Widget _ready() {
    final l = widget.lead;
    final hist = asList(l['history']).reversed.take(2).toList();
    final facts = <String>[
      if (sv(l['course']).isNotEmpty) sv(l['course']),
      if (sv(l['college']).isNotEmpty) sv(l['college']),
      if (sv(l['city']).isNotEmpty) sv(l['city']),
    ];
    return Column(key: const ValueKey('ready'), children: [
      Align(
        alignment: Alignment.centerLeft,
        child: IconButton(onPressed: () => Navigator.pop(context, _called), icon: const Icon(CrmIcons.close, color: Colors.white)),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.symmetric(horizontal: 20), children: [
          _hero(status: 'Ready to call'),
          const SizedBox(height: 20),
          if (facts.isNotEmpty || sv(l['enquiry']).isNotEmpty || hist.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(.08),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white.withOpacity(.12)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('BEFORE YOU CALL', style: AppTheme.mono(size: 10.5, weight: FontWeight.w600, color: const Color(0xFFE3BD8B))),
                const SizedBox(height: 10),
                if (facts.isNotEmpty)
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final f in facts)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(color: Colors.white.withOpacity(.12), borderRadius: BorderRadius.circular(999)),
                        child: Text(f, style: AppTheme.body(size: 12, weight: FontWeight.w600, color: Colors.white)),
                      ),
                  ]),
                if (sv(l['enquiry']).isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(sv(l['enquiry']), maxLines: 3, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 12.5, color: Colors.white70, height: 1.4)),
                ],
                for (final h in hist) ...[
                  const SizedBox(height: 10),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(CrmIcons.forLog(sv(h['type'])), size: 14, color: Colors.white54),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('${timeAgo(h['at'])} · ${sv(h['text'])}',
                          maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 12, color: Colors.white60, height: 1.35)),
                    ),
                  ]),
                ],
              ]),
            ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(_error!, textAlign: TextAlign.center, style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: const Color(0xFFFCA5A5))),
          ],
          const SizedBox(height: 18),
          Text('The number stays hidden. Your phone places the call and this app logs it.',
              textAlign: TextAlign.center, style: AppTheme.body(size: 11.5, color: Colors.white54, height: 1.4)),
          const SizedBox(height: 20),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 22),
        child: Column(children: [
          GestureDetector(
            onTap: _busy ? null : _dial,
            child: Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: CrmC.green,
                boxShadow: [BoxShadow(color: CrmC.green.withOpacity(.5), blurRadius: 26, spreadRadius: 2)],
              ),
              child: _busy
                  ? const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white))
                  : const Icon(CrmIcons.phoneCall, color: Colors.white, size: 30),
            ),
          ),
          const SizedBox(height: 10),
          Text('Tap to call', style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: Colors.white70)),
        ]),
      ),
    ]);
  }

  Widget _dialing() {
    return Column(key: const ValueKey('dialing'), children: [
      Expanded(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          _hero(status: 'On call'),
          const SizedBox(height: 14),
          Text(_clock(), style: AppTheme.display(size: 40, weight: FontWeight.w700, color: Colors.white)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 26),
        child: Column(children: [
          Text('When the call ends you will come back here to log it.',
              textAlign: TextAlign.center, style: AppTheme.body(size: 12, color: Colors.white60)),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: _endCall,
            child: Container(
              width: 70,
              height: 70,
              decoration: BoxDecoration(shape: BoxShape.circle, color: CrmC.rose, boxShadow: [BoxShadow(color: CrmC.rose.withOpacity(.5), blurRadius: 22)]),
              child: const Icon(CrmIcons.phoneOff, color: Colors.white, size: 28),
            ),
          ),
          const SizedBox(height: 8),
          Text('Call ended? Log it', style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: Colors.white70)),
        ]),
      ),
    ]);
  }

  Widget _wrapUp() {
    final stages = CrmSession.instance.stages;
    return Column(key: const ValueKey('wrap'), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
        child: Row(children: [
          CrmAvatar(_name, size: 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.display(size: 17, color: Colors.white)),
              const SizedBox(height: 2),
              Text('Call finished · about ${_clock()}', style: AppTheme.body(size: 12.5, color: Colors.white70)),
            ]),
          ),
        ]),
      ),
      Expanded(
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(color: CrmC.card(), borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 22, 20, 24), children: [
            Text('How did it go?', style: AppTheme.display(size: 17, color: AppColors.ink900)),
            const SizedBox(height: 12),
            Wrap(spacing: 0, runSpacing: 8, children: [
              for (final o in outcomes) CrmChip(label: o, selected: _outcome == o, onTap: () => setState(() => _outcome = o)),
            ]),
            const SizedBox(height: 18),
            TextField(
              controller: _note,
              minLines: 3,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: crmInput('Call notes', hint: 'What did the lead say?'),
            ),
            const SizedBox(height: 18),
            Text('Move to stage', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink500)),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final s in stages) CrmChip(label: s.name, color: s.color, selected: _status == s.name, onTap: () => setState(() => _status = s.name)),
              ]),
            ),
            const SizedBox(height: 14),
            CrmCard(
              onTap: _pickFollow,
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                const CrmRoundAction(icon: CrmIcons.followups, color: CrmC.amber, size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_followAt == null ? 'Schedule a follow-up' : 'Follow-up set', style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: AppColors.ink900)),
                    const SizedBox(height: 2),
                    Text(_followAt == null ? 'Optional' : fmtDateTime(_followAt!.toIso8601String()), style: AppTheme.body(size: 12, color: AppColors.ink500)),
                  ]),
                ),
                if (_followAt != null)
                  IconButton(onPressed: () => setState(() => _followAt = null), icon: Icon(CrmIcons.close, size: 18, color: CrmC.muted()))
                else
                  Icon(CrmIcons.chevronRight, size: 18, color: CrmC.muted()),
              ]),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: CrmC.rose)),
            ],
            const SizedBox(height: 20),
            CrmButton(label: 'Save call log', icon: CrmIcons.check, loading: _busy, onTap: _save),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context, _called),
                child: Text('Skip logging', style: AppTheme.body(size: 12.5, color: AppColors.ink500)),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _saved() {
    return Center(
      key: const ValueKey('saved'),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: .4, end: 1),
          duration: const Duration(milliseconds: 500),
          curve: Curves.elasticOut,
          builder: (_, v, child) => Transform.scale(scale: v, child: child),
          child: Container(
            width: 92,
            height: 92,
            decoration: BoxDecoration(shape: BoxShape.circle, color: CrmC.green, boxShadow: [BoxShadow(color: CrmC.green.withOpacity(.5), blurRadius: 30)]),
            child: const Icon(CrmIcons.check, size: 46, color: Colors.white),
          ),
        ),
        const SizedBox(height: 18),
        Text('Call logged', style: AppTheme.display(size: 20, color: Colors.white)),
      ]),
    );
  }
}
