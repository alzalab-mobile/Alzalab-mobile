# شغّل هذا السكربت داخل مجلد مشروع Flutter الرئيسي (الذي يحتوي على pubspec.yaml و lib/)
$ErrorActionPreference = "Stop"
if (!(Test-Path "lib")) { throw "لم يتم العثور على مجلد lib. ضع المجلد داخل جذر مشروع Flutter وشغله من هناك." }

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Copy-Item -Path (Join-Path $here "lib\*.dart") -Destination "lib\" -Force

if (!(Test-Path "supabase\functions\send-push")) {
    New-Item -ItemType Directory -Path "supabase\functions\send-push" -Force | Out-Null
}
Copy-Item -Path (Join-Path $here "supabase\functions\send-push\index.ts") -Destination "supabase\functions\send-push\index.ts" -Force

Write-Host "تم نسخ جميع ملفات Dart و send-push بنجاح!" -ForegroundColor Green
Write-Host "الخطوة التالية:" -ForegroundColor Yellow
Write-Host "1) نفّذ: supabase functions deploy send-push --project-ref eoxucwoohwwkiqvtgqqq"
Write-Host "2) نفّذ ملف sql\part51_push_sync_prefs.sql في Supabase SQL Editor"
Write-Host "3) ابنِ التطبيق: flutter pub get && flutter run"
