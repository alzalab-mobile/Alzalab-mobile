import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'logo_data.dart';
import 'utils.dart' show formatAmount;

const _dark = PdfColor.fromInt(0xFF121619);
const _lightGrey = PdfColor.fromInt(0xFFF1F5F4);

String _nowText() {
  final d = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}/${two(d.month)}/${two(d.day)}  ${two(d.hour)}:${two(d.minute)}';
}

String fileStamp() {
  final d = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}${two(d.month)}${two(d.day)}_${two(d.hour)}${two(d.minute)}';
}

/// اسم المخزن: 1 = مخزن المحل (الافتراضي لأي تقرير جديد)، 4 = غير صالح للبيع (بعد التحويل 1→4).
String warehouseLabel(dynamic w) {
  final n = num.tryParse('${w ?? ''}')?.toInt();
  if (n == 4) return 'غير صالح للبيع (4)';
  if (n == 1) return 'مخزن المحل (1)';
  return '';
}

/// يعرض رسالة "جارٍ التجهيز" وينفّذ المهمة ويعرض خطأً مفهوماً عند الفشل.
Future<void> runExport(BuildContext context, Future<void> Function() job) async {
  final m = ScaffoldMessenger.of(context);
  m.showSnackBar(const SnackBar(content: Text('جارٍ تجهيز ملف PDF...')));
  try {
    await job();
    m.hideCurrentSnackBar();
  } catch (e, st) {
    debugPrint('PDF export failed: $e\n$st');
    m.hideCurrentSnackBar();
    final why = e.toString().replaceAll('\n', ' ');
    m.showSnackBar(SnackBar(
      content: Text(
          'تعذّر إنشاء الملف (${why.length > 90 ? why.substring(0, 90) : why})'),
      backgroundColor: Color(0xFFB91C1C),
    ));
  }
}

/// يجلب خط Noto Sans Arabic (فيه كل أشكال الحروف المتصلة، بخلاف Cairo الذي ينقصه شكل الياء المنفردة) من خادم جوجل مباشرة (نسخة مصغّرة تحتوي الحروف المستخدمة فقط).
/// هذا بديل موثوق عن PdfGoogleFonts التي قد تفشل عند تغيّر روابط الخطوط.
/// خط ملفات PDF (يجب أن يحوي كل أشكال الحروف العربية المتصلة). لتغييره: بدّل الاسم هنا فقط
/// (أمثلة: 'IBM+Plex+Sans+Arabic' ، 'Noto+Kufi+Arabic' ، 'Amiri' ، 'Noto+Sans+Arabic').
const String _pdfFontFamily = 'IBM+Plex+Sans+Arabic';

List<pw.Font>? _latinFallbackCache;

/// خط لاتيني احتياطي. خط Noto Sans Arabic الاحتياطي لا يحوي الحروف اللاتينية (A-Z) ولا بعض الرموز مثل / و -
/// فكانت تظهر مربعات في ملفات PDF المُنشأة من نسخة الكمبيوتر (الويب). يُستخدم لأي رمز ينقص الخط العربي.
Future<List<pw.Font>> _latinFallback() async {
  final c = _latinFallbackCache;
  if (c != null) return c;
  try {
    return _latinFallbackCache = [await PdfGoogleFonts.openSansRegular()];
  } catch (e) {
    debugPrint('latin fallback font failed: $e');
    return const [];
  }
}

Future<pw.Font> _fetchCairo(int weight, String text) async {
  // المتصفح (نسخة الكمبيوتر) لا يدعم dart:io ولا يمكنه طلب خط TTF من جوجل، فنستخدم الخط الاحتياطي مباشرة
  if (kIsWeb) throw 'web: use fallback fonts';
  final chars = <String>{...text.split(''), ...'0123456789 .,:-/()%+'.split('')};
  // مكتبة PDF تحوّل الحروف العربية إلى أشكالها المتصلة (أول/وسط/آخر الكلمة)
  // وهذه الأشكال لها رموز خاصة يجب أن تكون داخل الخط المصغّر وإلا تظهر الحروف مشوّهة.
  for (var c = 0xFB50; c <= 0xFDFF; c++) {
    chars.add(String.fromCharCode(c));
  }
  for (var c = 0xFE70; c <= 0xFEFF; c++) {
    chars.add(String.fromCharCode(c));
  }
  final q = Uri.encodeQueryComponent(chars.join());
  final cssUri = Uri.parse(
      'https://fonts.googleapis.com/css2?family=$_pdfFontFamily:wght@${weight > 700 ? 700 : weight}&text=$q');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final r1 = await (await client.getUrl(cssUri)).close();
    final css = await r1.transform(utf8.decoder).join();
    if (r1.statusCode != 200) throw 'font css ${r1.statusCode}';
    final m = RegExp(r'url\((https:[^)]+)\)').firstMatch(css);
    if (m == null) throw 'font url not found';
    final r2 = await (await client.getUrl(Uri.parse(m.group(1)!))).close();
    if (r2.statusCode != 200) throw 'font file ${r2.statusCode}';
    final b = BytesBuilder();
    await for (final c in r2) {
      b.add(c);
    }
    return pw.Font.ttf(ByteData.view(b.takeBytes().buffer));
  } finally {
    client.close();
  }
}

/// ينشئ كشفاً بصيغة PDF (عربي، من اليمين لليسار) ويفتح قائمة المشاركة.
/// [headers] و[rows] بالترتيب المنطقي (العمود الأول يظهر في أقصى اليمين).

// ---------- تفقيط المبلغ بالعربية ----------
const _tfOnes = [
  '', 'واحد', 'اثنان', 'ثلاثة', 'أربعة', 'خمسة', 'ستة', 'سبعة', 'ثمانية',
  'تسعة', 'عشرة', 'أحد عشر', 'اثنا عشر', 'ثلاثة عشر', 'أربعة عشر',
  'خمسة عشر', 'ستة عشر', 'سبعة عشر', 'ثمانية عشر', 'تسعة عشر'
];
const _tfTens = [
  '', '', 'عشرون', 'ثلاثون', 'أربعون', 'خمسون', 'ستون', 'سبعون', 'ثمانون',
  'تسعون'
];
const _tfHund = [
  '', 'مائة', 'مئتان', 'ثلاثمائة', 'أربعمائة', 'خمسمائة', 'ستمائة',
  'سبعمائة', 'ثمانمائة', 'تسعمائة'
];

String _tfGroup(int n) {
  final parts = <String>[];
  final h = n ~/ 100;
  final r = n % 100;
  if (h > 0) parts.add(_tfHund[h]);
  if (r > 0) {
    if (r < 20) {
      parts.add(_tfOnes[r]);
    } else {
      final o = r % 10;
      parts.add(o == 0 ? _tfTens[r ~/ 10] : '${_tfOnes[o]} و${_tfTens[r ~/ 10]}');
    }
  }
  return parts.join(' و');
}

/// مثال: 35000 ← «خمسة وثلاثون ألف ريال»
String amountInWords(num value) {
  var n = value.abs().round();
  if (n == 0) return 'صفر ريال';
  const scales = [
    ['', '', '', ''],
    ['ألف', 'ألفان', 'آلاف', 'ألف'],
    ['مليون', 'مليونان', 'ملايين', 'مليون'],
    ['مليار', 'ملياران', 'مليارات', 'مليار'],
  ];
  final groups = <int>[];
  while (n > 0) {
    groups.add(n % 1000);
    n ~/= 1000;
  }
  final out = <String>[];
  for (var i = groups.length - 1; i >= 0; i--) {
    final g = groups[i];
    if (g == 0) continue;
    if (i == 0) {
      out.add(_tfGroup(g));
    } else if (i < scales.length) {
      final sc = scales[i];
      if (g == 1) {
        out.add(sc[0]);
      } else if (g == 2) {
        out.add(sc[1]);
      } else if (g <= 10) {
        out.add('${_tfGroup(g)} ${sc[2]}');
      } else {
        out.add('${_tfGroup(g)} ${sc[3]}');
      }
    }
  }
  return '${out.join(' و')} ريال';
}

