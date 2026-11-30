import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'logo_data.dart';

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

/// يجلب خط Cairo من خادم جوجل مباشرة (نسخة مصغّرة تحتوي الحروف المستخدمة فقط).
/// هذا بديل موثوق عن PdfGoogleFonts التي قد تفشل عند تغيّر روابط الخطوط.
Future<pw.Font> _fetchCairo(int weight, String text) async {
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
      'https://fonts.googleapis.com/css2?family=Cairo:wght@$weight&text=$q');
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
Future<void> shareStatementPdf({
  required String title,
  required String subtitle,
  required List<MapEntry<String, String>> summary,
  required List<String> headers,
  required List<List<String>> rows,
  required List<double> flex,
  required String filename,
}) async {
  final allText = StringBuffer('$title $subtitle مؤسسة الزلب موبايل تاريخ الإصدار: صفحة من لا توجد حركات ');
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
  final text = allText.toString();
  pw.Font regular;
  pw.Font bold;
  try {
    regular = await _fetchCairo(400, text);
    bold = await _fetchCairo(700, text);
  } catch (e) {
    debugPrint('font subset fetch failed: $e');
    regular = await PdfGoogleFonts.cairoRegular();
    bold = await PdfGoogleFonts.cairoBold();
  }
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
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
            fontSize: size,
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
    ],
  );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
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
        pw.Center(child: pw.Image(logo, width: 38, height: 38)),
        pw.SizedBox(height: 6),
        pw.Center(
          child: pw.Text('مؤسسة الزلب موبايل',
              textDirection: pw.TextDirection.rtl,
              style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
        ),
        pw.Center(
          child: pw.Text(title,
              textDirection: pw.TextDirection.rtl,
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
        ),
        pw.Center(
          child: pw.Text(subtitle,
              textDirection: pw.TextDirection.rtl,
              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
        ),
        pw.Center(
          child: pw.Text('تاريخ الإصدار: ${_nowText()}',
              textDirection: pw.TextDirection.rtl,
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
        ),
        pw.SizedBox(height: 14),
        summaryTable,
        pw.SizedBox(height: 14),
        if (rows.isEmpty)
          pw.Center(
            child: pw.Text('لا توجد حركات',
                textDirection: pw.TextDirection.rtl,
                style: const pw.TextStyle(color: PdfColors.grey700)),
          )
        else
          dataTable,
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
    MapEntry('العطل', v('r_defect')),
    if (v('r_note').isNotEmpty) MapEntry('ملاحظة', v('r_note')),
    if (v('r_by').isNotEmpty) MapEntry('أعدّه', v('r_by')),
  ].where((e) => e.value.isNotEmpty).toList();

  final allText = StringBuffer(
      'مؤسسة الزلب موبايل تقرير مرتجع مورد رقم التقرير التاريخ توقيع المسؤول استلام المورد التوقيع $dateText ${v('r_no')} $waText ');
  for (final e in rows) {
    allText.write('${e.key} ${e.value} ');
  }
  final text = allText.toString();
  pw.Font regular;
  pw.Font bold;
  try {
    regular = await _fetchCairo(400, text);
    bold = await _fetchCairo(700, text);
  } catch (e) {
    debugPrint('font subset fetch failed: $e');
    regular = await PdfGoogleFonts.cairoRegular();
    bold = await PdfGoogleFonts.cairoBold();
  }
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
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
            child: pw.Text('مؤسسة الزلب موبايل',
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
Future<void> printReturnReport(Map<String, dynamic> r) async {
  final doc = await _buildReturnDoc(r);
  final bytes = await doc.save();
  await Printing.layoutPdf(
      onLayout: (format) async => bytes, name: 'return_${r['r_no']}.pdf');
}

/// مشاركة التقرير كملف PDF.
Future<void> shareReturnReport(Map<String, dynamic> r) async {
  final doc = await _buildReturnDoc(r);
  await Printing.sharePdf(
      bytes: await doc.save(), filename: 'return_${r['r_no']}.pdf');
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

  num totalN = 0;
  for (final r in rows) {
    totalN += num.tryParse('${r['r_qty']}') ?? 0;
  }
  final total = qtyOf(totalN);
  const noteText = 'ملاحظة: أُعدّ هذا التقرير لغرض التوضيح والمتابعة.';
  final sent = day(v(d, 'd_sent'));

  final allText = StringBuffer(
      'نسخة مراجعة غير محفوظة مؤسسة الزلب موبايل الزلب موبايل تقرير طلب مردود مشتريات المورد رمز المورد تاريخ الإرسال اسم المرسل رقم سند الاستلام رقم الدفعة رقم التقرير اسم الصنف الكمية العطل إجمالي الكمية $noteText $sent $total صفحة من ');
  allText.write('${v(d, 'd_supplier')} ${v(d, 'd_supplier_code')} ${v(d, 'd_sender')} ${v(d, 'd_receipt')} ${v(d, 'd_no')} ');
  for (final r in rows) {
    allText.write('${r['r_no']} ${r['r_item']} ${qtyOf(r['r_qty'])} ${r['r_defect']} ');
  }
  final text = allText.toString();
  pw.Font regular;
  pw.Font bold;
  try {
    regular = await _fetchCairo(400, text);
    bold = await _fetchCairo(700, text);
  } catch (e) {
    debugPrint('font subset fetch failed: $e');
    regular = await PdfGoogleFonts.cairoRegular();
    bold = await PdfGoogleFonts.cairoBold();
  }
  final doc = pw.Document(theme: pw.ThemeData.withFont(base: regular, bold: bold));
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
            pw.Center(child: pw.Image(logo, width: 38, height: 38)),
            pw.SizedBox(height: 6),
            pw.Center(
              child: pw.Text('الزلب موبايل',
                  textDirection: pw.TextDirection.rtl,
                  style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
            ),
            pw.SizedBox(height: 6),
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
            pw.SizedBox(height: 8),
            pw.Divider(thickness: 0.8, color: PdfColors.grey600),
            pw.SizedBox(height: 4),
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
                      infoLine('رقم الدفعة', v(d, 'd_no')),
                    ],
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 8),
          ],
        );
      },
      build: (ctx) => [
        pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
            columnWidths: {
              0: const pw.FlexColumnWidth(1.2),
              1: const pw.FlexColumnWidth(3.6),
              2: const pw.FlexColumnWidth(0.9),
              3: const pw.FlexColumnWidth(2.6),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey300),
                children: [
                  cell('رقم التقرير', isBold: true, size: 10.5),
                  cell('اسم الصنف', isBold: true, size: 10.5),
                  cell('الكمية', isBold: true, size: 10.5),
                  cell('العطل', isBold: true, size: 10.5),
                ],
              ),
              for (final r in rows)
                pw.TableRow(
                  children: [
                    cell('${r['r_no']}'),
                    cell('${r['r_item']}'),
                    cell(qtyOf(r['r_qty']), isBold: true),
                    cell('${r['r_defect']}'),
                  ],
                ),
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                children: [
                  cell(''),
                  cell('إجمالي الكمية', isBold: true),
                  cell(total, isBold: true),
                  cell(''),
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
      'مؤسسة الزلب موبايل الزلب موبايل طلبية شراء المورد رقم الطلبية التاريخ م رقم اسم الصنف الكمية ملاحظة العميل إجمالي الكمية صفحة من $noGroup $supplier $orderNo $dateText $total 0123456789 ( ) : - / . ');
  for (final e in groups.entries) {
    allText.write('${e.key} ');
    for (final l in e.value) {
      allText.write('${l['l_name']} ${l['l_customer'] ?? ''} ${qtyOf(l['l_qty'])} ');
    }
  }
  final text = allText.toString();
  pw.Font regular;
  pw.Font bold;
  try {
    regular = await _fetchCairo(400, text);
    bold = await _fetchCairo(700, text);
  } catch (e) {
    debugPrint('font subset fetch failed: $e');
    regular = await PdfGoogleFonts.cairoRegular();
    bold = await PdfGoogleFonts.cairoBold();
  }
  final doc = pw.Document(theme: pw.ThemeData.withFont(base: regular, bold: bold));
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
