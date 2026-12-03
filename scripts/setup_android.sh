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

# إعادة إضافة ودجت الشاشة الرئيسية إن لم يكن مسجلاً (بند 14).
# flutter create قد يُعادي كتابة AndroidManifest بدون الودجت.
if [ -f "$MANIFEST" ] && ! grep -q "FatooraAppWidgetProvider" "$MANIFEST"; then
  sed -i '/<\/application>/i \
        <!-- ودجت الشاشة الرئيسية لتطبيق فاتورة (بند 14) -->\
        <receiver\
            android:name=".FatooraAppWidgetProvider"\
            android:exported="true"\
            android:label="@string/widget_title">\
            <intent-filter>\
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />\
            </intent-filter>\
            <meta-data\
                android:name="android.appwidget.provider"\
                android:resource="@xml/fatoora_widget_info" />\
        </receiver>' "$MANIFEST"
  echo "تمت إعادة إضافة ودجت الشاشة الرئيسية ✓"
fi

flutter pub get
dart run flutter_launcher_icons

echo ""
echo "تم! يمكنك الآن تشغيل التطبيق بـ: flutter run"