/// عبارة الرصيد: «لكم ... ريال» أو «عليكم ... ريال» (balance = دائن − مدين)
String balanceSentence(num balance) {
  if (balance.abs() < 0.5) return 'الرصيد صفر';
  return '${balance > 0 ? 'لكم' : 'عليكم'} ${amountInWords(balance)}';
}

Future<void> shareStatementPdf({
  required String title,
  required String subtitle,
  required List<MapEntry<String, String>> summary,
  required List<String> headers,
  required List<List<String>> rows,
  required List<double> flex,
  required String filename,
  String? footerNote,
  String? party, // اسم صاحب الكشف في سطر مستقل
  List<String>? totalsRow, // صف الإجماليات في نهاية الجدول
  num? balance, // الرصيد النهائي (دائن − مدين): يُكتب نصاً ورقماً تحت الجدول
  double fontScale = 1.0, // معامل تصغير/تكبير خط الجداول
}) async {
  // لا رموز عملة داخل الكشوف
  String noCur(String t) => t
      .replaceAll(' ر.ي', '')
      .replaceAll('ر.ي', '')
      .replaceAll(' (ر.ي)', '')
      .replaceAll('(ر.ي)', '')
      .trim();
  headers = [for (final h in headers) noCur(h)];
  rows = [
    for (final r in rows) [for (final c in r) noCur(c)]
  ];
  summary = [for (final e in summary) MapEntry(e.key, noCur(e.value))];
  if (totalsRow != null) totalsRow = [for (final c in totalsRow) noCur(c)];
  final allText = StringBuffer('$title $subtitle الزلب موبايل تاريخ الإصدار: صفحة من لا توجد حركات ');
  for (final e in summary) {
    allText.write('${e.key} ${e.value} ');
  }
  for (final h in headers) {
    allText.write('$h ');
  }
  for (final r in rows) {
    for (final c in r) {
      allText.write('$c ');
    }
  }
  if (footerNote != null) allText.write('$footerNote ');
  final balWords = balance == null ? null : balanceSentence(balance);
  if (balWords != null) allText.write('$balWords ${formatAmount(balance!.abs())} ');
  if (party != null) allText.write('$party ');
  if (totalsRow != null) {
    for (final c in totalsRow) {
      allText.write('$c ');
    }
  }
  final text = allText.toString();
  List<pw.Font> fontFallback = const [];
  pw.Font regular;
  pw.Font bold;
  try {
    regular = await _fetchCairo(400, text);
    bold = await _fetchCairo(700, text);
  } catch (e) {
    debugPrint('font subset fetch failed: $e');
    fontFallback = await _latinFallback();
    regular = await PdfGoogleFonts.notoSansArabicRegular();
    bold = await PdfGoogleFonts.notoSansArabicBold();
  }
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(
      base: regular, bold: bold, fontFallback: fontFallback),
  );
  final logo = pw.MemoryImage(base64Decode(logoBase64));

  pw.Widget cell(String t,
          {bool isBold = false, PdfColor? color, double size = 10}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: pw.Text(
          t,
          textDirection: pw.TextDirection.rtl,
          textAlign: pw.TextAlign.right,
          style: pw.TextStyle(
            fontSize: size * fontScale,
            color: color,
            fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
          ),
        ),
      );

  // الجداول تُرسم من اليسار، لذلك نعكس ترتيب الأعمدة ليظهر الأول يميناً
  final n = headers.length;
  final order = List<int>.generate(n, (i) => n - 1 - i);

  final summaryTable = pw.Table(
    border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
    columnWidths: {
      0: const pw.FlexColumnWidth(2),
      1: const pw.FlexColumnWidth(3),
    },
    children: [
      for (final e in summary)
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: _lightGrey),
          children: [
            cell(e.value, isBold: true, size: 11),
            cell(e.key, size: 11),
          ],
        ),
    ],
  );

  final dataTable = pw.Table(
    border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
    columnWidths: {
      for (var i = 0; i < n; i++) i: pw.FlexColumnWidth(flex[order[i]]),
    },
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: _dark),
        children: [
          for (final i in order)
            cell(headers[i], isBold: true, color: PdfColors.white),
        ],
      ),
      for (final r in rows)
        pw.TableRow(children: [for (final i in order) cell(r[i])]),
      if (totalsRow != null)
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: _lightGrey),
          children: [
            for (final i in order) cell(totalsRow![i], isBold: true),
          ],
        ),
    ],
  );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 20, 28, 24),
      textDirection: pw.TextDirection.rtl,
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.center,
        child: pw.Text(
          'صفحة ${ctx.pageNumber} من ${ctx.pagesCount}',
          textDirection: pw.TextDirection.rtl,
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
        ),
      ),
      build: (ctx) => [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.center,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Image(logo, width: 28, height: 28),
            pw.SizedBox(width: 8),
            pw.Text('الزلب موبايل',
                textDirection: pw.TextDirection.rtl,
                style:
                    pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
          ],
        ),
        pw.SizedBox(height: 2),
        pw.Center(
          child: pw.Text(title,
              textDirection: pw.TextDirection.rtl,
              style: pw.TextStyle(
                  fontSize: 11.5, fontWeight: pw.FontWeight.bold)),
        ),
        if (party != null)
          pw.Center(
            child: pw.Text(party,
                textDirection: pw.TextDirection.rtl,
                style: pw.TextStyle(
                    fontSize: 12.5, fontWeight: pw.FontWeight.bold)),
          ),
        pw.Center(
          child: pw.Text(subtitle,
              textDirection: pw.TextDirection.rtl,
              style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey800)),
        ),
        pw.Center(
          child: pw.Text('تاريخ الإصدار: ${_nowText()}',
              textDirection: pw.TextDirection.rtl,
              style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
        ),
        pw.SizedBox(height: 8),
        if (rows.isEmpty)
          pw.Center(
            child: pw.Text('لا توجد حركات',
                textDirection: pw.TextDirection.rtl,
                style: const pw.TextStyle(color: PdfColors.grey700)),
          )
        else
          dataTable,
        if (summary.isNotEmpty) ...[
          pw.SizedBox(height: 12),
          summaryTable,
        ],
        if (balWords != null && rows.isNotEmpty) ...[
          pw.SizedBox(height: 8),
          pw.Row(children: [
            pw.Expanded(
              flex: 5,
              child: pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey700, width: 0.8)),
                child: pw.Text(balWords,
                    textDirection: pw.TextDirection.rtl,
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(
                        fontSize: 11, fontWeight: pw.FontWeight.bold)),
              ),
            ),
            pw.SizedBox(width: 6),
            pw.Expanded(
              flex: 2,
              child: pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                decoration: pw.BoxDecoration(
                    color: _lightGrey,
                    border: pw.Border.all(color: PdfColors.grey700, width: 0.8)),
                child: pw.Text(formatAmount(balance!.abs()),
                    textDirection: pw.TextDirection.rtl,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                        fontSize: 11, fontWeight: pw.FontWeight.bold)),
              ),
            ),
          ]),
        ],
        if (footerNote != null) ...[
          pw.SizedBox(height: 10),
          pw.Text(footerNote,
              textDirection: pw.TextDirection.rtl,
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800)),
        ],
      ],
    ),
  );

  await Printing.sharePdf(bytes: await doc.save(), filename: filename);
}

