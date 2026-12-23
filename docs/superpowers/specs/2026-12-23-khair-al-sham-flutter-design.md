# تصميم تطبيق «خير الشام» بنسخة Flutter (أندرويد أصلي)

- **التاريخ:** 2026-12-23
- **الموقع في المستودع:** `flutter_app/` داخل مستودع `khair-al-sham` الحالي (مع إبقاء نسخة الويب PWA في الجذر كما هي دون أي تعديل)
- **البناء والاختبار التلقائي:** `.github/workflows/build-flutter-apk.yml` (تشغيل `flutter analyze` و`flutter test` وبناء ملف `app-release.apk` جاهز للتثبيت عند كل `git push` على `flutter_app/**` أو تشغيل يدوي `workflow_dispatch`)

---

## 1. الهدف والنطاق (Goals & Non-Goals)

### الأهداف (v1)
1. تطبيق أندرويد أصلي (**APK**) يعمل **100% بدون إنترنت من أول ثانية** بعد التثبيت، مع قاعدة بيانات **SQLite** محلية (`sqflite`).
2. تطابق وظيفي كامل مع نسخة الويب المستقرة حالياً:
   - **البيع السريع (POS):** بحث فوري بالباركود أو الاسم (مع التطبيع الصوتي العربي مثل `متة`/`متي`)، ماسح باركود سريع بالكاميرا (`mobile_scanner`) + دعم ماسح الباركود الخارجي، إدخال صوتي عربي (`speech_to_text`) مع التوجيه الذكي (باركود مقابل اسم+سعر)، أزرار الأكثر مبيعاً، سلة مدمجة، أزرار الفئات النقدية السريعة، دفع نقدي أو آجل/جزئي مع منع العجز النقدي، إضافة مادة فورية أثناء البيع، صوت/اهتزاز كاشير أوفلاين قابل للكتم، وفواتير اليوم القابلة للتوسيع.
   - **إدارة الورديات بدون كلمات مرور:** زر الوردية في الشريط العلوي (`الوردية: <الاسم> ▾`) يفتح نافذة منبثقة لملخص مبيعات الوردية وإغلاقها أو فتح وردية لعامل آخر.
   - **المواد والتسعير:** شريط سعر الصرف القابل للطي (سعر الأساس بالدولار `priceUsd`، العرض بالليرة السورية `ل.س` فقط بدون كسور، تكلفة الشراء اختيارية بالليرة `costPrice`)، فلترة حسب التصنيف، إضافة/تعديل/حذف مع تأكيد عربي مخصص.
   - **النواقص والجرد السريع:** شارة عدد النواقص الحية على شريط التنقل السفلي، جرد سريع للمواد، وإدارة قائمة النواقص.
   - **دفتر الديون:** قائمة الزبائن بأرصدتهم، كشف حساب تفصيلي، تسجيل دين جديد أو دفعة سداد، والربط المباشر مع البيع الآجل والجزئي.
   - **البيانات والتقارير:** تبويب التقارير (مبيعات اليوم/الأسبوع/الشهر/الكل، الربح التقديري مع نسبة تغطية التكلفة، أفضل 10 مواد، ملخص العمال)، استيراد المواد من **Excel (`.xlsx`)** و**CSV**، والنسخ الاحتياطي والاستعادة بصيغة **JSON** المتوافقة 100% مع نسخة الويب (`app: "khair-al-sham"`, `schemaVersion: 4`).
   - **الهوية البصرية:** واجهة عربية كاملة (`Directionality.rtl`)، وضع نهاري أخضر زمردي هادئ (`#146C43`) ووضع ليلي **رمادي فحمي محايد** (`#0F1117` / `#171A21` / `#20242E` — بدون خلفيات خضراء داكنة).

### خارج نطاق v1 (تؤجل لـ v1.1 بعد استقرار الـ APK)
- الطباعة عبر الطابعات الحرارية البلوتوث.
- المزامنة السحابية بين الأجهزة (Firebase/Supabase).
- النشر على متجر Google Play (نبدأ بملف APK مباشر للتثبيت على هواتف المحل).
- تعدد الصلاحيات أو كلمات المرور (مرفوضة بطلب المستخدم).

---

## 2. النهج التقني المعتمد (Approaches & Trade-offs)

| النهج | الوصف | المقايضة | القرار |
|---|---|---|---|
| **1) `sqflite` + `Provider` (بدون توليد كود)** | قاعدة بيانات SQLite مباشرة + `sqflite_common_ffi` للاختبارات + `ChangeNotifier`/`Provider` للواجهة | كتابة SQL و`toMap/fromMap` يدوياً لـ 7 جداول فقط | **معتمد** — صفر `build_runner`، بناء سريع ومستقر في GitHub Actions، سهل القراءة والتعديل |
| **2) `Drift` + `Riverpod` (`build_runner`)** | توليد كود تلقائي للـ SQL وإدارة الحالة | يبطئ البناء ويزيد تعقيد الإصدارات في CI دون فائدة حقيقية لـ 7 جداول | مستبعد |

---

## 3. بنية المجلدات (`flutter_app/`)

