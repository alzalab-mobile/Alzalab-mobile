import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xml/xml.dart';

import 'app_state.dart';
import 'brand.dart';
import 'items_source.dart';
import 'utils.dart';

final _isb = Supabase.instance.client;

class _Field {
  final String key;
  final String label;
  final bool required;
  const _Field(this.key, this.label, this.required);
}

const _importFields = <_Field>[
  _Field('item_no', 'رقم الصنف', true),
  _Field('name', 'اسم الصنف', true),
  _Field('group_no', 'رقم المجموعة', false),
  _Field('group_name', 'اسم المجموعة', false),
  _Field('sub_name', 'اسم المجموعة الفرعية', false),
  _Field('item_type', 'نوع الصنف', false),
  _Field('barcode', 'الباركود', false),
  _Field('foreign_name', 'الاسم الأجنبي', false),
  _Field('qty', 'الكمية المتوفرة', false),
  _Field('cost', 'التكلفة', false),
];

/// تطبيع عنوان العمود للمطابقة.
String _hn(String s) {
  var t = s.toLowerCase();
  t = t.replaceAll(RegExp('[ً-ٰٟـ]'), '');
  t = t.replaceAll(RegExp('[أإآ]'), 'ا').replaceAll('ى', 'ي').replaceAll('ة', 'ه');
  t = t.replaceAll(RegExp(r'[_\-\s]+'), ' ').trim();
  return t;
}

bool _headerMatches(String f, String raw) {
  final h = _hn(raw);
  if (h.isEmpty) return false;
  bool has(String x) => h.contains(x);
  switch (f) {
    case 'item_no':
      return h == 'item no' ||
          h == 'itemno' ||
          h == 'item code' ||
          h == 'code' ||
          ((has('رقم') || has('كود') || has('رمز')) &&
              (has('صنف') || has('ماده')) &&
              !has('اسم'));
    case 'name':
      return h == 'name' ||
          h == 'item name' ||
          h == 'itemname' ||
          (has('اسم') && (has('صنف') || has('ماده')));
    case 'group_no':
      return h == 'group no' ||
          h == 'groupno' ||
          ((has('رقم') || has('كود') || has('رمز')) &&
              has('مجموعه') &&
              !has('فرعي'));
    case 'group_name':
      return h == 'group name' || (has('اسم') && has('مجموعه') && !has('فرعي'));
    case 'sub_name':
      return h == 'sub name' || (has('فرعي') && !has('رقم'));
    case 'item_type':
      return h == 'item type' || h == 'type' || has('نوع');
    case 'barcode':
      return h == 'barcode' || has('باركود') || has('بار كود');
    case 'foreign_name':
      return h == 'foreign name' || h == 'foreign' || has('اجنبي');
    case 'qty':
      return h == 'qty' ||
          h == 'quantity' ||
          has('كميه') ||
          has('رصيد') ||
          has('متوفر') ||
          has('مخزون');
    case 'cost':
      return h == 'cost' || has('تكلفه') || has('تكلفة') || has('سعر الشراء') || has('توريد');
  }
  return false;
}

/// تحويل نص رقمي من إكسل (مثل 6.28E12 أو 123.0) إلى نص صحيح.
String _numText(String s) {
  final t = s.trim();
  if (RegExp(r'^-?\d+\.0+$').hasMatch(t)) return t.substring(0, t.indexOf('.'));
  if (RegExp(r'^-?\d+(\.\d+)?[eE][+-]?\d+$').hasMatch(t)) {
    final v = double.tryParse(t);
    if (v != null && v == v.truncateToDouble() && v.abs() < 1e15) {
      return v.toInt().toString();
    }
  }
  return t;
}

