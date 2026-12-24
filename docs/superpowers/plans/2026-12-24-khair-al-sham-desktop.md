# Khair Al-Sham Windows Desktop POS Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpower-ops` (`references/executing-plans.md` + `references/test-driven-development.md` + `references/verification-before-completion.md`) to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Enable native Windows 10/11 64-bit Desktop builds of `flutter_app/` with supermarket-standard responsive POS UI, global USB HID barcode capture, keyboard shortcuts, JSON product-only merge, and automated GitHub Actions Windows builds (`win-latest` mirror).

**Architecture:** Share 100% of domain logic, models, and SQLite schema (`schemaVersion: 4`) between Android and Windows inside `flutter_app/`. Isolate platform-only features (camera, voice, APK install, FFI SQLite init) behind `PlatformCapabilities`, render responsive desktop layouts at width `>= 900px` (`NavigationRail`, split-screen POS, `DataTable` inventory, 2-column Debts/Shortages/Reports), and automate Windows `.zip` release + Syria-accessible `win-latest` mirror via `.github/workflows/build-flutter-windows.yml`.

**Tech Stack:** Flutter (Dart `>=3.4.0`), `sqflite` + `sqflite_common_ffi`, `provider`, `path_provider`, `file_picker`, `excel`, `package_info_plus`, `open_filex`, GitHub Actions (`windows-latest`).

**Spec:** `docs/superpowers/specs/2026-12-24-khair-al-sham-desktop-design.md`

## Global Constraints

- 100% offline-first, Arabic RTL throughout UI, neutral charcoal Dark Mode (`#0F1117` / `#171A21` / `#20242E`), integer SYP (`ل.س`) prices anchored to USD, optional SYP `costPrice`, no RBAC/passwords.
- Zero regressions on Android APK (`build-flutter-apk.yml`) and Web PWA (`node --test` 53/53 passing).
- All Dart strings must have zero unescaped literal `$` characters; `flutter analyze --no-fatal-infos` and `flutter test --timeout 30s` must pass cleanly.
- Windows target: Windows 10/11 64-bit portable bundle (`khair-al-sham-windows.zip`), database stored in `getApplicationSupportDirectory()` separate from the executable folder.
- Every task follows TDD (write failing test -> verify failure / red -> minimal implementation -> verify pass / green -> commit).

## Review Focus

1. **Duplicate barcode scan when search field is focused:** Scanning a USB barcode while the search input is focused must add the product once (not twice from both `HardwareKeyboard` and `TextField.onSubmitted`), and slow human typing (`> 65ms` between keys) must never trigger the global scanner buffer. -> *Pinned in Task 2.*
2. **Arabic-Indic digits and whitespace in barcodes:** Scanned or imported barcodes containing Arabic-Indic numerals (`٠١٢٣٤٥٦٧٨٩`) or surrounding whitespace must normalize cleanly to ASCII digits before lookup or merge matching. -> *Pinned in Task 2 & Task 3.*
3. **JSON merge safety on live cashier laptop:** Merging products from a phone JSON backup must never modify `sales`, `shifts`, `customers`, `debtEntries`, `shortages`, or `settings`, and must preserve existing laptop `stockQty` by default unless `overwriteStock: true` is explicitly passed. -> *Pinned in Task 3.*
4. **Windows plugin safety on startup and navigation:** Opening the app or any screen on Windows (`PlatformCapabilities.desktop()`) must never invoke `speech_to_text` warm-up or `mobile_scanner`, preventing `MissingPluginException` crashes. -> *Pinned in Task 1 & Task 4.*
5. **Responsive breakpoint transitions without state loss or overflow:** Switching or rendering at `1280x800` (desktop), `960x720` (compact desktop), and `400x800` (mobile) must render without `RenderFlex` overflow errors and keep Android mobile navigation intact below `900px`. -> *Pinned in Task 4 & Task 5.*

---

### Task 1: Platform Capabilities & Windows SQLite Initialization

**Files:**
- Create: `flutter_app/lib/services/platform_capabilities.dart`
- Modify: `flutter_app/pubspec.yaml` (move `sqflite_common_ffi: ^2.3.4` to `dependencies`)
- Modify: `flutter_app/lib/data/app_database.dart` (`AppDatabase.open` FFI init + `getApplicationSupportDirectory()` on desktop)
- Test: `flutter_app/test/desktop_platform_test.dart`

**Interfaces:**
- Produces:
  - `class PlatformCapabilities` with `isDesktop`, `isWindows`, `supportsCameraScanner`, `supportsVoiceInput`, `supportsInAppApkInstall`, `static PlatformCapabilities current`, `static PlatformCapabilities? debugOverride`, `const PlatformCapabilities.desktop()`, `const PlatformCapabilities.android()`.
  - `const double kDesktopBreakpoint = 900.0;`
  - `bool isDesktopLayout(double width) => width >= kDesktopBreakpoint;`

