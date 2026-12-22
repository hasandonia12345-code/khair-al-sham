# خطة تنفيذ المرحلة 3 — النواقص وجرد الموجود + الإضافة السريعة أثناء البيع

- **التاريخ:** 2026-12-22
- **الهدف:** تنفيذ المرحلة 3 مع معالجة ملاحظات التجربة الفعلية (منع البيع النقدي بأقل من الإجمالي + تحويل Service Worker إلى Network-First) وإضافة قاعدة «أضف أثناء البيع».

## المهام
1. **إصلاح التحقق من المبلغ المدفوع في المبيعات (`src/domain/sales.js`, `src/ui/salesView.js`):**
   - حساب `shortfallSyp` في `calculateCartTotals`.
   - رفض `createSaleRecord` عند إدخال مبلغ مدفوع أقل من الإجمالي.
   - عرض النقص بوضوح باللون الأحمر في شاشة البيع.
2. **منطق النواقص والجرد (`src/domain/shortages.js`) + اختبارات TDD:**
   - النواقص التلقائية (`minStock > 0 && quantity <= minStock`).
   - النواقص اليدوية (`createManualShortage`, `toggleShortageStatus`).
   - حساب فروقات الجرد واعتماد الكمية الجديدة (`calculateStocktakeDiff`, `applyStocktakeAdjustment`).
3. **ترقية التخزين المحلي إلى v3 (`src/storage/db.js`):**
   - إضافة مخزن `shortages` ودوال `listShortages`, `saveShortage`, `deleteShortage`.
4. **واجهة النواقص والجرد (`src/ui/shortagesView.js`) وربطها في `src/app.js`:**
   - تبويب **النواقص** (تلقائية + يدوية).
   - تبويب **جرد سريع** (بحث أو مسح بالكاميرا/قارئ الباركود ← إدخال الموجود الفعلي ← عرض الفرق ← اعتماد).
5. **الإضافة السريعة أثناء البيع (`src/ui/salesView.js`):**
   - عند مسح باركود غير موجود، تظهر بطاقة إضافة سريعة (الباركود جاهز + الاسم + السعر `$`/`ل.س`) تحفظ المادة وتضيفها للسلة فوراً.
6. **تحديث Service Worker (`sw.js`):**
   - تحويل الاستراتيجية إلى **Network-First with Offline Fallback** ورفع الكاش إلى `khair-al-sham-v8`.
7. **التحقق وبناء ملف التحديث (`apply_phase3.js`):**
   - تشغيل `npm test` و`node --check` واختبار السكربت على نسخة نظيفة في `/tmp`.