// ====================== تقرير مرتجع مورد (صفحة واحدة) ======================
Future<pw.Document> _buildReturnDoc(Map<String, dynamic> r) async {
  String v(String k) => '${r[k] ?? ''}'.trim();
  final qtyN = num.tryParse(v('r_qty')) ?? 0;
  final qty = qtyN == qtyN.truncate() ? '${qtyN.toInt()}' : '$qtyN';
  final at = DateTime.tryParse(v('r_at'))?.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final dateText = at == null
      ? ''
      : '${at.year}/${two(at.month)}/${two(at.day)}  ${two(at.hour)}:${two(at.minute)}';
  final waDay = DateTime.tryParse(v('r_wa_date'));
  final waText = (r['r_wa'] == true && waDay != null)
      ? 'تم إبلاغكم بالعطل عبر الواتس اب بتاريخ ${waDay.year}/${two(waDay.month)}/${two(waDay.day)}'
      : '';

  final rows = <MapEntry<String, String>>[
    MapEntry('المورد', v('r_supplier')),
    MapEntry('رمز المورد', v('r_supplier_code')),
    MapEntry('اسم الصنف', v('r_item')),
    MapEntry('رقم الصنف', v('r_item_no')),
    MapEntry('الكمية', qty),
    MapEntry('المخزن', warehouseLabel(r['r_wh'])),
    MapEntry('العطل', v('r_defect')),
    if (v('r_note').isNotEmpty) MapEntry('ملاحظة', v('r_note')),
    if (v('r_by').isNotEmpty) MapEntry('أعدّه', v('r_by')),
  ].where((e) => e.value.isNotEmpty).toList();

  final allText = StringBuffer(
      'الزلب موبايل تقرير مرتجع مورد رقم التقرير التاريخ توقيع المسؤول استلام المورد التوقيع $dateText ${v('r_no')} $waText ');
  for (final e in rows) {
    allText.write('${e.key} ${e.value} ');
  }
  final text = allText.toString();
  List<pw.Font> fontFallback = const [];
  pw.Font regular;
  pw.Font bold;
  try {
    regular = await _fetchCairo(400, text);
    bold = await _fetchCairo(700, text);
  } catch (e) {
    debugPrint('font subset fetch failed: $e');
    fontFallback = await _latinFallback();
    regular = await PdfGoogleFonts.notoSansArabicRegular();
    bold = await PdfGoogleFonts.notoSansArabicBold();
  }
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(
      base: regular, bold: bold, fontFallback: fontFallback),
  );
  final logo = pw.MemoryImage(base64Decode(logoBase64));

  pw.Widget cell(String t, {bool isBold = false, double size = 12}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        child: pw.Text(t,
            textDirection: pw.TextDirection.rtl,
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(
                fontSize: size,
                fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal)),
      );

  pw.Widget signBox(String label) => pw.Expanded(
        child: pw.Container(
          height: 70,
          margin: const pw.EdgeInsets.symmetric(horizontal: 6),
          padding: const pw.EdgeInsets.all(6),
          decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey500, width: 0.6)),
          child: pw.Align(
            alignment: pw.Alignment.topRight,
            child: pw.Text(label,
                textDirection: pw.TextDirection.rtl,
                style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
          ),
        ),
      );

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      textDirection: pw.TextDirection.rtl,
      build: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Center(child: pw.Image(logo, width: 38, height: 38)),
          pw.SizedBox(height: 6),
          pw.Center(
            child: pw.Text('الزلب موبايل',
                textDirection: pw.TextDirection.rtl,
                style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
          ),
          pw.SizedBox(height: 4),
          pw.Center(
            child: pw.Text('تقرير مرتجع مورد',
                textDirection: pw.TextDirection.rtl,
                style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
          ),
          pw.SizedBox(height: 6),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(dateText,
                  textDirection: pw.TextDirection.rtl,
                  style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
              pw.Text('رقم التقرير: ${v('r_no')}',
                  textDirection: pw.TextDirection.rtl,
                  style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            columnWidths: {
              0: const pw.FlexColumnWidth(3.2),
              1: const pw.FlexColumnWidth(1.6),
            },
            children: [
              for (final e in rows)
                pw.TableRow(
                  decoration: const pw.BoxDecoration(),
                  children: [
                    cell(e.value, isBold: e.key == 'العطل' || e.key == 'الكمية'),
                    pw.Container(
                        color: _lightGrey,
                        child: cell(e.key, isBold: true, size: 11)),
                  ],
                ),
            ],
          ),
          if (waText.isNotEmpty) ...[
            pw.SizedBox(height: 14),
            pw.Container(
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey600, width: 0.6)),
              child: pw.Text(waText,
                  textDirection: pw.TextDirection.rtl,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
            ),
          ],
          pw.Spacer(),
          pw.Row(children: [
            signBox('استلام المورد / التوقيع'),
            signBox('توقيع المسؤول'),
          ]),
        ],
      ),
    ),
  );
  return doc;
}

/// طباعة مباشرة (نافذة الطباعة في النظام).
Future<bool> printReturnReport(Map<String, dynamic> r) async {
  final doc = await _buildReturnDoc(r);
  final bytes = await doc.save();
  return Printing.layoutPdf(
      onLayout: (format) async => bytes, name: 'return_${r['r_no']}.pdf');
}

/// مشاركة التقرير كملف PDF.
Future<void> shareReturnReport(Map<String, dynamic> r) async {
  final doc = await _buildReturnDoc(r);
  await Printing.sharePdf(
      bytes: await doc.save(), filename: 'return_${r['r_no']}.pdf');
}

