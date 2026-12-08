import 'package:flutter/material.dart';

/// ألوان وتصميم الهوية الجديدة (أسود + ذهبي)
const brandDark = Color(0xFF121619);
const brandCharcoal = Color(0xFF1C2227);
const brandGold = Color(0xFFD4AF37);
const brandGoldDark = Color(0xFF9A7818);
const brandGoldLight = Color(0xFFFBF7E9);
const brandBg = Color(0xFFF4F5F7);

InputDecoration brandDec(IconData icon, {String? hint, Widget? suffix}) {
  OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: c, width: w),
      );
  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(
        color: Color(0xFFB4BBC6), fontSize: 13.5, fontWeight: FontWeight.w500),
    prefixIcon: Icon(icon, color: Colors.grey.shade500, size: 20),
    suffixIcon: suffix,
    filled: true,
    fillColor: const Color(0xFFF8F9FA),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    enabledBorder: b(const Color(0xFFE5E7EB)),
    focusedBorder: b(brandGold, 1.6),
    border: b(const Color(0xFFE5E7EB)),
  );
}

Widget brandLabeled(String label, Widget field) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6, right: 4),
          child: Text(label,
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w800, color: brandDark)),
        ),
        field,
      ],
    );

ButtonStyle brandButton() => FilledButton.styleFrom(
      backgroundColor: brandDark,
      foregroundColor: brandGold,
      minimumSize: const Size.fromHeight(54),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
    );

Widget brandCard(Widget child, {Color border = const Color(0xFFF1F2F4), double w = 1}) =>
    Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: border, width: w),
        boxShadow: const [
          BoxShadow(color: Color(0x0F121619), blurRadius: 20, offset: Offset(0, 4)),
        ],
      ),
      child: child,
    );

InputDecoration brandDecPlain({String? hint, Widget? suffix, bool gold = false}) {
  OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: c, width: w),
      );
  return InputDecoration(
    hintText: hint,
    suffixIcon: suffix,
    filled: true,
    fillColor: gold ? Colors.white : const Color(0xFFF8F9FA),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    enabledBorder: gold ? b(brandGold, 2) : b(const Color(0xFFE5E7EB)),
    focusedBorder: b(brandGold, 2),
    border: b(const Color(0xFFE5E7EB)),
  );
}
