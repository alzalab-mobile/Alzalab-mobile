import 'package:flutter/material.dart';

import 'brand.dart';

/// تبويبات فرعية على شكل أزرار داخل بطاقة بيضاء (المحدد أسود بنص ذهبي)
class BrandSegmentedTabs extends StatefulWidget {
  final List<String> labels;
  final List<IconData> icons;
  final List<Widget> views;
  final int initialIndex;
  final List<int>? badges; // فقاعة عدد فوق عنوان كل تبويب
  final List<Color>? badgeColors;
  const BrandSegmentedTabs({
    super.key,
    this.initialIndex = 0,
    this.badges,
    this.badgeColors,
    required this.labels,
    required this.icons,
    required this.views,
  });

  @override
  State<BrandSegmentedTabs> createState() => _BrandSegmentedTabsState();
}

class _BrandSegmentedTabsState extends State<BrandSegmentedTabs>
    with SingleTickerProviderStateMixin {
  late final TabController _c =
      TabController(
          length: widget.views.length,
          vsync: this,
          initialIndex: widget.initialIndex);

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (!mounted) return;
      setState(() {});
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sel = _c.index;
    return Column(
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFF1F2F4)),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x0D121619), blurRadius: 14, offset: Offset(0, 3)),
            ],
          ),
          child: Row(
            children: [
              for (var i = 0; i < widget.labels.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _c.animateTo(i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: i == sel ? brandDark : Colors.transparent,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(widget.icons[i],
                              size: 17,
                              color: i == sel
                                  ? brandGold
                                  : const Color(0xFF4B5563)),
                          const SizedBox(width: 5),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(widget.labels[i],
                                  maxLines: 1,
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: i == sel
                                          ? FontWeight.w800
                                          : FontWeight.w700,
                                      color: i == sel
                                          ? brandGold
                                          : const Color(0xFF4B5563))),
                            ),
                          ),
                          if (widget.badges != null &&
                              i < widget.badges!.length &&
                              widget.badges![i] > 0) ...[
                            const SizedBox(width: 6),
                            Container(
                              constraints: const BoxConstraints(
                                  minWidth: 20, minHeight: 20),
                              padding: const EdgeInsets.symmetric(horizontal: 5),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: (widget.badgeColors != null &&
                                        i < widget.badgeColors!.length)
                                    ? widget.badgeColors![i]
                                    : const Color(0xFFDC2626),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text('${widget.badges![i]}',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w900)),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(child: TabBarView(controller: _c, children: widget.views)),
      ],
    );
  }
}