- [ ] **Step 1: Write failing tests in `flutter_app/test/desktop_platform_test.dart`**
  - Assert `PlatformCapabilities.desktop()` has `isDesktop == true`, `supportsCameraScanner == false`, `supportsVoiceInput == false`, `supportsInAppApkInstall == false`.
  - Assert `PlatformCapabilities.android()` has `isDesktop == false`, `supportsCameraScanner == true`, `supportsVoiceInput == true`, `supportsInAppApkInstall == true`.
  - Assert `isDesktopLayout(899)` is `false` and `isDesktopLayout(900)` is `true`.
  - Assert `AppDatabase.openInMemory(databaseFactoryFfi)` opens all 7 tables cleanly.

- [ ] **Step 2: Run test to verify RED**
  - Run (CI / local Flutter): `flutter test test/desktop_platform_test.dart`
  - Expected: FAIL (`platform_capabilities.dart` not found).

- [ ] **Step 3: Implement `PlatformCapabilities`, update `pubspec.yaml`, and update `AppDatabase.open()`**
  - Create `flutter_app/lib/services/platform_capabilities.dart`.
  - Move `sqflite_common_ffi: ^2.3.4` from `dev_dependencies` to `dependencies` in `flutter_app/pubspec.yaml`.
  - In `AppDatabase.open({String? dbPath})`: when `Platform.isWindows || Platform.isLinux`, call `sqfliteFfiInit(); databaseFactory = databaseFactoryFfi;` and resolve default path via `getApplicationSupportDirectory()` (`p.join(dir.path, 'khair_al_sham.db')`).

- [ ] **Step 4: Run tests to verify GREEN**
  - Run: `flutter analyze --no-fatal-infos && flutter test test/desktop_platform_test.dart`
  - Expected: PASS.

- [ ] **Step 5: Commit**
  - Commit: `feat(desktop): add PlatformCapabilities and Windows SQLite FFI support`

---

### Task 2: Global USB HID Barcode Scanner Buffer & Listener

**Files:**
- Create: `flutter_app/lib/services/usb_barcode_listener.dart`
- Test: `flutter_app/test/usb_barcode_listener_test.dart`

**Interfaces:**
- Produces:
  - `String normalizeBarcodeInput(String raw)` (trims and converts Arabic-Indic digits `٠-٩` / `۰-۹` to ASCII `0-9`).
  - `class UsbBarcodeBuffer` with constructor `({int maxInterKeyMs = 65, int minLength = 4, int dedupeWindowMs = 150})`, method `String? handleKey({required String? character, required bool isEnter, required int timestampMs})`, and `void reset()`.
  - `class UsbBarcodeScope extends StatefulWidget` wrapping a child widget, listening to `HardwareKeyboard.instance` when `enabled && ModalRoute.of(context)?.isCurrent == true`, invoking `void Function(String barcode) onBarcodeScanned`, and skipping capture when a `TextField` already has focus (unless rapid burst outside input).

- [ ] **Step 1: Write failing tests in `flutter_app/test/usb_barcode_listener_test.dart`**
  - Test rapid burst (`6281007043219` at 15ms intervals + Enter) returns `'6281007043219'`.
  - Test slow human typing (`150ms` intervals + Enter) returns `null`.
  - Test short burst (`'123'` < `minLength`) returns `null`.
  - Test Arabic-Indic digits (`'٦٢٨١٠٠٧٠'`) normalize to `'62810070'`.
  - Test duplicate scan of same code within `150ms` dedupe window returns `null`.

- [ ] **Step 2: Run test to verify RED**
  - Run: `flutter test test/usb_barcode_listener_test.dart`
  - Expected: FAIL (`usb_barcode_listener.dart` not found).

- [ ] **Step 3: Implement `normalizeBarcodeInput`, `UsbBarcodeBuffer`, and `UsbBarcodeScope`**
  - Create `flutter_app/lib/services/usb_barcode_listener.dart`.

- [ ] **Step 4: Run test to verify GREEN**
  - Run: `flutter test test/usb_barcode_listener_test.dart`
  - Expected: PASS.

- [ ] **Step 5: Commit**
  - Commit: `feat(desktop): add global USB HID barcode buffer and listener`

---

### Task 3: Merge Products Only from JSON (`planProductMerge` & `AppState.mergeProductsFromJson`)

**Files:**
- Modify: `flutter_app/lib/domain/backup_codec.dart`
- Modify: `flutter_app/lib/data/app_state.dart`
- Test: `flutter_app/test/product_merge_test.dart`

