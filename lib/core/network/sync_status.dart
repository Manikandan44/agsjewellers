import 'package:flutter/foundation.dart';

/// What the sync card shows: when the other phone / main phone was last
/// reached, and the last problem.
class SyncStatusState {
  const SyncStatusState({
    this.lastOk,
    this.lastError,
    this.lastServed,
    this.servedCount = 0,
  });

  /// Other phone: last time the main phone answered.
  final DateTime? lastOk;

  /// Other phone: last network problem (cleared on the next success).
  final String? lastError;

  /// Main phone: last request received from another phone.
  final DateTime? lastServed;
  final int servedCount;

  SyncStatusState copyWith({
    DateTime? lastOk,
    String? lastError,
    bool clearError = false,
    DateTime? lastServed,
    int? servedCount,
  }) =>
      SyncStatusState(
        lastOk: lastOk ?? this.lastOk,
        lastError: clearError ? null : (lastError ?? this.lastError),
        lastServed: lastServed ?? this.lastServed,
        servedCount: servedCount ?? this.servedCount,
      );
}

class SyncStatus {
  SyncStatus._();

  static final ValueNotifier<SyncStatusState> state =
      ValueNotifier(const SyncStatusState());

  static void ok() => state.value =
      state.value.copyWith(lastOk: DateTime.now(), clearError: true);

  static void failed(String message) =>
      state.value = state.value.copyWith(lastError: message);

  static void served() => state.value = state.value.copyWith(
        lastServed: DateTime.now(),
        servedCount: state.value.servedCount + 1,
      );
}
