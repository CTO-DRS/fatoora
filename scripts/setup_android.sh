#!/usr/bin/env bash
# إعداد المشروع بعد الاستنساخ: توليد/تحديث مجلد أندرويد وضبط الاسم والأيقونة.
# يُنفَّذ مرة واحدة: bash scripts/setup_android.sh
set -e

flutter create . --platforms android --org com.fatoora --project-name fatoora

MANIFEST="android/app/src/main/AndroidManifest.xml"
if [ -f "$MANIFEST" ]; then
  sed -i.bak 's/android:label="[^"]*"/android:label="فاتورة"/' "$MANIFEST"
  rm -f "$MANIFEST.bak"
fi

flutter pub get
dart run flutter_launcher_icons

echo ""
echo "تم! يمكنك الآن تشغيل التطبيق بـ: flutter run"