/// نموذج طباعة حرارية (كاشير) بعرض 80mm لتقرير تقييم الصنف (المرتجع).
/// أسود صريح التباين: ترويسة، رقم/تاريخ، مورد + رمز، جدول الصنف، العطل، باركود، تذييل.
Future<pw.Document> _buildReturnThermalDoc(Map<String, dynamic> r) async {
  String v(String k) => '${r[k] ?? ''}'.trim();
  final qtyN = num.tryParse(v('r_qty')) ?? 0;
  final qty = qtyN == qtyN.truncate() ? '${qtyN.toInt()}' : '$qtyN';
  String two(int n) => n.toString().padLeft(2, '0');
  String stamp(DateTime d) =>
      '${d.year}/${two(d.month)}/${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  final at = DateTime.tryParse(v('r_at'))?.toLocal();
  final dateText = at == null ? '' : stamp(at);
  final printedAt = stamp(DateTime.now());
  final printedBy = v('_printed_by').isNotEmpty ? v('_printed_by') : v('r_by');
  final no = v('r_no');
  final waDay = DateTime.tryParse(v('r_wa_date'));
  final waText = (r['r_wa'] == true && waDay != null)
      ? 'تم إبلاغكم بالعطل عبر الواتس اب بتاريخ ${waDay.year}/${two(waDay.month)}/${two(waDay.day)}'
      : '';
  final supplier = v('r_supplier');
  final code = v('r_supplier_code').toUpperCase();
  final item = v('r_item');
  // يُحذف البادئ DM- من رقم الصنف في الطباعة الحرارية
  final itemNo = v('r_item_no').replaceFirst(RegExp(r'^\s*DM\s*-\s*', caseSensitive: false), '');
  final defect = v('r_defect');
  final note = v('r_note');
  final wh = warehouseLabel(r['r_wh']);

  final text = [
    'الزلب موبايل للهواتف تقرير تقييم صنف رقم التقرير المورد',
    'اسم الصنف رقم الصنف الكمية قطع سبب الإرجاع العطل ملاحظة',
    'طبع بواسطة تاريخ طباعة التقرير صنعاء - مذبح الشارع العام Z AL-ZALAB 0123456789 : / #',
    dateText, printedAt, printedBy, no, supplier, code, item, itemNo, qty, defect,
    note, waText, 'المخزن:', wh,
  ].join(' ');
  List<pw.Font> fontFallback = const [];
  pw.Font regular;
  pw.Font bold;
  try {
    regular = await _fetchCairo(700, text);
    bold = await _fetchCairo(900, text);
  } catch (e) {
    debugPrint('font subset fetch failed: $e');
    fontFallback = await _latinFallback();
    regular = await PdfGoogleFonts.notoSansArabicBold();
    bold = await PdfGoogleFonts.notoSansArabicBold();
  }
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(
      base: regular, bold: bold, fontFallback: fontFallback),
  );

  const black = PdfColors.black;
  pw.TextStyle st(double size, {bool b = true, PdfColor color = black}) =>
      pw.TextStyle(
          fontSize: size * 0.76,
          fontWeight: b ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color);
  pw.Widget t(String x, double size,
          {PdfColor color = black,
          pw.TextAlign align = pw.TextAlign.right,
          pw.TextDirection dir = pw.TextDirection.rtl}) =>
      pw.Text(x, textDirection: dir, textAlign: align, style: st(size, color: color));
  pw.Border box(double w) => pw.Border.all(color: black, width: w);

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat(80 * PdfPageFormat.mm, double.infinity,
          marginLeft: 4 * PdfPageFormat.mm,
          marginRight: 4 * PdfPageFormat.mm,
          marginTop: 4 * PdfPageFormat.mm,
          marginBottom: 6 * PdfPageFormat.mm),
      textDirection: pw.TextDirection.rtl,
      build: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          // 1) الترويسة (اسم المؤسسة فقط بدون شعار)
          pw.Center(child: t('الزلب موبايل للهواتف', 15)),
          pw.SizedBox(height: 4),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(vertical: 3, horizontal: 4),
            decoration: pw.BoxDecoration(
                color: black, borderRadius: pw.BorderRadius.circular(2)),
            child: pw.Center(
                child: t('تقرير تقييم صنف', 11.5, color: PdfColors.white)),
          ),
          pw.SizedBox(height: 3),
          pw.Divider(thickness: 1.6, color: black),
          // 2) رقم التقرير والتاريخ
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 2),
            padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            decoration: pw.BoxDecoration(
                border: box(1.4), borderRadius: pw.BorderRadius.circular(3)),
            child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  t('رقم التقرير: $no', 12),
                  t(dateText, 9.5, dir: pw.TextDirection.ltr),
                ]),
          ),
          // 3) المورد + الرمز في صف واحد
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 5),
            padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            decoration: pw.BoxDecoration(
                border: box(1.1), borderRadius: pw.BorderRadius.circular(3)),
            child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Expanded(child: t('المورد: $supplier', 11)),
                  if (code.isNotEmpty)
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 5, vertical: 1.5),
                      decoration: pw.BoxDecoration(
                          color: black,
                          borderRadius: pw.BorderRadius.circular(2)),
                      child: pw.Text(code,
                          textDirection: pw.TextDirection.ltr,
                          style: st(10, color: PdfColors.white)),
                    ),
                ]),
          ),
          // 4) جدول بيانات الصنف
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 5),
            decoration: pw.BoxDecoration(
                border: box(1.1), borderRadius: pw.BorderRadius.circular(3)),
            child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  // رأس الجدول: اسم الصنف (3/4) | رقم الصنف (1/4 على اليسار)
                  pw.Container(
                    color: black,
                    child: pw.Row(children: [
                      pw.Expanded(
                        flex: 3,
                        child: pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                              horizontal: 5, vertical: 2.5),
                          child: t('اسم الصنف', 9.5, color: PdfColors.white),
                        ),
                      ),
                      pw.Expanded(
                        flex: 1,
                        child: pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                              horizontal: 5, vertical: 2.5),
                          child: t('رقم الصنف', 9.5,
                              color: PdfColors.white, align: pw.TextAlign.left),
                        ),
                      ),
                    ]),
                  ),
                  pw.Container(
                    decoration: const pw.BoxDecoration(
                        border: pw.Border(
                            bottom: pw.BorderSide(color: black, width: 0.6))),
                    child: pw.Row(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          // الفاصل العمودي على حافة خلية الاسم (الأطول) لتجنّب stretch
                          pw.Expanded(
                            flex: 3,
                            child: pw.Container(
                              padding: const pw.EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 4),
                              decoration: const pw.BoxDecoration(
                                  border: pw.Border(
                                      left: pw.BorderSide(
                                          color: black, width: 0.6))),
                              child: t(item, 10.5),
                            ),
                          ),
                          pw.Expanded(
                            flex: 1,
                            child: pw.Padding(
                              padding: const pw.EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 4),
                              child: pw.Text(itemNo,
                                  textDirection: pw.TextDirection.ltr,
                                  textAlign: pw.TextAlign.left,
                                  style: st(10.5)),
                            ),
                          ),
                        ]),
                  ),
                  pw.Padding(
                    padding:
                        const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                    child: pw.Row(children: [
                      t('الكمية:', 11),
                      pw.Spacer(),
                      pw.Container(
                        padding: const pw.EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1.5),
                        decoration: pw.BoxDecoration(
                            border: box(1.4),
                            borderRadius: pw.BorderRadius.circular(2)),
                        child: t('$qty قطع', 11.5),
                      ),
                    ]),
                  ),
                  if (wh.isNotEmpty)
                    pw.Container(
                      decoration: const pw.BoxDecoration(
                          border: pw.Border(
                              top: pw.BorderSide(color: black, width: 0.6))),
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 5, vertical: 4),
                      child: pw.Row(children: [
                        t('المخزن:', 11),
                        pw.Spacer(),
                        t(wh, 11.5),
                      ]),
                    ),
                ]),
          ),
          // سبب الإرجاع / العطل
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 5),
            padding: const pw.EdgeInsets.all(5),
            decoration: pw.BoxDecoration(
                border: pw.Border.all(
                    color: black, width: 1.1, style: pw.BorderStyle.dashed),
                borderRadius: pw.BorderRadius.circular(3)),
            child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  t('سبب الإرجاع / العطل:', 9),
                  pw.SizedBox(height: 2),
                  t(defect, 11.5),
                  if (note.isNotEmpty) ...[
                    pw.SizedBox(height: 3),
                    t('ملاحظة: $note', 9),
                  ],
                ]),
          ),
          // 5) ملاحظة الإبلاغ عبر الواتس اب (إن وُجدت)
          if (waText.isNotEmpty) ...[
            pw.SizedBox(height: 6),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
              decoration: pw.BoxDecoration(
                  border: box(1.1), borderRadius: pw.BorderRadius.circular(3)),
              child: t(waText, 9.5, align: pw.TextAlign.center),
            ),
          ],
          // 6) التذييل
          pw.SizedBox(height: 5),
          pw.Divider(thickness: 1.4, color: black),
          pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                    child: t('طبع بواسطة: $printedBy', 8.5)),
                pw.SizedBox(width: 4),
                t('تاريخ طباعة التقرير: $printedAt', 8.5,
                    align: pw.TextAlign.left),
              ]),
          pw.SizedBox(height: 3),
          pw.Center(child: t('صنعاء - مذبح الشارع العام', 8.5)),
          pw.SizedBox(height: 3),
          pw.Center(
              child: pw.Text('- - - - - - - - - - - - - - - - - - - - - -',
                  textDirection: pw.TextDirection.ltr, style: st(8))),
        ],
      ),
    ),
  );
  return doc;
}

/// طباعة حرارية 80mm.
Future<bool> printReturnThermal(Map<String, dynamic> r) async {
  final doc = await _buildReturnThermalDoc(r);
  final bytes = await doc.save();
  return Printing.layoutPdf(
      onLayout: (format) async => bytes,
      name: 'return_${r['r_no']}_80mm.pdf',
      format: PdfPageFormat(80 * PdfPageFormat.mm, double.infinity));
}

