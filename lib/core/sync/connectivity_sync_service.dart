import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import 'sync_engine.dart';

class ConnectivitySyncService {
  ConnectivitySyncService({Connectivity? connectivity, SyncEngine? syncEngine})
    : _connectivity = connectivity ?? Connectivity(),
      _syncEngine = syncEngine ?? SyncEngine();

  final Connectivity _connectivity;
  final SyncEngine _syncEngine;

  StreamSubscription<List<ConnectivityResult>>? _subscription;
  Future<void>? _syncFuture;
  bool _disposed = false;

  Future<void> start() async {
    if (_disposed || _subscription != null) {
      return;
    }

    _subscription = _connectivity.onConnectivityChanged.listen(
      _handleConnectivityChanged,
      onError: (Object error, StackTrace stackTrace) {
        // Network availability changes are transient; Dio and the SyncEngine
        // remain responsible for handling actual request failures.
      },
    );

    await _checkInitialConnectivity();
  }

  Future<void> dispose() async {
    _disposed = true;
    await _subscription?.cancel();
    _subscription = null;
  }

  Future<void> syncIfConnected() async {
    if (_disposed) {
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][Connectivity] Sync not triggered: '
        'service disposed',
      );
      return;
    }

    try {
      final results = await _connectivity.checkConnectivity();
      final connected = results.any(_isConnected);
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][Connectivity] checkConnectivity '
        'result=$results connected=$connected',
      );
      if (connected) {
        debugPrint(
          '[CONTACT_SYNC_DIAGNOSTIC][Connectivity] Triggering queue sync',
        );
        await _triggerSync();
      } else {
        debugPrint(
          '[CONTACT_SYNC_DIAGNOSTIC][Connectivity] Queue sync not triggered: '
          'no network transport reported',
        );
      }
    } on Object catch (error, stackTrace) {
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][Connectivity] Connectivity check error: '
        '$error\n$stackTrace',
      );
      // Connectivity is only a hint; refresh can still try the API directly.
    }
  }

  Future<void> _checkInitialConnectivity() async {
    try {
      final results = await _connectivity.checkConnectivity();
      unawaited(_handleConnectivityChanged(results));
    } on Object {
      // A failed availability check does not stop future stream events.
    }
  }

  Future<void> _handleConnectivityChanged(
    List<ConnectivityResult> results,
  ) async {
    final connected = results.any(_isConnected);
    debugPrint(
      '[CONTACT_SYNC_DIAGNOSTIC][Connectivity] stream result=$results '
      'connected=$connected disposed=$_disposed',
    );
    if (_disposed || !connected) {
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][Connectivity] Stream sync not triggered',
      );
      return;
    }
    debugPrint(
      '[CONTACT_SYNC_DIAGNOSTIC][Connectivity] Triggering stream queue sync',
    );
    unawaited(_triggerSync());
  }

  bool _isConnected(ConnectivityResult result) {
    return result != ConnectivityResult.none;
  }

  Future<void> _triggerSync() async {
    if (_disposed) {
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][Connectivity] Sync trigger ignored: '
        'service disposed',
      );
      return;
    }

    final activeSync = _syncFuture;
    if (activeSync != null) {
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][Connectivity] Sync already active; '
        'waiting and requesting another queue pass',
      );
      try {
        await activeSync;
        if (!_disposed) {
          await _syncEngine.processQueue();
        }
      } on Object catch (error, stackTrace) {
        debugPrint(
          '[CONTACT_SYNC_DIAGNOSTIC][Connectivity] Follow-up sync error: '
          '$error\n$stackTrace',
        );
        // Queue entries remain in SQLite for a later trigger.
      }
      return;
    }

    final syncCompleter = Completer<void>();
    _syncFuture = syncCompleter.future;
    try {
      debugPrint('[CONTACT_SYNC_DIAGNOSTIC][Connectivity] Queue sync started');
      await _syncEngine.processQueue();
      debugPrint('[CONTACT_SYNC_DIAGNOSTIC][Connectivity] Queue sync finished');
    } on Object catch (error, stackTrace) {
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][Connectivity] Queue sync error: '
        '$error\n$stackTrace',
      );
      // Queue entries remain in SQLite and SyncEngine applies retry metadata.
    } finally {
      _syncFuture = null;
      syncCompleter.complete();
    }
  }
}
