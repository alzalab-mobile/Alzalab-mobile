import 'package:flutter/material.dart';

/// حقل نص يقترح بيانات سبق إدخالها أثناء الكتابة (قابل لإعادة الاستخدام في أي شاشة إدخال).
/// [loader] يعيد قائمة بيانات سابقة (يُسمح بالتكرار: الأكثر تكراراً يظهر أولاً).
/// يُخزَّن الناتج مؤقتاً حسب [cacheKey] ليُجلب مرة واحدة لكل جلسة.
class SuggestTextField extends StatefulWidget {
  final TextEditingController controller;
  final String labelText;
  final int maxLines;
  final String cacheKey;
  final Future<List<String>> Function() loader;
  final int maxSuggestions;
  const SuggestTextField({
    super.key,
    required this.controller,
    required this.cacheKey,
    required this.loader,
    this.labelText = 'البيان',
    this.maxLines = 2,
    this.maxSuggestions = 5,
  });

  static final Map<String, List<String>> _cache = {};

  /// يمسح الذاكرة المؤقتة (بعد إضافة بيان جديد مثلاً)
  static void invalidate([String? key]) {
    if (key == null) {
      _cache.clear();
    } else {
      _cache.remove(key);
    }
  }

  @override
  State<SuggestTextField> createState() => _SuggestTextFieldState();
}

class _SuggestTextFieldState extends State<SuggestTextField> {
  List<String> _ranked = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var raw = SuggestTextField._cache[widget.cacheKey];
    if (raw == null) {
      try {
        raw = await widget.loader();
        SuggestTextField._cache[widget.cacheKey] = raw;
      } catch (_) {
        raw = const [];
      }
    }
    final count = <String, int>{};
    for (final s in raw) {
      final t = s.trim();
      if (t.isNotEmpty) count[t] = (count[t] ?? 0) + 1;
    }
    final list = count.keys.toList()
      ..sort((a, b) => count[b]!.compareTo(count[a]!));
    if (mounted) setState(() => _ranked = list);
  }

  List<String> _matches(String q) {
    final t = q.trim();
    if (t.isEmpty) return const [];
    final out = <String>[];
    for (final s in _ranked) {
      if (s == t) continue;
      if (s.contains(t)) out.add(s);
      if (out.length >= widget.maxSuggestions) break;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: widget.controller,
          maxLines: widget.maxLines,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
              labelText: widget.labelText, border: const OutlineInputBorder()),
        ),
        Builder(builder: (_) {
          final m = _matches(widget.controller.text);
          if (m.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 6, runSpacing: 4, children: [
              for (final s in m)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.history, size: 14),
                  label: Text(s,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12)),
                  onPressed: () {
                    widget.controller.text = s;
                    widget.controller.selection =
                        TextSelection.collapsed(offset: s.length);
                    setState(() {});
                  },
                ),
            ]),
          );
        }),
      ],
    );
  }
}