// ================= تقرير طلب مردود مشتريات (دفعة إرسال إلى مورد) =================
Future<pw.Document> _buildDispatchDoc(
    Map<String, dynamic> d, List<Map<String, dynamic>> rows) async {
  String v(Map<String, dynamic> m, String k) => '${m[k] ?? ''}'.trim();
  String qtyOf(Object? x) {
    final n = num.tryParse('$x') ?? 0;
    return n == n.truncate() ? '${n.toInt()}' : '$n';
  }

  String day(String iso) {
    final t = DateTime.tryParse(iso);
    if (t == null) return iso;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}/${two(t.month)}/${two(t.day)}';
  }

  String itemNoOf(Map<String, dynamic> r) => '${r['r_item_no'] ?? ''}'
      .trim()
      .replaceFirst(RegExp(r'^\s*DM\s*-\s*', caseSensitive: false), '');
  final multi = d['multi'] == true;
  String supOf(Map<String, dynamic> r) => '${r['r_supplier'] ?? ''}'.trim();
  num totalN = 0;
  for (final r in rows) {
    totalN += num.tryParse('${r['r_qty']}') ?? 0;
  }
  final total = qtyOf(totalN);
  const noteText = 'ملاحظة: أُعدّ هذا التقرير لغرض التوضيح والمتابعة.';
  final sent = day(v(d, 'd_sent'));

  final allText = StringBuffer(
      'نسخة مراجعة غير محفوظة الزلب موبايل الزلب موبايل تقرير طلب مردود مشتريات المورد رمز المورد تاريخ الإرسال اسم المرسل رقم سند الاستلام رقم الدفعة رقم التقرير اسم الصنف الكمية العطل رقم الصنف إجمالي الكمية $noteText $sent $total صفحة من ');
  allText.write('${v(d, 'd_supplier')} ${v(d, 'd_supplier_code')} ${v(d, 'd_sender')} ${v(d, 'd_receipt')} ${v(d, 'd_no')} ');
  for (final r in rows) {
    allText.write('${supOf(r)} المورد ${r['r_no']} ${itemNoOf(r)} ${r['r_item']} ${qtyOf(r['r_qty'])} ${r['r_defect']} ');
  }
  final text = allText.toString();
  List<pw.Font> fontFallback = const [];
  pw.Font regular;
  pw.Font bold;
  try {
    regular = await _fetchCairo(400, text);
    bold = await _fetchCairo(700, text);
  } catch (e) {
    debugPrint('font subset fetch failed: $e');
    fontFallback = await _latinFallback();
    regular = await PdfGoogleFonts.notoSansArabicRegular();
    bold = await PdfGoogleFonts.notoSansArabicBold();
  }
  final doc = pw.Document(theme: pw.ThemeData.withFont(
      base: regular, bold: bold, fontFallback: fontFallback));
  final logo = pw.MemoryImage(base64Decode(logoBase64));

  pw.Widget cell(String t,
          {bool isBold = false,
          double size = 11,
          pw.TextAlign align = pw.TextAlign.right}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: pw.Text(t,
            textDirection: pw.TextDirection.rtl,
            textAlign: align,
            style: pw.TextStyle(
                fontSize: size,
                fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal)),
      );

  pw.Widget infoLine(String k, String val) => val.isEmpty
      ? pw.SizedBox()
      : pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 1.5),
          child: pw.RichText(
            textDirection: pw.TextDirection.rtl,
            text: pw.TextSpan(children: [
              pw.TextSpan(
                  text: '$k: ',
                  style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
              pw.TextSpan(text: val, style: const pw.TextStyle(fontSize: 11)),
            ]),
          ),
        );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      textDirection: pw.TextDirection.rtl,
      header: (ctx) {
        if (ctx.pageNumber > 1) {
          return pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 8),
            child: pw.Text(
                'تقرير طلب مردود مشتريات - ${v(d, 'd_supplier')} - صفحة ${ctx.pageNumber} من ${ctx.pagesCount}',
                textDirection: pw.TextDirection.rtl,
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
          );
        }
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Center(child: pw.Image(logo, width: 26, height: 26)),
            pw.SizedBox(height: 2),
            pw.Center(
              child: pw.Text('الزلب موبايل',
                  textDirection: pw.TextDirection.rtl,
                  style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
            ),
            pw.SizedBox(height: 2),
            pw.Center(
              child: pw.Text('تقرير طلب مردود مشتريات',
                  textDirection: pw.TextDirection.rtl,
                  style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
            ),
            if (d['draft'] == true) ...[
              pw.SizedBox(height: 4),
              pw.Center(
                child: pw.Text('نسخة مراجعة - غير محفوظة',
                    textDirection: pw.TextDirection.rtl,
                    style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700)),
              ),
            ],
            pw.SizedBox(height: 3),
            pw.Divider(thickness: 0.8, color: PdfColors.grey600),
            pw.SizedBox(height: 2),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      infoLine('المورد', v(d, 'd_supplier')),
                      infoLine('رمز المورد', v(d, 'd_supplier_code')),
                      infoLine('رقم سند الاستلام', v(d, 'd_receipt')),
                    ],
                  ),
                ),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      infoLine('تاريخ الإرسال', sent),
                      infoLine('اسم المرسل', v(d, 'd_sender')),
                      infoLine('رقم أمر الصرف', v(d, 'd_no')),
                    ],
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 4),
          ],
        );
      },
      build: (ctx) => [
        pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
            columnWidths: {
              0: const pw.FlexColumnWidth(2.4),
              1: const pw.FlexColumnWidth(0.9),
              2: const pw.FlexColumnWidth(3.2),
              3: const pw.FlexColumnWidth(1.2),
              4: const pw.FlexColumnWidth(1.2),
              if (multi) 5: const pw.FlexColumnWidth(2.0),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey300),
                children: [
                  cell('العطل', isBold: true, size: 10.5),
                  cell('الكمية', isBold: true, size: 10.5),
                  cell('اسم الصنف', isBold: true, size: 10.5),
                  cell('رقم الصنف', isBold: true, size: 10.5),
                  cell('رقم التقرير', isBold: true, size: 10.5),
                  if (multi) cell('المورد', isBold: true, size: 10.5),
                ],
              ),
              for (final r in rows)
                pw.TableRow(
                  children: [
                    cell('${r['r_defect']}'),
                    cell(qtyOf(r['r_qty']), isBold: true),
                    cell('${r['r_item']}'),
                    cell(itemNoOf(r)),
                    cell('${r['r_no']}'),
                    if (multi) cell(supOf(r)),
                  ],
                ),
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                children: [
                  cell(''),
                  cell(total, isBold: true),
                  cell('إجمالي الكمية', isBold: true),
                  cell(''),
                  cell(''),
                  if (multi) cell(''),
                ],
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 14),
        pw.Text(noteText,
            textDirection: pw.TextDirection.rtl,
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey800)),
      ],
    ),
  );
  return doc;
}

/// طباعة تقرير الدفعة مباشرة.
Future<void> printDispatchReport(
    Map<String, dynamic> d, List<Map<String, dynamic>> rows) async {
  final doc = await _buildDispatchDoc(d, rows);
  final bytes = await doc.save();
  await Printing.layoutPdf(
      onLayout: (format) async => bytes, name: 'dispatch_${d['d_no'] ?? 'draft'}.pdf');
}

/// مشاركة تقرير الدفعة كملف PDF.
Future<void> shareDispatchReport(
    Map<String, dynamic> d, List<Map<String, dynamic>> rows) async {
  final doc = await _buildDispatchDoc(d, rows);
  await Printing.sharePdf(
      bytes: await doc.save(), filename: 'dispatch_${d['d_no'] ?? 'draft'}.pdf');
}

// ================= فاتورة مردود مشتريات (معالجة واعتماد أمر صرف) =================
const _procOutcomeNames = <String, String>{
  'accepted': 'مقبول',
  'accepted_discount': 'مقبول مع خصم',
  'replaced': 'تبديل',
  'rejected': 'غير مقبول',
  'damaged': 'تالف غير مقبول',
};

const _custStatusNames = <String, String>{
  'accepted': 'مقبول',
  'rejected': 'مرفوض',
  'held': 'بضاعة أمانة',
  'review': 'قيد الفحص',
};

