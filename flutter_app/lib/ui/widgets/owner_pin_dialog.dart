import 'package:flutter/material.dart';

import '../../data/app_state.dart';

/// Prompts for the Owner PIN when [state.isOwnerLocked] is true.
/// Returns `true` if already unlocked or if the entered PIN is valid.
Future<bool> ensureOwnerUnlocked(
  BuildContext context,
  AppState state, {
  String reason = 'أدخل الرمز السري لصاحب المحل للمتابعة',
}) async {
  if (!state.isOwnerLocked) return true;

  final pinCtrl = TextEditingController();
  var errorText = '';
  var unlocked = false;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (dCtx, setDialogState) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.lock_outline),
            SizedBox(width: 8),
            Expanded(child: Text('رمز صاحب المحل (PIN)')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(reason),
            const SizedBox(height: 12),
            TextField(
              controller: pinCtrl,
              autofocus: true,
              obscureText: true,
              maxLength: 6,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'الرمز السري (4 إلى 6 أرقام)',
                errorText: errorText.isEmpty ? null : errorText,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) async {
                final ok = await state.verifyAndUnlockOwnerPin(pinCtrl.text);
                if (ok) {
                  unlocked = true;
                  if (dCtx.mounted) Navigator.of(dCtx).pop();
                } else {
                  setDialogState(() => errorText = 'الرمز السري غير صحيح');
                }
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              final ok = await state.verifyAndUnlockOwnerPin(pinCtrl.text);
              if (ok) {
                unlocked = true;
                if (dCtx.mounted) Navigator.of(dCtx).pop();
              } else {
                setDialogState(() => errorText = 'الرمز السري غير صحيح');
              }
            },
            child: const Text('فتح'),
          ),
        ],
      ),
    ),
  );

  WidgetsBinding.instance.addPostFrameCallback((_) {
    pinCtrl.dispose();
  });

  return unlocked;
}
