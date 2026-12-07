import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Builds the resume PDF in the same 10 layouts as the web "Live Preview"
/// (web: src/pages/student/ResumePreview.jsx), so what a student picks and
/// sees on the web is what they get when they download from the app.
///
/// Notes
///  * The PDF standard fonts have no glyphs for dashes/bullets/ellipsis, so
///    those are replaced with plain ASCII/Latin-1 characters.
///  * Empty sections are left out of the PDF (the web preview shows
///    placeholders there, which don't belong on a printed resume).

// ---- brand colours (same values as the web tailwind config) ----
final _navy = PdfColor.fromHex('#142C57');
final _navyPill = PdfColor.fromHex('#2C426B');
final _navyTint = PdfColor.fromHex('#E7EAF0');
final _gold300 = PdfColor.fromHex('#E3BD8B');
final _gold500 = PdfColor.fromHex('#C08E58');
final _ink900 = PdfColor.fromHex('#252836');
final _ink800 = PdfColor.fromHex('#333648');
final _ink700 = PdfColor.fromHex('#4B4E5F');
final _ink600 = PdfColor.fromHex('#6B6E7D');
final _ink500 = PdfColor.fromHex('#8A8D99');
final _ink400 = PdfColor.fromHex('#A6A8B2');
final _surface100 = PdfColor.fromHex('#F3F1EF');
final _surface200 = PdfColor.fromHex('#E8E5E1');
final _surface300 = PdfColor.fromHex('#D8D4CE');
final _emerald700 = PdfColor.fromHex('#047857');
final _emerald50 = PdfColor.fromHex('#ECFDF5');
final _white = PdfColors.white;

String _p(Object? v) => (v ?? '')
    .toString()
    .replaceAll('\u2014', '-')
    .replaceAll('\u2013', '-')
    .replaceAll('\u2022', '-')
    .replaceAll('\u2026', '...')
    .replaceAll('\u2018', "'")
    .replaceAll('\u2019', "'")
    .replaceAll('\u201C', '"')
    .replaceAll('\u201D', '"')
    .trim();

class _Section {
  final String title;
  final List<Map<String, dynamic>> items;
  _Section(this.title, this.items);
}

class _Data {
  final String name;
  final List<String> contacts;
  final String objective;
  final List<String> education;
  final List<String> skills;
  final List<_Section> extras;
  _Data(this.name, this.contacts, this.objective, this.education, this.skills, this.extras);
}

bool _hasContent(Map it) =>
    _p(it['heading']).isNotEmpty || _p(it['subheading']).isNotEmpty || _p(it['description']).isNotEmpty;

_Data _prepare(Map<String, dynamic> r, List<String> skills, List<Map<String, dynamic>> education,
    List<Map<String, dynamic>> extraSections) {
  final contacts = [r['email'], r['phone'], r['location'], r['linkedin'], r['github'], r['portfolio']]
      .map(_p)
      .where((e) => e.isNotEmpty)
      .toList();
  final edu = education
      .map((e) => _p(e['label']).isNotEmpty
          ? _p(e['label'])
          : _p([e['institution'], if (e['startYear'] != null || e['endYear'] != null) '${e['startYear'] ?? ''}-${e['endYear'] ?? ''}']
              .where((x) => _p(x).isNotEmpty)
              .join(', ')))
      .where((e) => e.isNotEmpty)
      .toList();
  final extras = <_Section>[];
  for (final s in extraSections) {
    final items = ((s['items'] as List?) ?? []).whereType<Map>().map((e) => e.cast<String, dynamic>()).where(_hasContent).toList();
    final title = _p(s['title']);
    if (title.isEmpty && items.isEmpty) continue;
    extras.add(_Section(title.isEmpty ? 'Section' : title, items));
  }
  return _Data(_p(r['fullName']), contacts, _p(r['objective']), edu, skills.map(_p).where((e) => e.isNotEmpty).toList(), extras);
}

// ------------------------------------------------------------------ pieces
pw.TextStyle _t(double size, {PdfColor? color, bool bold = false, double? spacing}) => pw.TextStyle(
      fontSize: size,
      color: color ?? _ink600,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      letterSpacing: spacing,
      lineSpacing: 1.5,
    );

pw.Widget _text(String s, {double size = 10, PdfColor? color, bool bold = false, pw.TextAlign? align}) =>
    pw.Text(s, style: _t(size, color: color, bold: bold), textAlign: align);

