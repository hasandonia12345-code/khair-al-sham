import 'package:flutter/material.dart';

void showCompactSnackBar(
  BuildContext context,
  String message, {
  bool isError = false,
  Duration duration = const Duration(milliseconds: 1100),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;

  final screenWidth = MediaQuery.sizeOf(context).width;
  final isWide = screenWidth >= 700;

  messenger.clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        message,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      duration: isError ? const Duration(milliseconds: 2200) : duration,
      behavior: SnackBarBehavior.floating,
      width: isWide ? 360 : null,
      margin: isWide ? null : const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      backgroundColor: isError ? Colors.red.shade700 : null,
    ),
  );
}