**Interfaces:**
- Consumes: `normalizeArabic` (`arabic_search.dart`), `normalizeBarcodeInput` (`usb_barcode_listener.dart`), `parseBackupJson` (`backup_codec.dart`).
- Produces:
  - `class ProductMergePlan` (`toAdd`, `toUpdate`, `unchangedCount`, `totalIncoming`).
  - `ProductMergePlan planProductMerge({required List<Product> existing, required List<Product> incoming, bool overwriteStock = false})`.
  - `AppState.previewProductsMergeFromJson(String jsonText, {bool overwriteStock = false}) -> ProductMergePlan`.
  - `AppState.mergeProductsFromJson(String jsonText, {bool overwriteStock = false}) -> Future<ProductMergePlan>`.

- [ ] **Step 1: Write failing tests in `flutter_app/test/product_merge_test.dart`**
  - Matching order: matches by `id`, then by normalized non-empty `barcode`, then by `normalizeArabic(name)`.
  - Preserves existing laptop `stockQty` when `overwriteStock: false` while updating `priceUsd`, `costPrice`, `barcode`, `unit`, `minStock`.
  - Updates `stockQty` when `overwriteStock: true`.
  - `AppState.mergeProductsFromJson` adds/updates products while leaving existing `sales`, `shifts`, `customers`, `debtEntries`, `shortages`, and `settings` completely untouched.

- [ ] **Step 2: Run test to verify RED**
  - Run: `flutter test test/product_merge_test.dart`
  - Expected: FAIL (`planProductMerge` not defined).

- [ ] **Step 3: Implement `planProductMerge` in `backup_codec.dart` and merge methods in `app_state.dart`**
  - Implement matching, stock preservation, and `db.saveProduct` persistence + `notifyListeners()`.

- [ ] **Step 4: Run test to verify GREEN**
  - Run: `flutter test test/product_merge_test.dart`
  - Expected: PASS.

- [ ] **Step 5: Commit**
  - Commit: `feat(backup): add JSON product-only merge preserving sales and stock`

---

### Task 4: Desktop POS Shell (`AppShell`) & Responsive Debts/Shortages + Platform Guards

**Files:**
- Modify: `flutter_app/lib/ui/app_shell.dart`
- Modify: `flutter_app/lib/ui/screens/debts_screen.dart`
- Modify: `flutter_app/lib/ui/screens/shortages_screen.dart`
- Test: `flutter_app/test/desktop_layout_test.dart`

**Interfaces:**
- Consumes: `PlatformCapabilities.current`, `isDesktopLayout(width)`.
- Produces:
  - Responsive `AppShell`: persistent RTL `NavigationRail` (`extended: width >= 1180`) + desktop POS top bar (brand badge «خ», inline USD/SYP rate pill, shift badge, theme toggle) + `Alt+1`..`Alt+5` shortcuts on `width >= 900`; mobile `NavigationBar` on `width < 900`.
  - Guarded `ArabicVoiceService.instance.warmUp()` (only when `PlatformCapabilities.current.supportsVoiceInput`).
  - Guarded camera/voice buttons in `DebtsScreen` & `ShortagesScreen` + 2-column desktop layouts on `width >= 900`.

- [ ] **Step 1: Write failing widget tests in `flutter_app/test/desktop_layout_test.dart`**
  - Pump `KhairAlShamApp` with `PlatformCapabilities.debugOverride = const PlatformCapabilities.desktop()` at `1280x800`: assert `find.byType(NavigationRail)` is found, `find.byType(NavigationBar)` is absent, and zero voice/camera icon buttons appear.
  - Pump at `400x800` with `PlatformCapabilities.android()`: assert `find.byType(NavigationBar)` is found.

- [ ] **Step 2: Run test to verify RED**
  - Run: `flutter test test/desktop_layout_test.dart`
  - Expected: FAIL (`NavigationRail` not found).

- [ ] **Step 3: Update `AppShell`, `DebtsScreen`, and `ShortagesScreen`**
  - Add responsive `LayoutBuilder` shell, `CallbackShortcuts` (`Alt+1`..`Alt+5`), platform guards, and 2-column desktop views for Debts (master-detail) and Shortages (shortages + quick stocktake).

- [ ] **Step 4: Run test to verify GREEN**
  - Run: `flutter test test/desktop_layout_test.dart test/widget_test.dart`
  - Expected: PASS.

- [ ] **Step 5: Commit**
  - Commit: `feat(desktop): add responsive POS NavigationRail shell and 2-column Debts/Shortages`

---