List<pw.Widget> _education(_Data d, {double size = 10, PdfColor? color}) =>
    [for (final e in d.education) pw.Padding(padding: const pw.EdgeInsets.only(bottom: 2), child: _text(e, size: size, color: color))];

List<pw.Widget> _entries(List<Map<String, dynamic>> items, {bool periodRight = false, double size = 10}) {
  final out = <pw.Widget>[];
  for (final it in items) {
    final heading = _p(it['heading']);
    final sub = _p(it['subheading']);
    final period = _p(it['period']);
    final desc = _p(it['description']);
    final head = (heading.isNotEmpty || sub.isNotEmpty)
        ? pw.RichText(
            text: pw.TextSpan(children: [
              pw.TextSpan(text: heading, style: _t(size, color: _ink800, bold: true)),
              if (sub.isNotEmpty) pw.TextSpan(text: '${heading.isNotEmpty ? ' - ' : ''}$sub', style: _t(size, color: _ink500)),
            ]),
          )
        : null;
    out.add(pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 6),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        if (periodRight && (head != null || period.isNotEmpty))
          pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            if (head != null) pw.Expanded(child: head),
            if (period.isNotEmpty) pw.Padding(padding: const pw.EdgeInsets.only(left: 8), child: _text(period, size: size - 1, color: _ink400)),
          ])
        else ...[
          if (head != null) head,
          if (period.isNotEmpty) _text(period, size: size - 1, color: _ink400),
        ],
        if (desc.isNotEmpty) pw.Padding(padding: const pw.EdgeInsets.only(top: 2), child: _text(desc, size: size)),
      ]),
    ));
  }
  return out;
}

pw.Widget _pills(List<String> skills, {required PdfColor bg, required PdfColor fg, double size = 9}) => pw.Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final s in skills)
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: pw.BoxDecoration(color: bg, borderRadius: pw.BorderRadius.circular(8)),
            child: pw.Text(s, style: _t(size, color: fg, bold: true)),
          ),
      ],
    );

pw.Widget _inline(List<String> skills, String sep, {double size = 10}) => _text(skills.join(sep), size: size);

pw.Widget _gap(double h) => pw.SizedBox(height: h);

