import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'update_service.dart';

import 'logo_data.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('عن التطبيق')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Center(
            child: Image.memory(
              base64Decode(logoBase64),
              width: 120,
              height: 120,
              gaplessPlayback: true,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'نظام إدارة مؤسسة الزلب موبايل',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          FutureBuilder<PackageInfo>(
            future: PackageInfo.fromPlatform(),
            builder: (c, s) => Text(
              s.hasData
                  ? 'الإصدار ${s.data!.version} (${UpdateService.cleanBuild(s.data!.buildNumber)})'
                  : '',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF5B6572)),
            ),
          ),
          const SizedBox(height: 24),
          const Card(
            elevation: 0,
            child: Column(
              children: [
                ListTile(
                  leading: Icon(Icons.code),
                  title: Text('المطوّر'),
                  trailing: Text('علي الزلب'),
                ),
                Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.payments_outlined),
                  title: Text('العملة'),
                  trailing: Text('الريال اليمني (ر.ي)'),
                ),
                Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.cloud_outlined),
                  title: Text('التخزين'),
                  trailing: Text('سحابي (Supabase)'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            'جميع الحقوق محفوظة © مؤسسة الزلب موبايل',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Color(0xFF5B6572)),
          ),
        ],
      ),
    );
  }
}
