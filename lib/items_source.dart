import 'package:flutter/material.dart';

import 'app_state.dart' show can;
import 'brand.dart';
import 'main.dart';
import 'utils.dart';

/// تغيير القاعدة يُبلِّغ الشاشات المفتوحة.
final ValueNotifier<int> itemsSrcTick = ValueNotifier<int>(0);

class ItemsSrcInfo {
  final int active;
  final List<Map<String, dynamic>> sources;
  ItemsSrcInfo(this.active, this.sources);
  /// آخر تحديث للقاعدة النشطة (أو null)
  DateTime? updatedOf(int src) {
    for (final s in sources) {
      if (toNum(s['s_src']).toInt() == src && s['s_updated'] != null) {
        return DateTime.tryParse('${s['s_updated']}')?.toLocal();
      }
    }
    return null;
  }

  String get name {
    for (final s in sources) {
      if (toNum(s['s_src']).toInt() == active) return '${s['s_name']}';
    }
    return active == 2 ? 'ديو ماس' : 'يمن سوفت';
  }
}

Future<ItemsSrcInfo> loadItemsSrc() async {
  final r = await supabase.rpc('items_src_info');
  final list = [for (final e in (r as List)) Map<String, dynamic>.from(e as Map)];
  var active = 1;
  for (final s in list) {
    if (s['s_active'] == true) active = toNum(s['s_src']).toInt();
  }
  return ItemsSrcInfo(active, list);
}

/// شارة صغيرة تُظهر قاعدة الأصناف الحالية.
class SourceChip extends StatefulWidget {
  final bool dark; // على خلفية داكنة (شريط التطبيق)
  const SourceChip({super.key, this.dark = false});
  @override
  State<SourceChip> createState() => _SourceChipState();
}

class _SourceChipState extends State<SourceChip> {
  ItemsSrcInfo? _info;

  @override
  void initState() {
    super.initState();
    itemsSrcTick.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    itemsSrcTick.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final i = await loadItemsSrc();
      if (mounted) setState(() => _info = i);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final i = _info;
    if (i == null) return const SizedBox.shrink();
    final fg = widget.dark ? brandGold : brandDark;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: widget.dark ? const Color(0x33FFFFFF) : const Color(0xFFFFF8E1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: brandGold),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.storage_outlined, size: 14, color: fg),
          const SizedBox(width: 4),
          Text(i.name,
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w900, color: fg)),
        ]),
        if (i.updatedOf(i.active) != null)
          Text('آخر تحديث ${formatDateOnly(i.updatedOf(i.active)!)}',
              style: TextStyle(
                  fontSize: 9.5, color: fg.withOpacity(0.75), height: 1.1)),
      ]),
    );
  }
}

/// بطاقة في «بيانات النظام»: اختيار القاعدة وتعديل اسمها.
class SourceTile extends StatefulWidget {
  const SourceTile({super.key});
  @override
  State<SourceTile> createState() => _SourceTileState();
}

class _SourceTileState extends State<SourceTile> {
  ItemsSrcInfo? _info;
  Object? _err;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final i = await loadItemsSrc();
      if (mounted) setState(() {
        _info = i;
        _err = null;
      });
    } catch (e) {
      if (mounted) setState(() => _err = e);
    }
  }

  Future<void> _choose(int src) async {
    if (_busy || _info?.active == src) return;
    setState(() => _busy = true);
    try {
      await supabase.rpc('items_src_set', params: {'p_src': src});
      itemsSrcTick.value++;
      await _load();
    } catch (e) {
      if (mounted) toast(context, arabicError(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _rename(Map<String, dynamic> s) async {
    final c = TextEditingController(text: '${s['s_name']}');
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('اسم القاعدة'),
          content: TextField(controller: c, autofocus: true),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, c.text.trim()),
                child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (v == null || v.isEmpty) return;
    try {
      await supabase.rpc('items_src_rename',
          params: {'p_src': toNum(s['s_src']).toInt(), 'p_name': v});
      itemsSrcTick.value++;
      await _load();
    } catch (e) {
      if (mounted) toast(context, arabicError(e));
    }
  }

  void toast(BuildContext c, String t) =>
      ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(t)));

  @override
  Widget build(BuildContext context) {
    final i = _info;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: brandGold, width: 1.4),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.swap_horiz, color: brandGoldDark),
          const SizedBox(width: 8),
          const Expanded(
            child: Text('قاعدة الأصناف الحالية',
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w900, color: brandDark)),
          ),
          if (_busy)
            const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
        const SizedBox(height: 4),
        const Text('تتأثر بها المشتريات والمرتجعات واستيراد الأصناف',
            style: TextStyle(fontSize: 12, color: Color(0xFF8A93A0))),
        const SizedBox(height: 10),
        if (i == null)
          Text(_err == null ? 'جارٍ التحميل...' : arabicError(_err!),
              style: const TextStyle(color: Color(0xFF8A93A0)))
        else
          Row(children: [
            for (final s in i.sources) ...[
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _choose(toNum(s['s_src']).toInt()),
                  onLongPress: can('sysdata_rename') ? () => _rename(s) : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: s['s_active'] == true ? brandDark : const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(children: [
                      Text('${s['s_name']}',
                          style: TextStyle(
                              fontWeight: FontWeight.w900,
                              color: s['s_active'] == true ? brandGold : brandDark)),
                      const SizedBox(height: 2),
                      Text('${toNum(s['s_count']).toInt()} صنف',
                          style: TextStyle(
                              fontSize: 11.5,
                              color: s['s_active'] == true
                                  ? Colors.white70
                                  : const Color(0xFF6B7280))),
                      if (s['s_updated'] != null)
                        Text(
                            'آخر تحديث ${formatDateOnly(DateTime.parse('${s['s_updated']}').toLocal())}',
                            style: TextStyle(
                                fontSize: 10.5,
                                color: s['s_active'] == true
                                    ? Colors.white60
                                    : const Color(0xFF8A93A0))),
                    ]),
                  ),
                ),
              ),
              if (s != i.sources.last) const SizedBox(width: 10),
            ],
          ]),
        const SizedBox(height: 6),
        if (can('sysdata_rename')) const Text('اضغط مطولًا على اسم القاعدة لتعديله',
            style: TextStyle(fontSize: 11, color: Color(0xFF9CA3AF))),
      ]),
    );
  }
}
