import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Full-width "Return to Dashboard" button shared by the Estimation and
/// Billing PDF preview screens.
///
/// The Dashboard is the first route of the navigator (login uses
/// pushReplacement), so popping back to the first route reaches the existing
/// Dashboard without pushing a duplicate. Nothing is saved or deleted here.
class ReturnToDashboardButton extends StatelessWidget {
  /// Return true when there are edits that would be lost. A confirmation
  /// dialog is shown first in that case. Defaults to "nothing unsaved",
  /// because both PDF previews only display already saved records.
  final bool Function()? hasUnsavedChanges;

  const ReturnToDashboardButton({super.key, this.hasUnsavedChanges});

  Future<void> _onTap(BuildContext context) async {
    if (hasUnsavedChanges?.call() ?? false) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Unsaved changes'),
          content: const Text(
            'You have unsaved changes. Leave and return to the Dashboard?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Stay'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Leave'),
            ),
          ],
        ),
      );
      if (leave != true || !context.mounted) return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: AppTheme.maroon,
          foregroundColor: AppTheme.gold,
          side: const BorderSide(color: AppTheme.gold, width: 1.2),
        ),
        onPressed: () => _onTap(context),
        icon: const Icon(Icons.dashboard_rounded),
        label: const Text('Return to Dashboard'),
      ),
    );
  }
}
