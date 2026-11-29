#!/usr/bin/env bash
# رفع المشروع إلى مستودع GitHub وتشغيل البناء التلقائي (GitHub Actions).
#
# الاستخدام:
#   ./scripts/push_github.sh <اسم الحساب> [اسم المستودع] [الفرع]
#
# مثال:
#   ./scripts/push_github.sh CTO-DRS fatoora main
#
# المتطلبات:
#   1) أن يكون المستودع موجوداً مسبقاً على GitHub (فارغاً أو مهيأ).
#   2) أن يكون تسجيل الدخول متاحاً إما عبر GitHub CLI:
#        gh auth login
#      أو عبر مفاتيح SSH / مخزن اعتمادات git.
set -euo pipefail

OWNER="${1:?أدخل اسم الحساب: ./scripts/push_github.sh <owner> [repo] [branch]}"
REPO="${2:-fatoora}"
BRANCH="${3:-main}"

git remote remove origin 2>/dev/null || true
git remote add origin "https://github.com/${OWNER}/${REPO}.git"

echo ">> رفع الفرع ${BRANCH} إلى ${OWNER}/${REPO} ..."
git push -u origin "${BRANCH}"

echo ">> رفع الوسوم (تحفّز إصدار Release مع الـ APK) ..."
git push origin --tags

echo ""
echo "تم الرفع بنجاح ✓"
echo "تابع بناء الـ APK من: https://github.com/${OWNER}/${REPO}/actions"
echo "وبعد اكتمال البناء ستجد الملف باسم fatoora-app-release-apk في Artifacts،"
echo "وأثناء الوسوم (مثل v1.1.0) يُرفق تلقائياً في تبويب Releases."
