import 'package:flutter/material.dart';

enum AppSnackBarTone { info, success, error }

/// Styled floating SnackBar helper with consistent icons, semantic colors,
/// and automatic replacement of any currently visible snackbar.
class AppSnackBar {
  AppSnackBar._();

  static void show(
    BuildContext context,
    String message, {
    AppSnackBarTone tone = AppSnackBarTone.info,
    Duration? duration,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;

    final Color background;
    final Color foreground;
    final Color borderColor;
    final IconData icon;

    switch (tone) {
      case AppSnackBarTone.success:
        background = dark ? const Color(0xFF163529) : const Color(0xFFE7F6EE);
        foreground = dark ? const Color(0xFF91DDBB) : const Color(0xFF19714D);
        borderColor = foreground.withValues(alpha: 0.28);
        icon = Icons.check_circle_rounded;
      case AppSnackBarTone.error:
        background = colors.errorContainer;
        foreground = colors.onErrorContainer;
        borderColor = colors.error.withValues(alpha: 0.35);
        icon = Icons.error_rounded;
      case AppSnackBarTone.info:
        background = dark ? const Color(0xFF22304A) : const Color(0xFF1B2740);
        foreground = const Color(0xFFEDF1FA);
        borderColor = Colors.white.withValues(alpha: 0.10);
        icon = Icons.info_rounded;
    }

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          elevation: 2,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          duration:
              duration ??
              (tone == AppSnackBarTone.error
                  ? const Duration(seconds: 4)
                  : const Duration(seconds: 3)),
          backgroundColor: background,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: borderColor),
          ),
          content: Row(
            children: [
              Icon(icon, size: 20, color: foreground),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
  }

  static void success(BuildContext context, String message) =>
      show(context, message, tone: AppSnackBarTone.success);

  static void error(BuildContext context, String message) =>
      show(context, message, tone: AppSnackBarTone.error);

  static void info(BuildContext context, String message) =>
      show(context, message, tone: AppSnackBarTone.info);
}