### Task 5: Desktop Split-Screen POS (`SalesScreen`) & Inventory `DataTable` (`ProductsScreen`)

**Files:**
- Modify: `flutter_app/lib/ui/screens/sales_screen.dart`
- Modify: `flutter_app/lib/ui/screens/products_screen.dart`
- Test: `flutter_app/test/desktop_pos_test.dart`

**Interfaces:**
- Consumes: `PlatformCapabilities.current`, `isDesktopLayout(width)`, `UsbBarcodeScope`, `normalizeBarcodeInput`.
- Produces:
  - Desktop `SalesScreen` (`width >= 900`): 2-column Split-Screen POS (Right ~58%: sticky search/barcode field with `F2` hint, USB scanner ready badge, quick filters, dense clickable product grid; Left ~42%: live invoice cart table, Cash/Credit `F4` toggle, large SYP total, `F9`/`Ctrl+Enter` checkout, `Esc` clear).
  - Global `UsbBarcodeScope` on `SalesScreen` that adds matched products directly or opens the pre-filled «إضافة مادة جديدة» dialog on unknown barcodes.
  - Desktop `ProductsScreen` (`width >= 900`): full-width sortable/filterable `DataTable` (Barcode, Name, USD Price, SYP Price, Cost, Stock, Min Stock, quick actions) + `Ctrl+N` shortcut.

- [ ] **Step 1: Write failing widget tests in `flutter_app/test/desktop_pos_test.dart`**
  - Pump desktop `SalesScreen` (`1280x800`): verify split layout renders without overflow, USB scanner badge is visible, camera/voice buttons are hidden, tapping a product adds it to the cart, and pressing `F9` completes the sale.
  - Pump desktop `ProductsScreen` (`1280x800`): verify `DataTable` renders product rows cleanly without overflow.

- [ ] **Step 2: Run test to verify RED**
  - Run: `flutter test test/desktop_pos_test.dart`
  - Expected: FAIL (`DataTable` / desktop POS badge not found).

- [ ] **Step 3: Implement desktop `SalesScreen` and `ProductsScreen` layouts + shortcuts**
  - Keep existing mobile layouts untouched for `width < 900`.

- [ ] **Step 4: Run test to verify GREEN**
  - Run: `flutter test test/desktop_pos_test.dart`
  - Expected: PASS.

- [ ] **Step 5: Commit**
  - Commit: `feat(desktop): add split-screen POS SalesScreen and DataTable ProductsScreen`

---

### Task 6: Windows Auto-Update, JSON Product Merge UI & GitHub Actions Windows CI

**Files:**
- Modify: `flutter_app/lib/services/update_service.dart` (`directWindowsMirrorUrl`, platform-aware download/open for `khair-al-sham-windows.zip`)
- Modify: `flutter_app/lib/ui/screens/data_reports_screen.dart` (Desktop 4-column KPI + 2-column Reports, «دمج مواد من ملف JSON» button with preview dialog + stock checkbox, Windows update copy)
- Create: `.github/workflows/build-flutter-windows.yml`
- Modify: `flutter_app/pubspec.yaml` (bump version to `1.0.0+9`)
- Modify: `flutter_app/test/update_service_test.dart`

**Interfaces:**
- Consumes: `AppState.previewProductsMergeFromJson`, `AppState.mergeProductsFromJson`, `PlatformCapabilities.current`.
- Produces:
  - `directWindowsMirrorUrl = 'https://raw.githubusercontent.com/hasandonia12345-code/khair-al-sham/win-latest/khair-al-sham-windows.zip'`
  - Automated CI workflow producing `khair-al-sham-windows.zip` on GitHub Releases + `win-latest` orphan branch.

- [ ] **Step 1: Write failing tests in `flutter_app/test/update_service_test.dart`**
  - Test selecting Windows `.zip` asset / `directWindowsMirrorUrl` when `isWindows == true` vs Android `.apk` / `directApkMirrorUrl` when `isWindows == false`.

- [ ] **Step 2: Run test to verify RED**
  - Run: `flutter test test/update_service_test.dart`
  - Expected: FAIL.

- [ ] **Step 3: Implement Windows update path, `DataReportsScreen` merge UI + desktop layout, and `.github/workflows/build-flutter-windows.yml`**
  - Bump `pubspec.yaml` to `1.0.0+9`.

- [ ] **Step 4: Run full verification suite**
  - Run `node --test` (Web PWA 53/53) and static Dart checks (0 unescaped `$`, clean imports, valid YAML).
  - Package and verify via fresh `/tmp` clone into CommonJS updater script.

- [ ] **Step 5: Commit & Deliver**
  - Commit: `feat(desktop): add Windows CI build, win-latest mirror updater, and JSON product merge UI`
