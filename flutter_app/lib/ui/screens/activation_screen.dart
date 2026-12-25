import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../data/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/compact_snack.dart';

class ActivationScreen extends StatefulWidget {
  const ActivationScreen({super.key});

  @override
  State<ActivationScreen> createState() => _ActivationScreenState();
}

class _ActivationScreenState extends State<ActivationScreen> {
  final TextEditingController _keyController = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _copyDeviceCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    showCompactSnackBar(context, 'تم نسخ كود الجهاز ✓');
  }

  Future<void> _submit(AppState state) async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    final res = await state.activateLicense(_keyController.text);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _error = res.isValid ? null : (res.errorMessage ?? 'كود التفعيل غير صالح.');
    });
    if (res.isValid) {
      showCompactSnackBar(context, 'تم تفعيل التطبيق بنجاح ✓');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final code = state.deviceCode.isEmpty ? '...' : state.deviceCode;
    final displayError = _error ?? state.licenseError;

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      size: 46,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'تفعيل تطبيق خير الشام',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'هذا التطبيق محمي ومرتبط بهذا الجهاز فقط. أرسل كود الجهاز أدناه إلى المطوّر للحصول على كود التفعيل.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: AppTheme.totalBoxColor(context),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: theme.dividerColor),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'كود هذا الجهاز:',
                                  style: theme.textTheme.bodySmall,
                                ),
                                const SizedBox(height: 2),
                                SelectableText(
                                  code,
                                  textDirection: TextDirection.ltr,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: state.deviceCode.isEmpty ? null : () => _copyDeviceCode(code),
                            icon: const Icon(Icons.copy, size: 17),
                            label: const Text('نسخ'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _keyController,
                      minLines: 2,
                      maxLines: 4,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'كود التفعيل (يبدأ بـ KS1.)',
                        hintText: 'KS1.eyJkIjoi...',
                      ),
                    ),
                    if (displayError != null && displayError.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          displayError,
                          style: TextStyle(
                            color: Colors.red.shade700,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _submitting ? null : () => _submit(state),
                      icon: _submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.lock_open_outlined),
                      label: const Text('تفعيل التطبيق الآن'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
