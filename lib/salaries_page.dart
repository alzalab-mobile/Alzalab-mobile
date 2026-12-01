import 'package:flutter/material.dart';

import 'main.dart';
import 'ops_actions.dart' show toastOf;
import 'utils.dart';

class SalariesPage extends StatefulWidget {
  final bool embedded;
  const SalariesPage({super.key, this.embedded = false});
  @override
  State<SalariesPage> createState() => _SalariesPageState();
}

class _SalariesPageState extends State<SalariesPage> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month, 1);
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final r = await supabase.rpc('salary_list', params: {
      'p_month': '${_month.year}-${_month.month.toString().padLeft(2, '0')}-01',
    });
    return [for (final e in (r as List)) Map<String, dynamic>.from(e as Map)];
  }

  void _reload() => setState(() => _future = _load());

  void _shift(int d) {
    _month = DateTime(_month.year, _month.month + d, 1);
    _reload();
  }

  Future<void> _edit(Map<String, dynamic> e) async {
    final c = TextEditingController(
        text: e['s_salary'] == null ? '' : '${toNum(e['s_salary'])}');
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('راتب ${e['s_name']}'),
          content: TextField(
            controller: c,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'الراتب الإجمالي (ر.ي)'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, c.text.trim()),
                child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (v == null || v.isEmpty) return;
    final n = num.tryParse(v.replaceAll(',', ''));
    if (n == null || n < 0) {
      if (mounted) toastOf(context, 'مبلغ غير صالح');
      return;
    }
    try {
      await supabase.rpc('salary_set', params: {
        'p_emp': e['s_id'],
        'p_month':
            '${_month.year}-${_month.month.toString().padLeft(2, '0')}-01',
        'p_amount': n,
      });
      if (mounted) toastOf(context, 'تم حفظ الراتب');
      _reload();
    } catch (err) {
      if (mounted) toastOf(context, arabicError(err));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: widget.embedded ? null : AppBar(title: const Text('الرواتب')),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => _shift(-1)),
              Text(
                  '${_month.year}-${_month.month.toString().padLeft(2, '0')}',
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.bold)),
              IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => _shift(1)),
            ]),
          ),
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return Center(child: Text(arabicError(snap.error!)));
                }
                final list = snap.data!;
                if (list.isEmpty) {
                  return const Center(child: Text('لا يوجد موظفون'));
                }
                return RefreshIndicator(
                  onRefresh: () async => _reload(),
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 40),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) => _tile(list[i]),
                  ),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }

  Widget _tile(Map<String, dynamic> e) {
    final has = e['s_salary'] != null;
    final inherited = has && e['s_set'] != true;
    final avail = toNum(e['s_avail']);
    return Card(
      child: ListTile(
        onTap: () => _edit(e),
        title: Text('${e['s_name']}',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: !has
            ? const Text('لم يُدخل راتب بعد')
            : Text(
                'سحب/خصم: ${formatAmount(toNum(e['s_debit']))}'
                '${toNum(e['s_carry']) > 0 ? ' • مرحَّل: ${formatAmount(toNum(e['s_carry']))}' : ''}'
                '${inherited ? '\n(راتب الشهر السابق)' : ''}'),
        trailing: !has
            ? const Icon(Icons.edit_outlined)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${formatAmount(toNum(e['s_salary']))} ر.ي',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('متاح ${formatAmount(avail)}',
                      style: TextStyle(
                          fontSize: 12,
                          color: avail <= 0
                              ? Colors.red.shade400
                              : Colors.green.shade600)),
                ],
              ),
      ),
    );
  }
}
