#!/usr/bin/env bash
set -euo pipefail
if [ ! -d "lib" ]; then
  echo "لم يتم العثور على مجلد lib. شغّل السكربت من جذر مشروع Flutter."
  exit 1
fi
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cp -f "$HERE/lib/"*.dart lib/
mkdir -p supabase/functions/send-push
cp -f "$HERE/supabase/functions/send-push/index.ts" supabase/functions/send-push/index.ts
echo "تم نسخ جميع ملفات Dart و send-push بنجاح!"
echo "1) نفّذ: supabase functions deploy send-push --project-ref eoxucwoohwwkiqvtgqqq"
echo "2) نفّذ ملف sql/part51_push_sync_prefs.sql في Supabase SQL Editor"
echo "3) شغّل التطبيق: flutter pub get && flutter run"