List<List<String>> _parseCsv(String text) {
  if (text.startsWith('﻿')) text = text.substring(1);
  final firstLine =
      text.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  final counts = <String, int>{
    ',': ','.allMatches(firstLine).length,
    ';': ';'.allMatches(firstLine).length,
    '\t': '\t'.allMatches(firstLine).length,
  };
  var delim = ',';
  var best = -1;
  counts.forEach((k, v) {
    if (v > best) {
      best = v;
      delim = k;
    }
  });
  final rows = <List<String>>[];
  var row = <String>[];
  final sb = StringBuffer();
  var inQ = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (inQ) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          sb.write('"');
          i++;
        } else {
          inQ = false;
        }
      } else {
        sb.write(c);
      }
    } else if (c == '"') {
      inQ = true;
    } else if (c == delim) {
      row.add(sb.toString());
      sb.clear();
    } else if (c == '\n') {
      row.add(sb.toString());
      sb.clear();
      rows.add(row);
      row = <String>[];
    } else if (c != '\r') {
      sb.write(c);
    }
  }
  if (sb.isNotEmpty || row.isNotEmpty) {
    row.add(sb.toString());
    rows.add(row);
  }
  return rows;
}

int _colIndex(String ref) {
  var n = 0;
  for (final u in ref.codeUnits) {
    if (u >= 65 && u <= 90) {
      n = n * 26 + (u - 64);
    } else if (u >= 97 && u <= 122) {
      n = n * 26 + (u - 96);
    } else {
      break;
    }
  }
  return n - 1;
}

/// قراءة أول ورقة من ملف xlsx بدون مكتبة إكسل (zip + xml).
List<List<String>> _parseXlsx(Uint8List bytes) {
  final arc = ZipDecoder().decodeBytes(bytes);
  String textOf(ArchiveFile f) =>
      utf8.decode(f.content as List<int>, allowMalformed: true);

  final shared = <String>[];
  final sf = arc.findFile('xl/sharedStrings.xml');
  if (sf != null) {
    final doc = XmlDocument.parse(textOf(sf));
    for (final si in doc.findAllElements('si')) {
      shared.add(si.findAllElements('t').map((e) => e.innerText).join());
    }
  }
  final sheets = arc.files
      .where((f) =>
          f.name.startsWith('xl/worksheets/sheet') && f.name.endsWith('.xml'))
      .toList()
    ..sort((a, b) => a.name.compareTo(b.name));
  if (sheets.isEmpty) throw 'لم أجد ورقة بيانات في الملف';
  final first = arc.findFile('xl/worksheets/sheet1.xml') ?? sheets.first;
  final doc = XmlDocument.parse(textOf(first));
  final out = <List<String>>[];
  for (final r in doc.findAllElements('row')) {
    final cells = <int, String>{};
    var maxC = -1;
    var auto = 0;
    for (final c in r.findElements('c')) {
      final ref = c.getAttribute('r');
      final idx = ref == null ? auto : _colIndex(ref);
      auto = idx + 1;
      final t = c.getAttribute('t');
      String val = '';
      if (t == 'inlineStr') {
        val = c.findAllElements('t').map((e) => e.innerText).join();
      } else {
        final vEl = c.findElements('v').toList();
        final raw = vEl.isEmpty ? '' : vEl.first.innerText;
        if (t == 's') {
          final i = int.tryParse(raw);
          val = (i != null && i >= 0 && i < shared.length) ? shared[i] : '';
        } else if (t == 'str' || t == 'b' || t == 'e') {
          val = raw;
        } else {
          val = _numText(raw);
        }
      }
      cells[idx] = val;
      if (idx > maxC) maxC = idx;
    }
    out.add([for (var i = 0; i <= maxC; i++) (cells[i] ?? '')]);
  }
  return out;
}

class ItemsImportPage extends StatefulWidget {
  const ItemsImportPage({super.key});
  @override
  State<ItemsImportPage> createState() => _ItemsImportPageState();
}

class _ItemsImportPageState extends State<ItemsImportPage> {
  String _fileName = '';
  List<String> _headers = [];
  List<List<String>> _data = [];
  final Map<String, int?> _map = {};
  bool _busy = false;
  bool _uploading = false;
  int _done = 0;
  String? _result;
  String? _error;
  int _src = 1; // 1 = يمن سوفت (بعناوين) ، 2 = ديو ماس (بلا صف عناوين)

  @override
  void initState() {
    super.initState();
    itemsSrcTick.addListener(_loadSrc);
    _loadSrc();
  }

  @override
  void dispose() {
    itemsSrcTick.removeListener(_loadSrc);
    super.dispose();
  }