// ------------------------------------------------------------------ main
Future<Uint8List> buildResumePdf({
  required String templateId,
  required Map<String, dynamic> resume,
  required List<String> skills,
  required List<Map<String, dynamic>> education,
  required List<Map<String, dynamic>> extraSections,
}) async {
  final d = _prepare(resume, skills, education, extraSections);
  final doc = pw.Document();
  const a4 = PdfPageFormat.a4;

  pw.ThemeData theme(pw.Font base, pw.Font bold, pw.Font italic, pw.Font boldItalic) =>
      pw.ThemeData.withFont(base: base, bold: bold, italic: italic, boldItalic: boldItalic);
  final sans = theme(pw.Font.helvetica(), pw.Font.helveticaBold(), pw.Font.helveticaOblique(), pw.Font.helveticaBoldOblique());
  final serif = theme(pw.Font.times(), pw.Font.timesBold(), pw.Font.timesItalic(), pw.Font.timesBoldItalic());
  final mono = theme(pw.Font.courier(), pw.Font.courierBold(), pw.Font.courierOblique(), pw.Font.courierBoldOblique());

  // Generic single-column page: widgets flow and paginate.
  void flowPage(pw.ThemeData th, List<pw.Widget> children, {pw.EdgeInsets margin = const pw.EdgeInsets.all(36)}) {
    doc.addPage(pw.MultiPage(
      pageTheme: pw.PageTheme(pageFormat: a4, margin: margin, theme: th),
      build: (_) => children,
    ));
  }

  // A page with a fixed coloured rail (drawn behind every page) and flowing main content.
  void railPage({
    required bool left,
    required double railWidth,
    required PdfColor railColor,
    required pw.Widget Function() railContent,
    PdfColor? borderColor,
    required List<pw.Widget> main,
    required pw.ThemeData th,
  }) {
    doc.addPage(pw.MultiPage(
      pageTheme: pw.PageTheme(
        pageFormat: a4,
        theme: th,
        margin: pw.EdgeInsets.fromLTRB(left ? railWidth + 26 : 34, 34, left ? 30 : railWidth + 26, 34),
        buildBackground: (ctx) => pw.FullPage(
          ignoreMargins: true,
          child: pw.Stack(children: [
            pw.Positioned(
              left: left ? 0 : null,
              right: left ? null : 0,
              top: 0,
              child: pw.Container(
                width: railWidth,
                height: a4.height,
                decoration: pw.BoxDecoration(
                  color: railColor,
                  border: borderColor == null
                      ? null
                      : pw.Border(left: pw.BorderSide(color: borderColor, width: 0.8)),
                ),
              ),
            ),
            // Rail text only on the first page; the colour continues on later pages.
            if (ctx.pageNumber == 1)
              pw.Positioned(
                left: left ? 0 : null,
                right: left ? null : 0,
                top: 0,
                child: pw.Container(width: railWidth, padding: const pw.EdgeInsets.all(18), child: railContent()),
              ),
          ]),
        ),
      ),
      build: (_) => main,
    ));
  }

  // Standard section: title + content widgets.
  List<pw.Widget> Function(String, List<pw.Widget>) plain({PdfColor? color, double size = 10.5, double? spacing, String prefix = ''}) =>
      (title, content) => [
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 10, bottom: 3),
              child: pw.Text('$prefix${title.toUpperCase()}', style: _t(size, color: color ?? _ink700, bold: true, spacing: spacing)),
            ),
            ...content,
          ];

  // The ordered sections every template draws (skipping empty ones).
  List<pw.Widget> assemble({
    required List<pw.Widget> Function(String, List<pw.Widget>) section,
    required pw.Widget? Function() skillsWidget,
    bool skillsFirst = false,
    bool skillsLast = true,
    bool eduBeforeObjective = false,
    bool periodRight = false,
    String Function(String)? titleMap,
  }) {
    String tm(String s) => titleMap == null ? s : titleMap(s);
    final out = <pw.Widget>[];
    void skillsSection() {
      final w = skillsWidget();
      if (d.skills.isNotEmpty && w != null) out.addAll(section(tm('Skills'), [w]));
    }

    void objective() {
      if (d.objective.isNotEmpty) out.addAll(section(tm('Objective'), [_text(d.objective)]));
    }

    void education() {
      if (d.education.isNotEmpty) out.addAll(section(tm('Education'), _education(d)));
    }

    if (skillsFirst) skillsSection();
    if (eduBeforeObjective) {
      education();
      objective();
    } else {
      objective();
      education();
    }
    for (final s in d.extras) {
      out.addAll(section(tm(s.title), _entries(s.items, periodRight: periodRight)));
    }
    if (skillsLast && !skillsFirst) skillsSection();
    return out;
  }

  pw.Widget header({PdfColor? nameColor, double nameSize = 20, String sep = '  |  ', pw.CrossAxisAlignment align = pw.CrossAxisAlignment.start, bool upper = false, double? spacing}) =>
      pw.Column(crossAxisAlignment: align, children: [
        pw.Text(upper ? d.name.toUpperCase() : d.name, style: _t(nameSize, color: nameColor ?? _ink900, bold: true, spacing: spacing)),
        if (d.contacts.isNotEmpty)
          pw.Padding(padding: const pw.EdgeInsets.only(top: 3), child: _text(d.contacts.join(sep), size: 9, color: _ink500)),
      ]);

  switch (templateId) {
    // ===== 2. classic-professional =====
    case 'classic-professional':
      flowPage(serif, [
        pw.Center(child: header(upper: true, nameSize: 18, align: pw.CrossAxisAlignment.center, spacing: 1)),
        pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 8), child: pw.Divider(thickness: 1.5, color: _ink800, height: 2)),
        ...assemble(
          section: plain(color: _ink700),
          skillsWidget: () => _inline(d.skills, '  -  '),
        ),
      ]);
      break;

    // ===== 3. modern-sidebar =====
    case 'modern-sidebar':
      railPage(
        left: true,
        railWidth: 175,
        railColor: _navy,
        th: sans,
        railContent: () => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(d.name, style: _t(14, color: _white, bold: true)),
          if (d.contacts.isNotEmpty) ...[
            _gap(14),
            pw.Text('CONTACT', style: _t(9, color: _gold300, bold: true, spacing: 0.6)),
            for (final c in d.contacts) pw.Padding(padding: const pw.EdgeInsets.only(top: 4), child: _text(c, size: 8.5, color: PdfColors.grey300)),
          ],
          if (d.skills.isNotEmpty) ...[
            _gap(14),
            pw.Text('SKILLS', style: _t(9, color: _gold300, bold: true, spacing: 0.6)),
            _gap(5),
            _pills(d.skills, bg: _navyPill, fg: _white, size: 8.5),
          ],
        ]),
        main: assemble(section: plain(), skillsWidget: () => null),
      );
      break;

    // ===== 4. technical-focus =====
    case 'technical-focus':
      flowPage(mono, [
        header(nameSize: 17, sep: '  ::  '),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 8),
          child: pw.Divider(thickness: 0.7, color: _surface300, height: 2, borderStyle: pw.BorderStyle.dashed),
        ),
        // skills-first, education, objective, then extras
        ...(() {
          final s = plain(color: _emerald700, prefix: '## ');
          final out = <pw.Widget>[];
          if (d.skills.isNotEmpty) out.addAll(s('Skills', [_pills(d.skills, bg: _emerald50, fg: _emerald700)]));
          if (d.education.isNotEmpty) out.addAll(s('Education', _education(d)));
          if (d.objective.isNotEmpty) out.addAll(s('Objective', [_text(d.objective)]));
          for (final e in d.extras) {
            out.addAll(s(e.title, _entries(e.items)));
          }
          return out;
        })(),
      ]);
      break;

    // ===== 5. executive =====
    case 'executive':
      List<pw.Widget> exec(String title, List<pw.Widget> content) => [
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 12, bottom: 5),
              child: pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.only(bottom: 3),
                decoration: pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _gold500, width: 1.6))),
                child: pw.Text(title.toUpperCase(), style: _t(10.5, color: _ink900, bold: true, spacing: 1.2)),
              ),
            ),
            ...content,
          ];
      flowPage(serif, [
        header(nameSize: 24),
        ...assemble(section: exec, skillsWidget: () => _inline(d.skills, '  .  '), periodRight: true),
      ]);
      break;

    // ===== 6. two-column (body left, info column right) =====
    case 'two-column':
      railPage(
        left: false,
        railWidth: 190,
        railColor: _surface100,
        borderColor: _surface200,
        th: sans,
        railContent: () {
          final s = plain();
          return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            if (d.contacts.isNotEmpty) ...s('Contact', [for (final c in d.contacts) _text(c, size: 9)]),
            if (d.education.isNotEmpty) ...s('Education', _education(d, size: 9)),
            if (d.skills.isNotEmpty) ...s('Skills', [for (final k in d.skills) _text(k, size: 9)]),
          ]);
        },
        main: [
          pw.Text(d.name, style: _t(20, color: _ink900, bold: true)),
          pw.Padding(padding: const pw.EdgeInsets.only(top: 6, bottom: 4), child: pw.Container(width: 38, height: 2, color: _ink800)),
          if (d.objective.isNotEmpty) ...plain()('Objective', [_text(d.objective)]),
          for (final e in d.extras) ...plain()(e.title, _entries(e.items)),
        ],
      );
      break;

    // ===== 7. timeline =====
    case 'timeline':
      pw.Widget tl(pw.Widget w) => pw.Container(
            margin: const pw.EdgeInsets.only(left: 3),
            padding: const pw.EdgeInsets.only(left: 12),
            decoration: pw.BoxDecoration(border: pw.Border(left: pw.BorderSide(color: _surface300, width: 0.9))),
            child: w,
          );
      List<pw.Widget> timeline(String title, List<pw.Widget> content) => [
            tl(pw.Padding(
              padding: const pw.EdgeInsets.only(top: 8, bottom: 3),
              child: pw.Row(children: [
                pw.Container(width: 7, height: 7, decoration: pw.BoxDecoration(color: _gold500, shape: pw.BoxShape.circle)),
                pw.SizedBox(width: 6),
                pw.Text(title.toUpperCase(), style: _t(10.5, color: _ink800, bold: true, spacing: 0.4)),
              ]),
            )),
            for (final c in content) tl(c),
          ];
      flowPage(sans, [
        header(nameSize: 20, sep: '  .  '),
        _gap(10),
        ...assemble(section: timeline, skillsWidget: () => _inline(d.skills, ', ')),
      ]);
      break;

    // ===== 8. header-band =====
    case 'header-band':
      pw.Widget pad(pw.Widget w) => pw.Padding(padding: const pw.EdgeInsets.symmetric(horizontal: 36), child: w);
      flowPage(
        sans,
        [
          pw.Container(
            width: double.infinity,
            color: _navy,
            padding: const pw.EdgeInsets.symmetric(horizontal: 36, vertical: 22),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(d.name, style: _t(20, color: _white, bold: true)),
              if (d.contacts.isNotEmpty)
                pw.Padding(padding: const pw.EdgeInsets.only(top: 3), child: _text(d.contacts.join('  |  '), size: 9, color: PdfColors.grey300)),
            ]),
          ),
          _gap(6),
          ...assemble(
            section: plain(color: _navy),
            skillsWidget: () => _pills(d.skills, bg: _navyTint, fg: _navy),
            periodRight: true,
          ).map(pad),
        ],
        margin: const pw.EdgeInsets.only(bottom: 28),
      );
      break;

    // ===== 9. elegant-centered =====
    case 'elegant-centered':
      List<pw.Widget> elegant(String title, List<pw.Widget> content) => [
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 12, bottom: 5),
              child: pw.Row(children: [
                pw.Expanded(child: pw.Divider(thickness: 0.7, color: _surface300, height: 1)),
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 10),
                  child: pw.Text(title.toUpperCase(), style: _t(9, color: _ink700, bold: true, spacing: 2.4)),
                ),
                pw.Expanded(child: pw.Divider(thickness: 0.7, color: _surface300, height: 1)),
              ]),
            ),
            ...content,
          ];
      flowPage(serif, [
        pw.Center(child: header(upper: true, nameSize: 22, sep: '   .   ', align: pw.CrossAxisAlignment.center, spacing: 2.5)),
        _gap(6),
        ...assemble(section: elegant, skillsWidget: () => _inline(d.skills, '   .   ')),
      ]);
      break;

    // ===== 10. compact-grid =====
    case 'compact-grid':
      pw.Widget cell(String title, List<pw.Widget> content) => pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.only(bottom: 2),
                decoration: pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _surface300, width: 0.8))),
                child: pw.Text(title.toUpperCase(), style: _t(9.5, color: _ink800, bold: true)),
              ),
              _gap(3),
              ...content,
            ]),
          );
      pw.Widget twoUp(pw.Widget a, [pw.Widget? b]) => pw.Padding(
            padding: const pw.EdgeInsets.only(top: 9),
            child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              a,
              pw.SizedBox(width: 16),
              b ?? pw.Expanded(child: pw.SizedBox()),
            ]),
          );
      final body = <pw.Widget>[
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text(d.name, style: _t(17, color: _ink900, bold: true)),
          pw.Flexible(child: _text(d.contacts.join('  .  '), size: 8.5, color: _ink500, align: pw.TextAlign.right)),
        ]),
        pw.Padding(padding: const pw.EdgeInsets.only(top: 5), child: pw.Divider(thickness: 1, color: _ink800, height: 2)),
        if (d.objective.isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 9),
            child: pw.Row(children: [cell('Objective', [_text(d.objective, size: 9.5)])]),
          ),
        if (d.education.isNotEmpty || d.skills.isNotEmpty)
          twoUp(
            cell('Education', d.education.isEmpty ? [] : _education(d, size: 9.5)),
            cell('Skills', d.skills.isEmpty ? [] : [_inline(d.skills, ', ', size: 9.5)]),
          ),
      ];
      for (var i = 0; i < d.extras.length; i += 2) {
        final a = d.extras[i];
        final b = i + 1 < d.extras.length ? d.extras[i + 1] : null;
        body.add(twoUp(
          cell(a.title, _entries(a.items, size: 9.5)),
          b == null ? null : cell(b.title, _entries(b.items, size: 9.5)),
        ));
      }
      flowPage(sans, body, margin: const pw.EdgeInsets.all(30));
      break;

    // ===== 1. minimal-ats (default) =====
    case 'minimal-ats':
    default:
      flowPage(sans, [
        header(nameSize: 20, sep: '  .  '),
        pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 8), child: pw.Divider(thickness: 0.7, color: _surface300, height: 2)),
        ...assemble(
          section: plain(),
          skillsWidget: () => _pills(d.skills, bg: _surface100, fg: _ink600),
        ),
      ]);
  }

  return doc.save();
}