Future<pw.Document> _buildProcessDoc(
    Map<String, dynamic> p, List<Map<String, dynamic>> lines) async {
  String v(Map<String, dynamic> m, String k) => '${m[k] ?? ''}'.trim();
  String numText(Object? x) {
    final n = num.tryParse('$x') ?? 0;
    return n == n.truncate() ? formatAmount(n) : n.toStringAsFixed(2);
  }

  String qtyOf(Object? x) {
    final n = num.tryParse('$x') ?? 0;
    return n == n.truncate() ? '${n.toInt()}' : '$n';
  }

  String day(String iso) {
    final t = DateTime.tryParse(iso)?.toLocal();
    if (t == null) return iso;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}/${two(t.month)}/${two(t.day)}';
  }

  const curNames = {'YER': 'ريال يمني', 'USD': 'دولار', 'SAR': 'ريال سعودي'};
  final cur = curNames[v(p, 'p_currency')] ?? v(p, 'p_currency');
  final date = day(v(p, 'p_at'));
  final total = numText(p['p_total']);

  final allText = StringBuffer(
      'فاتورة مردود مشتريات الزلب موبايل للهواتف المورد رمز المورد التاريخ رقم الفاتورة رقم أمر الصرف مرجع المورد العملة اسم الصنف الحالة المخزن مخزن المحل (1) غير صالح للبيع (4) الكمية السعر الخصم الإجمالي إجمالي الفاتورة ملاحظة أعدّه العميل حالة الاستلام مقبول مرفوض بضاعة أمانة قيد الفحص $date $total $cur ');
  allText.write(
      '${v(p, 'p_supplier')} ${v(p, 'p_supplier_code')} ${v(p, 'p_no')} ${v(p, 'p_dispatch_no')} ${v(p, 'p_ref')} ${v(p, 'p_note')} ${v(p, 'p_by')} ');
  for (final o in _procOutcomeNames.values) {
    allText.write('$o ');
  }
  for (final l in lines) {
    allText.write(
        '${l['l_item']} ${l['l_customer'] ?? ''} ${warehouseLabel(l['l_wh'])} ${qtyOf(l['l_qty'])} ${numText(l['l_price'])} ${numText(l['l_discount'])} ${numText(l['l_total'])} ');
  }
  final text = allText.toString();
  List<pw.Font> fontFallback = const [];
  pw.Font regular;
  pw.Font bold;
  try {
    regular = await _fetchCairo(400, text);
    bold = await _fetchCairo(700, text);
  } catch (e) {
    debugPrint('font subset fetch failed: $e');
    fontFallback = await _latinFallback();
    regular = await PdfGoogleFonts.notoSansArabicRegular();
    bold = await PdfGoogleFonts.notoSansArabicBold();
  }
  final doc = pw.Document(theme: pw.ThemeData.withFont(
      base: regular, bold: bold, fontFallback: fontFallback));

  pw.Widget cell(String t,
          {bool isBold = false,
          double size = 10.5,
          pw.TextAlign align = pw.TextAlign.right}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
        child: pw.Text(t,
            textDirection: pw.TextDirection.rtl,
            textAlign: align,
            style: pw.TextStyle(
                fontSize: size,
                fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal)),
      );

  pw.Widget infoLine(String k, String val) => val.isEmpty
      ? pw.SizedBox()
      : pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 3),
          child: pw.RichText(
            textDirection: pw.TextDirection.rtl,
            text: pw.TextSpan(children: [
              pw.TextSpan(
                  text: '$k: ',
                  style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
              pw.TextSpan(text: val, style: const pw.TextStyle(fontSize: 11)),
            ]),
          ),
        );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.fromLTRB(24, 16, 24, 18),
      textDirection: pw.TextDirection.rtl,
      header: (ctx) => ctx.pageNumber > 1
          ? pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 8),
              child: pw.Text(
                  'فاتورة مردود مشتريات ${v(p, 'p_no')} - ${v(p, 'p_supplier')} - صفحة ${ctx.pageNumber} من ${ctx.pagesCount}',
                  textDirection: pw.TextDirection.rtl,
                  style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
            )
          : pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.center,
                  children: [
                    pw.Text('الزلب موبايل للهواتف',
                        textDirection: pw.TextDirection.rtl,
                        style: pw.TextStyle(
                            fontSize: 14, fontWeight: pw.FontWeight.bold)),
                    pw.SizedBox(width: 14),
                    pw.Text('فاتورة مردود مشتريات',
                        textDirection: pw.TextDirection.rtl,
                        style: pw.TextStyle(
                            fontSize: 13, fontWeight: pw.FontWeight.bold)),
                  ],
                ),
                pw.SizedBox(height: 3),
                pw.Divider(thickness: 0.8, color: PdfColors.grey600),
                // ثلاثة أعمدة في صفين
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          infoLine('المورد', v(p, 'p_supplier')),
                          infoLine('رمز المورد', v(p, 'p_supplier_code')),
                        ],
                      ),
                    ),
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          infoLine('رقم الفاتورة', v(p, 'p_no')),
                          infoLine('التاريخ', date),
                        ],
                      ),
                    ),
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          infoLine('رقم أمر الصرف', v(p, 'p_dispatch_no')),
                          infoLine('العملة', cur),
                          infoLine('مرجع المورد', v(p, 'p_ref')),
                        ],
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 4),
              ],
            ),
      build: (ctx) => [
        pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
            columnWidths: {
              0: const pw.FlexColumnWidth(1.3),
              1: const pw.FlexColumnWidth(1.0),
              2: const pw.FlexColumnWidth(1.1),
              3: const pw.FlexColumnWidth(0.8),
              4: const pw.FlexColumnWidth(1.2),
              5: const pw.FlexColumnWidth(1.5),
              6: const pw.FlexColumnWidth(1.6),
              7: const pw.FlexColumnWidth(1.9),
              8: const pw.FlexColumnWidth(2.7),
              9: const pw.FlexColumnWidth(0.5),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey300),
                children: [
                  cell('الإجمالي', isBold: true),
                  cell('الخصم', isBold: true),
                  cell('السعر', isBold: true),
                  cell('الكمية', isBold: true),
                  cell('حالة الاستلام', isBold: true),
                  cell('العميل', isBold: true),
                  cell('الحالة', isBold: true),
                  cell('المخزن', isBold: true),
                  cell('اسم الصنف', isBold: true),
                  cell('#', isBold: true),
                ],
              ),
              for (var i = 0; i < lines.length; i++)
                pw.TableRow(
                  children: [
                    cell(numText(lines[i]['l_total']), isBold: true),
                    cell((num.tryParse('${lines[i]['l_discount']}') ?? 0) == 0
                        ? '-'
                        : numText(lines[i]['l_discount'])),
                    cell((num.tryParse('${lines[i]['l_price']}') ?? 0) == 0
                        ? '-'
                        : numText(lines[i]['l_price'])),
                    cell(qtyOf(lines[i]['l_qty']), isBold: true),
                    cell('${lines[i]['l_customer'] ?? ''}'.isEmpty
                        ? ''
                        : (_custStatusNames['${lines[i]['l_cust_status']}'] ?? '')),
                    cell('${lines[i]['l_customer'] ?? ''}'),
                    cell(_procOutcomeNames['${lines[i]['l_outcome']}'] ??
                        '${lines[i]['l_outcome']}'),
                    cell(warehouseLabel(lines[i]['l_wh']).isEmpty
                        ? '-'
                        : warehouseLabel(lines[i]['l_wh'])),
                    cell('${lines[i]['l_item']}'),
                    cell('${i + 1}'),
                  ],
                ),
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                children: [
                  cell(total, isBold: true),
                  cell(''),
                  cell(''),
                  cell(''),
                  cell(''),
                  cell(''),
                  cell(''),
                  cell(''),
                  cell('إجمالي الفاتورة ($cur)', isBold: true),
                  cell(''),
                ],
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 12),
        if (v(p, 'p_note').isNotEmpty)
          pw.Text('ملاحظة: ${v(p, 'p_note')}',
              textDirection: pw.TextDirection.rtl,
              style: const pw.TextStyle(fontSize: 10.5)),
        pw.SizedBox(height: 4),
        pw.Text('أعدّه: ${v(p, 'p_by')}',
            textDirection: pw.TextDirection.rtl,
            style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700)),
      ],
    ),
  );
  return doc;
}

/// طباعة فاتورة مردود المشتريات.
Future<void> printProcessInvoice(
    Map<String, dynamic> p, List<Map<String, dynamic>> lines) async {
  final doc = await _buildProcessDoc(p, lines);
  final bytes = await doc.save();
  await Printing.layoutPdf(
      onLayout: (format) async => bytes, name: 'purchase_return_${p['p_no']}.pdf');
}

/// مشاركة فاتورة مردود المشتريات كملف PDF.
Future<void> shareProcessInvoice(
    Map<String, dynamic> p, List<Map<String, dynamic>> lines) async {
  final doc = await _buildProcessDoc(p, lines);
  await Printing.sharePdf(
      bytes: await doc.save(), filename: 'purchase_return_${p['p_no']}.pdf');
}