  Future<void> _loadSrc() async {
    try {
      final i = await loadItemsSrc();
      if (mounted) setState(() => _src = i.active);
    } catch (_) {}
  }

  // ديو ماس: ملف بلا عناوين. A رقم المجموعة، B اسم المجموعة، C الباركود،
  // D اسم الصنف، E رقم الوحدة، F اسم الوحدة، G التكلفة، H الكمية، I يُتجاهل
  void _applyDuoMas(List<List<String>> rows, String fileName) {
    // الصنف الواحد قد يأتي بعدة وحدات (1.14.1 ، 1.14.2 ...): نعتمد وحدة «الحبة» فقط،
    // وإن لم توجد فأصغر رقم وحدة.
    final seen = <String, List<String>>{};
    bool isPiece(List<String> r) =>
        r[5].trim().replaceAll('ة', 'ه') == 'حبه';
    num unitOf(List<String> r) => num.tryParse(r[4].trim()) ?? 1e9;
    for (final r0 in rows) {
      if (r0.length < 8) continue;
      final r = List<String>.from(r0);
      final bc = _numText(r[2]).trim();
      if (!RegExp(r'\d').hasMatch(bc) || r[3].trim().isEmpty) continue;
      r[2] = bc;
      final cut = bc.lastIndexOf('.');
      final key = cut > 0 ? bc.substring(0, cut) : bc;
      final old = seen[key];
      if (old == null) {
        seen[key] = r;
      } else if (isPiece(r) && !isPiece(old)) {
        seen[key] = r;
      } else if (isPiece(r) == isPiece(old) && unitOf(r) < unitOf(old)) {
        seen[key] = r;
      }
    }
    setState(() {
      _fileName = fileName;
      _headers = const [
        'A رقم المجموعة',
        'B اسم المجموعة',
        'C رقم الباركود',
        'D اسم الصنف',
        'E رقم الوحدة',
        'F اسم الوحدة',
        'G التكلفة',
        'H الكمية',
        'I (يُتجاهل)',
      ];
      _data = seen.values.toList();
      _map
        ..clear()
        ..addAll({
          'item_no': 2,
          'name': 3,
          'group_no': 0,
          'group_name': 1,
          'sub_name': null,
          'item_type': null,
          'barcode': 2,
          'foreign_name': null,
          'qty': 7,
          'cost': 6,
        });
      _busy = false;
    });
  }

  Future<void> _pick() async {
    setState(() {
      _error = null;
      _result = null;
      _busy = true;
    });
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['csv', 'xlsx', 'txt'],
      );
      if (files.isEmpty) {
        setState(() => _busy = false);
        return;
      }
      final f = files.first;
      final bytes = await f.readAsBytes();
      List<List<String>> rows;
      final isXlsx = f.name.toLowerCase().endsWith('.xlsx') ||
          (bytes.length > 3 && bytes[0] == 0x50 && bytes[1] == 0x4B);
      if (isXlsx) {
        rows = _parseXlsx(bytes);
      } else {
        final text = utf8.decode(bytes, allowMalformed: true);
        if ('�'.allMatches(text).length > 5) {
          throw 'الترميز غير مدعوم. احفظ الملف بصيغة CSV UTF-8 أو بصيغة xlsx';
        }
        rows = _parseCsv(text);
      }
      rows = rows.where((r) => r.any((c) => c.trim().isNotEmpty)).toList();
      if (_src == 2) {
        if (rows.isEmpty) throw 'الملف فارغ أو لا يحتوي بيانات';
        _applyDuoMas(rows, f.name);
        return;
      }
      if (rows.length < 2) throw 'الملف فارغ أو لا يحتوي بيانات';

