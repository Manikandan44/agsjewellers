import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/auth_session.dart';
import '../../core/storage/ags_local_storage.dart';
import '../estimation/presentation/screens/calculation_screen.dart';

/// Reopens a saved estimation in the calculation form, filled with its saved
/// values. Anyone who may use Estimation can do this (the Edit icon in the
/// estimates list); the old values go to the correction log. After correcting it, "Preview" saves
/// the changes into the same estimation. Only estimations without a bill can
/// be corrected: an issued bill is final. The old values are kept in the
/// correction log.
bool get canCorrect => AuthSession.can(AppPermission.estimation);

Future<void> openEstimationCorrection(
  BuildContext context,
  int? estimationId,
) async {
  if (!canCorrect || estimationId == null) return;
  if (await AgsLocalStorage.estimationHasBill(estimationId)) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('A bill is already issued for this estimation. Issued bills cannot be changed.'),
      ),
    );
    return;
  }
  final row = await AgsLocalStorage.getEstimationForCorrection(estimationId);
  if (!context.mounted) return;
  if (row == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Estimation not found.')),
    );
    return;
  }
  double n(String key) => (row[key] as num?)?.toDouble() ?? 0;
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => CalculationScreen(
        customerId: row['customer_id'] as int?,
        customerName: '${row['customer_name'] ?? ''}',
        mobileNumber: '${row['mobile'] ?? ''}',
        itemName: '${row['item_name'] ?? ''}',
        purity: '${row['purity'] ?? ''}',
        goldRate: n('gold_rate'),
        grossWeight: n('gross_weight'),
        editRow: row,
      ),
    ),
  );
}