// ================= طلبية شراء إلى مورد (مقسّمة حسب المجموعة) =================
Future<pw.Document> _buildPurchaseDoc(
    Map<String, dynamic> o, List<Map<String, dynamic>> lines) async {
  String qtyOf(Object? x) {
    final n = num.tryParse('$x') ?? 0;
    return n == n.truncate() ? '${n.toInt()}' : '$n';
  }

  String day(String iso) {
    final t = DateTime.tryParse(iso)?.toLocal();
    if (t == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}/${two(t.month)}/${two(t.day)}';
  }

  const noGroup = 'بدون مجموعة';
  final groups = <String, List<Map<String, dynamic>>>{};
  num totalN = 0;
  for (final l in lines) {
    if (l['l_found'] == true) continue;
    final g = ('${l['l_group'] ?? ''}').trim().isEmpty ? noGroup : '${l['l_group']}';
    groups.putIfAbsent(g, () => []).add(l);
    totalN += num.tryParse('${l['l_qty']}') ?? 0;
  }
  final total = qtyOf(totalN);
  final supplier = '${o['o_name'] ?? ''}';
  final orderNo = '${o['o_no'] ?? ''}';
  final dateText = day('${o['o_sent'] ?? o['o_created'] ?? DateTime.now().toIso8601String()}');

  final allText = StringBuffer(
      'الزلب موبايل الزلب موبايل طلبية شراء المورد رقم الطلبية التاريخ م رقم اسم الصنف الكمية ملاحظة العميل إجمالي الكمية صفحة من $noGroup $supplier $orderNo $dateText $total 0123456789 ( ) : - / . ');
  for (final e in groups.entries) {
    allText.write('${e.key} ');
    for (final l in e.value) {
      allText.write('${l['l_name']} ${l['l_customer'] ?? ''} ${qtyOf(l['l_qty'])} ');
    }
  }
  final text = allText.toString();
  List<pw.Font> fontFallback = const [];
  pw.Font regular;
  pw.Font bold;
  try {
    regular = await _fetchCairo(400, text);
    bold = await _fetchCairo(700, text);
  } catch (e) {
    debugPrint('font subset fetch failed: $e');
    fontFallback = await _latinFallback();
    regular = await PdfGoogleFonts.notoSansArabicRegular();
    bold = await PdfGoogleFonts.notoSansArabicBold();
  }
  final doc = pw.Document(theme: pw.ThemeData.withFont(
      base: regular, bold: bold, fontFallback: fontFallback));
  final logo = pw.MemoryImage(base64Decode(logoBase64));

  pw.Widget cell(String t,
          {bool isBold = false,
          double size = 10.5,
          pw.TextAlign align = pw.TextAlign.right}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
        child: pw.Text(t,
            textDirection: pw.TextDirection.rtl,
            textAlign: align,
            style: pw.TextStyle(
                fontSize: size,
                fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal)),
      );

  final body = <pw.Widget>[];
  groups.forEach((g, ls) {
    num sub = 0;
    for (final l in ls) {
      sub += num.tryParse('${l['l_qty']}') ?? 0;
    }
    body.add(pw.Container(
      width: double.infinity,
      color: PdfColors.grey300,
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: pw.Text('$g  (${ls.length})',
          textDirection: pw.TextDirection.rtl,
          style: pw.TextStyle(fontSize: 11.5, fontWeight: pw.FontWeight.bold)),
    ));
    // الجدول يُرسم من اليسار لليمين، لذا نرتّب الأعمدة معكوسة ليظهر (رقم) أقصى اليمين
    // ثم اسم الصنف ثم الكمية ثم ملاحظة.
    body.add(pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
      columnWidths: {
        0: const pw.FlexColumnWidth(2.2), // ملاحظة
        1: const pw.FlexColumnWidth(1.1), // الكمية
        2: const pw.FlexColumnWidth(4.4), // اسم الصنف
        3: const pw.FlexColumnWidth(0.8), // رقم
      },
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.grey200),
          children: [
            cell('ملاحظة', isBold: true, size: 10.5, align: pw.TextAlign.center),
            cell('الكمية', isBold: true, size: 10.5, align: pw.TextAlign.center),
            cell('اسم الصنف', isBold: true, size: 10.5, align: pw.TextAlign.right),
            cell('رقم', isBold: true, size: 10.5, align: pw.TextAlign.center),
          ],
        ),
        for (var i = 0; i < ls.length; i++)
          pw.TableRow(children: [
            cell('${ls[i]['l_customer'] ?? ''}', size: 10),
            cell(qtyOf(ls[i]['l_qty']), isBold: true, align: pw.TextAlign.center),
            cell('${ls[i]['l_name']}'),
            cell('${i + 1}', align: pw.TextAlign.center),
          ]),
      ],
    ));
    body.add(pw.SizedBox(height: 6));
  });
  body.add(pw.Container(
    width: double.infinity,
    color: PdfColors.grey200,
    padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    child: pw.Text('إجمالي الكمية: $total',
        textDirection: pw.TextDirection.rtl,
        style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
  ));

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 20, 28, 20),
      textDirection: pw.TextDirection.rtl,
      header: (ctx) {
        if (ctx.pageNumber > 1) {
          return pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 8),
            child: pw.Text('طلبية شراء - $supplier - صفحة ${ctx.pageNumber} من ${ctx.pagesCount}',
                textDirection: pw.TextDirection.rtl,
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
          );
        }
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Row(children: [
              pw.Image(logo, width: 30, height: 30),
              pw.SizedBox(width: 8),
              pw.Text('الزلب موبايل',
                  textDirection: pw.TextDirection.rtl,
                  style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
              pw.Spacer(),
              pw.Text('طلبية شراء',
                  textDirection: pw.TextDirection.rtl,
                  style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
            ]),
            pw.Divider(thickness: 0.6, color: PdfColors.grey600, height: 8),
            pw.Row(children: [
              pw.Expanded(
                child: pw.Text('المورد: $supplier',
                    textDirection: pw.TextDirection.rtl,
                    style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
              ),
              pw.Expanded(
                child: pw.Text('رقم الطلبية: $orderNo     التاريخ: $dateText',
                    textDirection: pw.TextDirection.rtl,
                    style: const pw.TextStyle(fontSize: 10.5)),
              ),
            ]),
            pw.SizedBox(height: 4),
          ],
        );
      },
      build: (ctx) => body,
    ),
  );
  return doc;
}

Future<void> sharePurchaseOrder(
    Map<String, dynamic> o, List<Map<String, dynamic>> lines) async {
  final doc = await _buildPurchaseDoc(o, lines);
  await Printing.sharePdf(
      bytes: await doc.save(), filename: 'purchase_order_${o['o_no']}.pdf');
}

Future<void> printPurchaseOrder(
    Map<String, dynamic> o, List<Map<String, dynamic>> lines) async {
  final doc = await _buildPurchaseDoc(o, lines);
  final bytes = await doc.save();
  await Printing.layoutPdf(
      onLayout: (format) async => bytes, name: 'purchase_order_${o['o_no']}.pdf');
}