      // البحث عن صف العناوين بين أول 15 صفًا
      var bestRow = -1;
      var bestScore = 0;
      for (var i = 0; i < rows.length && i < 15; i++) {
        var score = 0;
        for (final fld in _importFields) {
          if (rows[i].any((h) => _headerMatches(fld.key, h))) score++;
        }
        if (score > bestScore) {
          bestScore = score;
          bestRow = i;
        }
      }
      if (bestRow < 0 || bestScore < 2) {
        throw 'لم أتعرف على صف عناوين الأعمدة. تأكد أن الملف يحتوي (رقم الصنف) و(اسم الصنف)';
      }
      final headers = rows[bestRow].map((h) => h.trim()).toList();
      final map = <String, int?>{};
      final used = <int>{};
      for (final fld in _importFields) {
        int? found;
        for (var i = 0; i < headers.length; i++) {
          if (!used.contains(i) && _headerMatches(fld.key, headers[i])) {
            found = i;
            break;
          }
        }
        if (found != null) used.add(found);
        map[fld.key] = found;
      }
      setState(() {
        _fileName = f.name;
        _headers = headers;
        // نعتمد فقط الصفوف التي فيها رقم صنف (يحتوي رقمًا)؛ تُهمل صفوف العناوين المتكررة وعناوين المخزن
        final noIdx = map['item_no'];
        _data = rows.sublist(bestRow + 1).where((r) {
          if (noIdx == null || noIdx >= r.length) return false;
          return RegExp(r'\d').hasMatch(r[noIdx]);
        }).toList();
        _map
          ..clear()
          ..addAll(map);
        _busy = false;
      });
    } catch (e) {
      setState(() {
        _error = '$e';
        _busy = false;
      });
    }
  }

  String _cell(List<String> row, String key) {
    final i = _map[key];
    if (i == null || i >= row.length) return '';
    return row[i].trim();
  }

  List<Map<String, String>> _validRows() {
    final out = <Map<String, String>>[];
    for (final r in _data) {
      final no = _numText(_cell(r, 'item_no'));
      final name = _cell(r, 'name');
      if (no.isEmpty || name.isEmpty) continue;
      out.add({
        'item_no': no,
        'name': name,
        'group_no': _numText(_cell(r, 'group_no')),
        'group_name': _cell(r, 'group_name'),
        'sub_name': _cell(r, 'sub_name'),
        'item_type': _cell(r, 'item_type'),
        'barcode': _numText(_cell(r, 'barcode')),
        'foreign_name': _numText(_cell(r, 'foreign_name')),
        'qty': _cell(r, 'qty'),
        'cost': _cell(r, 'cost'),
      });
    }
    return out;
  }

  Future<void> _chooseHeader(_Field f) async {
    final v = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: ConstrainedBox(
            constraints:
                BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
            child: ListView(
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text('عمود «${f.label}»',
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w900)),
                ),
                if (!f.required)
                  ListTile(
                      title: const Text('بدون (لا يوجد في الملف)'),
                      onTap: () => Navigator.pop(ctx, -1)),
                for (var i = 0; i < _headers.length; i++)
                  if (_headers[i].isNotEmpty)
                    ListTile(
                        title: Text(_headers[i]),
                        onTap: () => Navigator.pop(ctx, i)),
              ],
            ),
          ),
        ),
      ),
    );
    if (v == null) return;
    setState(() => _map[f.key] = v < 0 ? null : v);
  }

  Future<void> _upload() async {
    final rows = _validRows();
    if (rows.isEmpty) return;
    setState(() {
      _uploading = true;
      _done = 0;
      _result = null;
      _error = null;
    });
    try {
      const batch = 400;
      for (var i = 0; i < rows.length; i += batch) {
        final end = i + batch > rows.length ? rows.length : i + batch;
        await _isb.rpc('items_import_batch',
            params: {'p_rows': rows.sublist(i, end), 'p_reset': i == 0});
        if (mounted) setState(() => _done = end);
      }
      final res = await _isb.rpc('items_import_apply');
      final s = '$res';
      final m = RegExp(r'rows in file: (\d+) \| new: (\d+) \| updated: (\d+) \| skipped: (\d+)')
          .firstMatch(s);
      _result = m == null
          ? s
          : 'عدد الصفوف: ${m.group(1)}\nأصناف جديدة: ${m.group(2)}\nأصناف محدّثة: ${m.group(3)}\nمتجاهلة: ${m.group(4)}';
      notifyChanged();
    } catch (e) {
      final raw = e is PostgrestException
          ? '${e.message}${e.details != null ? ' | ${e.details}' : ''}${e.hint != null ? ' | ${e.hint}' : ''}'
          : '$e';
      _error = '${arabicError(e)}\n[$raw]\n(تم رفع $_done من ${rows.length} صف)';
    }
    if (mounted) setState(() => _uploading = false);
  }

  @override
  Widget build(BuildContext context) {
    final valid = _data.isEmpty ? 0 : _validRows().length;
    final ready = _map['item_no'] != null && _map['name'] != null && valid > 0;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(children: [
          const Text('الاستيراد إلى القاعدة:',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280))),
          const SizedBox(width: 4),
          const SourceChip(),
        ]),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE5E7EB)),
          ),
          child: const Text(
              'اختر ملف الأصناف كما يخرج من برنامج المحاسبة (xlsx أو CSV UTF-8). '
              'يتعرّف التطبيق على عناوين الأعمدة بنفسه، ويضيف الأصناف الجديدة ويحدّث الموجودة ولا يحذف شيئًا.',
              style: TextStyle(fontSize: 12.5, height: 1.5, color: Color(0xFF5B6572))),
        ),
        const SizedBox(height: 12),
        Center(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF2A3136),
              foregroundColor: brandGold,
              elevation: 0,
              minimumSize: const Size(190, 46),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: (_busy || _uploading) ? null : _pick,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: brandGold))
                : const Icon(Icons.upload_file),
            label: Text(_fileName.isEmpty ? 'اختيار ملف' : 'اختيار ملف آخر',
                style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ),
        if (_error != null)
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(_error!,
                style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 13)),
          ),
        if (_fileName.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('الملف: $_fileName  •  ${_data.length} صف  •  $valid صالح للاستيراد',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Column(
              children: [
                for (var i = 0; i < _importFields.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  InkWell(
                    onTap: _uploading ? null : () => _chooseHeader(_importFields[i]),
                    child: Padding(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      child: Row(children: [
                        Expanded(
                          child: Text(
                              '${_importFields[i].label}${_importFields[i].required ? ' *' : ''}',
                              style: const TextStyle(
                                  fontSize: 13.5, fontWeight: FontWeight.w700)),
                        ),
                        Text(
                            _map[_importFields[i].key] == null
                                ? (_importFields[i].required ? 'غير محدد' : 'بدون')
                                : _headers[_map[_importFields[i].key]!],
                            style: TextStyle(
                                fontSize: 12.5,
                                color: _map[_importFields[i].key] == null
                                    ? (_importFields[i].required
                                        ? const Color(0xFFB91C1C)
                                        : const Color(0xFF9CA3AF))
                                    : const Color(0xFF15803D),
                                fontWeight: FontWeight.w700)),
                        const SizedBox(width: 6),
                        const Icon(Icons.chevron_left,
                            size: 18, color: Color(0xFF9CA3AF)),
                      ]),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text('معاينة أول 3 صفوف',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          for (final r in _data.take(3))
            Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFF7F7F8),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                  '${_cell(r, 'item_no')}  |  ${_cell(r, 'name')}  |  ${_cell(r, 'barcode')}',
                  style: const TextStyle(fontSize: 11.5, color: Color(0xFF5B6572))),
            ),
          const SizedBox(height: 14),
          if (_uploading) ...[
            LinearProgressIndicator(value: valid == 0 ? null : _done / valid),
            const SizedBox(height: 6),
            Center(child: Text('جارٍ الرفع $_done من $valid ...')),
          ] else
            Center(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: brandDark,
                  foregroundColor: brandGold,
                  minimumSize: const Size(200, 46),
                  shape:
                      RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: ready ? _upload : null,
                icon: const Icon(Icons.cloud_upload_outlined),
                label: Text('رفع وتحديث ($valid صنف)',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
        ],
        if (_result != null)
          Container(
            margin: const EdgeInsets.only(top: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF0FDF4),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF86EFAC)),
            ),
            child: Text('تم الاستيراد بنجاح\n$_result',
                style: const TextStyle(
                    fontSize: 13.5, height: 1.6, fontWeight: FontWeight.w700)),
          ),
        const SizedBox(height: 40),
      ],
    );
  }
}
