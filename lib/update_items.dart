// أداة تحديث الأصناف (الكمية والتكلفة) من ملف CSV الخارج من النظام المحاسبي.
// لا تحتاج أي حزم: dart run update_items.dart
import 'dart:convert';
import 'dart:io';

const emailDomain = 'users.example.com';

String normalizePhone(String input) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  var s = input;
  for (var i = 0; i < arabic.length; i++) {
    s = s.replaceAll(arabic[i], '$i');
  }
  var d = s.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('00967')) {
    d = d.substring(5);
  } else if (d.startsWith('967') && d.length > 9) {
    d = d.substring(3);
  }
  if (d.startsWith('0')) d = d.substring(1);
  return d;
}

String hn(String s) {
  var t = s.toLowerCase();
  t = t.replaceAll(RegExp('[ً-ٰٟـ]'), '');
  t = t.replaceAll(RegExp('[أإآ]'), 'ا').replaceAll('ى', 'ي').replaceAll('ة', 'ه');
  return t.replaceAll(RegExp(r'[_\-\s]+'), ' ').trim();
}

List<List<String>> parseCsv(String text) {
  if (text.startsWith('\uFEFF')) text = text.substring(1);
  final first =
      text.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  var delim = ',';
  var best = -1;
  for (final d in [',', ';', '\t']) {
    final n = d.allMatches(first).length;
    if (n > best) {
      best = n;
      delim = d;
    }
  }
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

bool isItemNo(String h) {
  final x = hn(h);
  return (x.contains('رقم') || x.contains('كود') || x.contains('رمز')) &&
      (x.contains('صنف') || x.contains('ماده')) &&
      !x.contains('اسم');
}

bool isName(String h) {
  final x = hn(h);
  return x.contains('اسم') && (x.contains('صنف') || x.contains('ماده'));
}

bool isQty(String h) {
  final x = hn(h);
  return x.contains('كميه') || x.contains('رصيد') || x.contains('متوفر') || x.contains('مخزون');
}

bool isCost(String h) {
  final x = hn(h);
  return x.contains('تكلفه') || x.contains('سعر الشراء') || x.contains('توريد');
}

Never fail(String m) {
  stderr.writeln('\nخطأ: $m');
  exit(1);
}

Future<dynamic> post(HttpClient c, String url, Map<String, String> headers,
    Object body) async {
  final req = await c.postUrl(Uri.parse(url));
  headers.forEach(req.headers.set);
  req.headers.contentType = ContentType.json;
  final data = utf8.encode(jsonEncode(body));
  req.contentLength = data.length;
  req.add(data);
  final res = await req.close();
  final txt = await utf8.decoder.bind(res).join();
  if (res.statusCode >= 300) {
    var msg = txt;
    try {
      final j = jsonDecode(txt);
      msg = '${j['message'] ?? j['msg'] ?? j['error_description'] ?? txt}';
    } catch (_) {}
    fail('($url) $msg');
  }
  return txt.isEmpty ? null : jsonDecode(txt);
}

Future<void> main(List<String> args) async {
  final scriptDir = File(Platform.script.toFilePath()).parent.path;
  final cfgFile = File('$scriptDir${Platform.pathSeparator}settings.json');
  if (!cfgFile.existsSync()) fail('ملف settings.json غير موجود بجانب الأداة');
  final cfg = jsonDecode(utf8.decode(cfgFile.readAsBytesSync())) as Map;
  final url = '${cfg['url']}'.replaceAll(RegExp(r'/+$'), '');
  final key = '${cfg['anon_key']}';
  final phone = '${cfg['phone']}';
  final pass = '${cfg['password']}';
  final src = (args.isNotEmpty && args.first == '2') ? 2 : 1;
  // لكل قاعدة مجلد واسم ملف: sources.1 (يمن سوفت) و sources.2 (ديو ماس)
  final sc = (cfg['sources'] is Map && (cfg['sources'] as Map)['$src'] is Map)
      ? (cfg['sources'] as Map)['$src'] as Map
      : cfg;
  final folder = '${sc['folder']}';
  final fileLabel = '${sc['file_name'] ?? 'المصنف1'}';
  final baseName = hn(fileLabel);
  stdout.writeln(src == 2 ? 'القاعدة: ديو ماس' : 'القاعدة: يمن سوفت');
  if (url.contains('PASTE') || key.contains('PASTE') || pass.contains('PASTE')) {
    fail('عبّئ بيانات settings.json أولًا');
  }

  // البحث عن الملف باسمه (بدون الامتداد)، وإلا أحدث ملف csv في المجلد
  final dir = Directory(folder);
  if (!dir.existsSync()) fail('المجلد غير موجود: $folder');
  final files = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.toLowerCase().endsWith('.csv'))
      .toList();
  if (files.isEmpty) fail('لا يوجد ملف CSV في المجلد $folder');
  File? file;
  for (final f in files) {
    final n = f.uri.pathSegments.last;
    final stem = n.contains('.') ? n.substring(0, n.lastIndexOf('.')) : n;
    if (hn(stem) == baseName) file = f;
  }
  if (file == null) {
    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    file = files.first;
    stdout.writeln('لم أجد «$fileLabel»، سأستخدم أحدث ملف: ${file.uri.pathSegments.last}');
  }
  stdout.writeln('الملف: ${file.uri.pathSegments.last}');

  final text = utf8.decode(file.readAsBytesSync(), allowMalformed: true);
  final rows = parseCsv(text).where((r) => r.any((c) => c.trim().isNotEmpty)).toList();

  if (src == 2) {
    // ديو ماس: بلا صف عناوين. A رقم المجموعة، B اسم المجموعة، C الباركود،
    // D اسم الصنف، E رقم الوحدة، F اسم الوحدة، G التكلفة، H الكمية
    // نعتمد وحدة «الحبة» فقط (وإلا أصغر رقم وحدة) لكل صنف: 1.14.1 ، 1.14.2 ...
    final seen = <String, List<String>>{};
    bool isPiece(List<String> r) => r[5].trim().replaceAll('ة', 'ه') == 'حبه';
    num unitOf(List<String> r) => num.tryParse(r[4].trim()) ?? 1e9;
    for (final r in rows) {
      if (r.length < 8) continue;
      final bc = r[2].trim();
      if (!RegExp(r'\d').hasMatch(bc) || r[3].trim().isEmpty) continue;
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
    if (seen.isEmpty) fail('لا توجد صفوف أصناف صالحة (تأكد أن الباركود في العمود C)');
    final outDm = [
      for (final r in seen.values)
        {
          'item_no': r[2].trim(),
          'barcode': r[2].trim(),
          'name': r[3].trim(),
          'group_no': r[0].trim(),
          'group_name': r[1].trim(),
          'qty': r[7].trim(),
          'cost': r[6].trim(),
        }
    ];
    await upload(url, key, phone, pass, outDm, 2);
    return;
  }

  // صف العناوين
  var hdr = -1;
  for (var i = 0; i < rows.length && i < 15; i++) {
    if (rows[i].any(isItemNo) && rows[i].any(isName)) {
      hdr = i;
      break;
    }
  }
  if (hdr < 0) fail('لم أجد صف عناوين فيه (رقم الصنف) و(اسم الصنف)');
  final h = rows[hdr];
  int idx(bool Function(String) f) => h.indexWhere(f);
  final iNo = idx(isItemNo), iName = idx(isName), iQty = idx(isQty), iCost = idx(isCost);
  if (iQty < 0 && iCost < 0) fail('لم أجد عمود الكمية ولا التكلفة');

  String cell(List<String> r, int i) => (i < 0 || i >= r.length) ? '' : r[i].trim();
  final out = <Map<String, String>>[];
  for (final r in rows.sublist(hdr + 1)) {
    final no = cell(r, iNo);
    final name = cell(r, iName);
    if (!RegExp(r'\d').hasMatch(no) || name.isEmpty) continue; // نعتمد صفوف الأصناف فقط
    out.add({'item_no': no, 'name': name, 'qty': cell(r, iQty), 'cost': cell(r, iCost)});
  }
  if (out.isEmpty) fail('لا توجد صفوف أصناف صالحة');
  await upload(url, key, phone, pass, out, 1);
}

Future<void> upload(String url, String key, String phone, String pass,
    List<Map<String, String>> out, int src) async {
  stdout.writeln('صفوف الأصناف: ${out.length}');
  final c = HttpClient();
  stdout.writeln('تسجيل الدخول...');
  final auth = await post(
    c,
    '$url/auth/v1/token?grant_type=password',
    {'apikey': key},
    {'email': '${normalizePhone(phone)}@$emailDomain', 'password': pass},
  );
  final token = auth['access_token'];
  final hdrs = {'apikey': key, 'Authorization': 'Bearer $token'};
  const batch = 400;
  for (var i = 0; i < out.length; i += batch) {
    final end = i + batch > out.length ? out.length : i + batch;
    await post(c, '$url/rest/v1/rpc/items_import_batch', hdrs,
        {'p_rows': out.sublist(i, end), 'p_reset': i == 0});
    stdout.write('\rرُفع $end من ${out.length}');
  }
  stdout.writeln();
  final res = await post(c, '$url/rest/v1/rpc/items_import_apply', hdrs, {'p_src': src});
  stdout.writeln('\nتم التحديث بنجاح:\n$res');
  c.close();
}