// ================= تقرير طلب مردود مشتريات - نسخة حرارية 80mm =================
Future<pw.Document> _buildDispatchThermalDoc(
    Map<String, dynamic> d, List<Map<String, dynamic>> rows) async {
  String v(String k) => '${d[k] ?? ''}'.trim();
  String qtyOf(Object? x) {
    final n = num.tryParse('$x') ?? 0;
    return n == n.truncate() ? '${n.toInt()}' : '$n';
  }

  String two(int n) => n.toString().padLeft(2, '0');
  String stamp(DateTime t) =>
      '${t.year}/${two(t.month)}/${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  final sentDay = DateTime.tryParse(v('d_sent'));
  final dateText =
      sentDay == null ? v('d_sent') : '${sentDay.year}/${two(sentDay.month)}/${two(sentDay.day)}';
  final printedAt = stamp(DateTime.now());
  final printedBy = v('_printed_by');
  final no = v('d_no');
  final supplier = v('d_supplier');
  final code = v('d_supplier_code').toUpperCase();
  num totalN = 0;
  for (final r in rows) {
    totalN += num.tryParse('${r['r_qty']}') ?? 0;
  }
  final total = qtyOf(totalN);
  String itemNo(Map<String, dynamic> r) => '${r['r_item_no'] ?? ''}'
      .trim()
      .replaceFirst(RegExp(r'^\s*DM\s*-\s*', caseSensitive: false), '');
  final multi = d['multi'] == true;
  const closing = 'تم إعداد هذا التقرير لغرض المتابعه و المراجعه';

  final sb = StringBuffer(
      'الزلب موبايل للهواتف تقرير طلب مردود مشتريات رقم أمر الصرف التاريخ المورد رقم التقرير رقم الصنف اسم الصنف الكمية إجمالي الكمية قطع $closing طبع بواسطة تاريخ طباعة التقرير صنعاء - مذبح الشارع العام نسخة مراجعة غير محفوظة / : - ');
  sb.write('$dateText $printedAt $printedBy $no $supplier $code $total ');
  for (final r in rows) {
    sb.write('${r['r_supplier'] ?? ''} ${r['r_no']} ${itemNo(r)} ${r['r_item']} ${qtyOf(r['r_qty'])} ');
  }
  final text = sb.toString();
  List<pw.Font> fontFallback = const [];
  pw.Font regular;
  pw.Font bold;
  try {
    regular = await _fetchCairo(700, text);
    bold = await _fetchCairo(900, text);
  } catch (e) {
    debugPrint('font subset fetch failed: $e');
    fontFallback = await _latinFallback();
    regular = await PdfGoogleFonts.notoSansArabicBold();
    bold = await PdfGoogleFonts.notoSansArabicBold();
  }
  final doc = pw.Document(theme: pw.ThemeData.withFont(
      base: regular, bold: bold, fontFallback: fontFallback));

  const black = PdfColors.black;
  pw.TextStyle st(double size, {PdfColor color = black, double? h}) => pw.TextStyle(
      fontSize: size * 0.76, fontWeight: pw.FontWeight.bold, color: color, height: h);
  pw.Widget t(String x, double size,
          {PdfColor color = black,
          pw.TextAlign align = pw.TextAlign.right,
          pw.TextDirection dir = pw.TextDirection.rtl,
          double? h}) =>
      pw.Text(x, textDirection: dir, textAlign: align, style: st(size, color: color, h: h));
  pw.Border box(double w) => pw.Border.all(color: black, width: w);
  pw.Widget ltr(String x, double size, {pw.TextAlign align = pw.TextAlign.left}) =>
      pw.Text(x, textDirection: pw.TextDirection.ltr, textAlign: align, style: st(size, h: 0.85));

  const wNo = 1.0, wItem = 3.0, wQty = 1.0;
  pw.Widget headCell(String x, double w) => pw.Expanded(
      flex: (w * 10).round(),
      child: pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2.5),
          child: t(x, 9, color: PdfColors.white, align: pw.TextAlign.center)));

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat(80 * PdfPageFormat.mm, double.infinity,
          marginLeft: 4 * PdfPageFormat.mm,
          marginRight: 4 * PdfPageFormat.mm,
          marginTop: 4 * PdfPageFormat.mm,
          marginBottom: 6 * PdfPageFormat.mm),
      textDirection: pw.TextDirection.rtl,
      build: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Center(child: t('الزلب موبايل للهواتف', 15)),
          pw.SizedBox(height: 4),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(vertical: 3, horizontal: 4),
            decoration: pw.BoxDecoration(
                color: black, borderRadius: pw.BorderRadius.circular(2)),
            child: pw.Center(
                child: t('تقرير طلب مردود مشتريات', 11.5, color: PdfColors.white)),
          ),
          if (d['draft'] == true) ...[
            pw.SizedBox(height: 3),
            pw.Center(child: t('نسخة مراجعة غير محفوظة', 8.5)),
          ],
          pw.SizedBox(height: 3),
          pw.Divider(thickness: 1.6, color: black),
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 2),
            padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            decoration: pw.BoxDecoration(
                border: box(1.4), borderRadius: pw.BorderRadius.circular(3)),
            child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  t(no.isEmpty ? 'رقم أمر الصرف: -' : 'رقم أمر الصرف: $no', 12),
                  t(dateText, 9.5, dir: pw.TextDirection.ltr),
                ]),
          ),
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 5),
            padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            decoration: pw.BoxDecoration(
                border: box(1.1), borderRadius: pw.BorderRadius.circular(3)),
            child: pw.Row(children: [
              pw.Expanded(child: t('المورد: $supplier', 11)),
              if (code.isNotEmpty)
                pw.Container(
                  padding:
                      const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                  decoration: pw.BoxDecoration(
                      color: black, borderRadius: pw.BorderRadius.circular(2)),
                  child: pw.Text(code,
                      textDirection: pw.TextDirection.ltr,
                      style: st(10, color: PdfColors.white)),
                ),
            ]),
          ),
          // جدول الأصناف: رقم التقرير | رقم الصنف + الاسم تحته | الكمية
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 5),
            decoration: pw.BoxDecoration(
                border: box(1.1), borderRadius: pw.BorderRadius.circular(3)),
            child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  pw.Container(
                    color: black,
                    child: pw.Row(children: [
                      headCell('رقم التقرير', wNo),
                      headCell('الصنف', wItem),
                      headCell('الكمية', wQty),
                    ]),
                  ),
                  for (final r in rows)
                    pw.Container(
                      decoration: const pw.BoxDecoration(
                          border: pw.Border(
                              bottom: pw.BorderSide(color: black, width: 0.5))),
                      child: pw.Row(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Expanded(
                              flex: (wNo * 10).round(),
                              child: pw.Padding(
                                padding: const pw.EdgeInsets.symmetric(
                                    horizontal: 4, vertical: 1.5),
                                child: pw.Center(child: ltr('${r['r_no']}', 10.5, align: pw.TextAlign.center)),
                              ),
                            ),
                            pw.Expanded(
                              flex: (wItem * 10).round(),
                              child: pw.Container(
                                padding: const pw.EdgeInsets.symmetric(
                                    horizontal: 4, vertical: 1.5),
                                decoration: const pw.BoxDecoration(
                                    border: pw.Border(
                                        right: pw.BorderSide(color: black, width: 0.5),
                                        left: pw.BorderSide(color: black, width: 0.5))),
                                child: pw.Column(
                                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                                    children: [
                                      if (multi)
                                        t('${r['r_supplier'] ?? ''}', 8.5, h: 0.85),
                                      ltr(itemNo(r), 10.5, align: pw.TextAlign.right),
                                      t('${r['r_item']}', 9.5, h: 0.85),
                                    ]),
                              ),
                            ),
                            pw.Expanded(
                              flex: (wQty * 10).round(),
                              child: pw.Padding(
                                padding: const pw.EdgeInsets.symmetric(
                                    horizontal: 4, vertical: 1.5),
                                child: pw.Center(child: t(qtyOf(r['r_qty']), 11.5, h: 0.85)),
                              ),
                            ),
                          ]),
                    ),
                  pw.Container(
                    color: PdfColors.grey300,
                    padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                    child: pw.Row(children: [
                      t('إجمالي الكمية:', 11),
                      pw.Spacer(),
                      t('$total قطع', 12),
                    ]),
                  ),
                ]),
          ),
          pw.SizedBox(height: 6),
          pw.Center(child: t(closing, 9, align: pw.TextAlign.center)),
          pw.SizedBox(height: 5),
          pw.Divider(thickness: 1.4, color: black),
          pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(child: t('طبع بواسطة: $printedBy', 8.5)),
                pw.SizedBox(width: 4),
                t('تاريخ طباعة التقرير: $printedAt', 8.5, align: pw.TextAlign.left),
              ]),
          pw.SizedBox(height: 3),
          pw.Center(child: t('صنعاء - مذبح الشارع العام', 8.5)),
          pw.SizedBox(height: 3),
          pw.Center(
              child: pw.Text('- - - - - - - - - - - - - - - - - - - - - -',
                  textDirection: pw.TextDirection.ltr, style: st(8))),
        ],
      ),
    ),
  );
  return doc;
}

/// طباعة حرارية 80mm لأمر الصرف.
Future<void> printDispatchThermal(
    Map<String, dynamic> d, List<Map<String, dynamic>> rows) async {
  final doc = await _buildDispatchThermalDoc(d, rows);
  final bytes = await doc.save();
  await Printing.layoutPdf(
      onLayout: (format) async => bytes,
      name: 'dispatch_${d['d_no'] ?? 'draft'}_80mm.pdf',
      format: PdfPageFormat(80 * PdfPageFormat.mm, double.infinity));
}