```text
flutter_app/
├── pubspec.yaml
├── analysis_options.yaml
├── android/                        # تهيئة أندرويد (Gradle, AndroidManifest بصلاحيات CAMERA و RECORD_AUDIO)
├── lib/
│   ├── main.dart                   # تهيئة SQLite + Theme + RTL + AppShell
│   ├── theme/
│   │   └── app_theme.dart          # الوضع النهاري + الوضع الليلي الفحمي المحايد
│   ├── models/                     # نماذج البيانات (Product, Shift, Sale, SaleItem, Shortage, Customer, DebtEntry, AppSettings)
│   ├── domain/                     # منطق عمل نقي (قابل للاختبار 100% بـ flutter test)
│   │   ├── pricing.dart            # USD -> SYP، تنسيق الأرقام والليرة
│   │   ├── arabic_search.dart      # التطبيع الصوتي العربي (متة/متي) + كشف الباركود vs الاسم
│   │   ├── sales_logic.dart        # حساب السلة، التحقق من العجز النقدي، الدفع الجزئي
│   │   ├── reports_logic.dart      # تقارير اليوم/الأسبوع/الشهر/الكل، الربح التقديري، أفضل 10 مواد
│   │   ├── backup_codec.dart       # بناء وقراءة JSON المتوافق 100% مع نسخة الويب (schemaVersion: 4)
│   │   └── import_parser.dart      # استيراد Excel (.xlsx) و CSV
│   ├── data/
│   │   ├── app_database.dart       # SQLite (7 جداول مطابقة لـ IndexedDB v4) + واجهة AppStore
│   │   └── app_state.dart          # ChangeNotifier مركزي للتطبيق
│   ├── services/
│   │   ├── voice_service.dart      # تغليف speech_to_text بالعربية
│   │   └── feedback_service.dart   # صوت/اهتزاز الكاشير أوفلاين (قابل للكتم)
│   └── ui/
│       ├── app_shell.dart          # الشريط العلوي (الوردية المنبثقة + الوضع الليلي + شريط سعر الصرف) + 5 تبويبات سفلية
│       ├── widgets/                # مودال التأكيد العربي، شاشة مسح الباركود بالكاميرا، بطاقات KPI
│       └── screens/
│           ├── sales_screen.dart
│           ├── products_screen.dart
│           ├── shortages_screen.dart
│           ├── debts_screen.dart
│           └── data_reports_screen.dart
└── test/                           # اختبارات شاملة: domain + sqflite_common_ffi + widget smoke test
```

---

## 4. مخطط قاعدة البيانات SQLite (تطابق 100% مع نسخة الويب)

- `settings` (`key TEXT PRIMARY KEY`, `currency TEXT`, `exchange_rate REAL`)
- `products` (`id TEXT PRIMARY KEY`, `barcode TEXT`, `name TEXT`, `category TEXT`, `price_usd REAL`, `cost_price INTEGER`, `quantity INTEGER`, `min_quantity INTEGER`, `updated_at TEXT`)
- `shifts` (`id TEXT PRIMARY KEY`, `worker_name TEXT`, `opened_at TEXT`, `closed_at TEXT`, `status TEXT`)
- `sales` (`id TEXT PRIMARY KEY`, `shift_id TEXT`, `worker_name TEXT`, `created_at TEXT`, `payment_type TEXT`, `customer_id TEXT`, `customer_name TEXT`, `total_syp INTEGER`, `paid_syp INTEGER`, `remaining_syp INTEGER`, `items_json TEXT`)
- `shortages` (`id TEXT PRIMARY KEY`, `product_id TEXT`, `name TEXT`, `barcode TEXT`, `note TEXT`, `created_at TEXT`)
- `customers` (`id TEXT PRIMARY KEY`, `name TEXT`, `phone TEXT`, `notes TEXT`, `created_at TEXT`)
- `debt_entries` (`id TEXT PRIMARY KEY`, `customer_id TEXT`, `type TEXT`, `amount_syp INTEGER`, `note TEXT`, `sale_id TEXT`, `created_at TEXT`)

---

## 5. مسار البناء التلقائي في GitHub Actions (`.github/workflows/build-flutter-apk.yml`)

- يعمل على `ubuntu-latest` باستخدام `subosito/flutter-action@v2` (نسخة Flutter Stable) وJava 17.
- الخطوات التلقائية:
  1. `flutter pub get`
  2. `flutter analyze`
  3. `flutter test` (تشمل اختبارات المنطق + قاعدة بيانات SQLite الفعلية عبر `sqflite_common_ffi`)
  4. `flutter build apk --release` (مع توقيع debug/release مؤقت آمن للعمل الفوري على أندرويد دون تعقيد مفاتيح خارجية)
  5. رفع ملف `khair-al-sham-android.apk` في **GitHub Actions Artifacts** لتنزيله مباشرة على الهاتف.

---

## 6. قرارات تقنية مُقترحة (تستطيع تعديلها قبل البدء)
1. **معرف الحزمة (Package ID):** `com.khairalsham.pos` واسم التطبيق الظاهر على الهاتف: **خير الشام**.
2. **التقسيم إلى مراحل قابلة للتسليم والاختبار:**
   - **المرحلة 1 (النواة + CI + APK أولي قابل للتثبيت):** هيكل `flutter_app/` + `android/` + قاعدة بيانات SQLite + طبقة Domain (التسعير، التطبيع الصوتي، البيع، الديون، التقارير، JSON/Excel) + اختبارات كاملة + شاشة البداية/الهيكل + `GitHub Actions` لإنتاج أول APK ناجح على هاتفك.
   - **المرحلة 2:** شاشة **المواد** + شاشة **البيع السريع (POS)** + مسح الكاميرا + الإدخال الصوتي العربي + الوردية المنبثقة.
   - **المرحلة 3:** شاشة **النواقص** + شاشة **الديون** + شاشة **البيانات والتقارير** (استيراد Excel/CSV والنسخ الاحتياطي JSON المتوافق مع الويب) + الوضع الليلي الفحمي المحايد.
