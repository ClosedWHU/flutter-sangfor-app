import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_sangfor/flutter_sangfor.dart';

import 'models.dart';
import 'service.dart';

final sangforServiceProvider = Provider<SangforService>(
  (ref) => SangforService(),
);

final sangforAccountsProvider =
    NotifierProvider<SangforAccountsController, SangforAccountsState>(
      SangforAccountsController.new,
    );

class SangforAccountsController extends Notifier<SangforAccountsState> {
  var _loading = false;

  @override
  SangforAccountsState build() {
    if (!_loading) {
      _loading = true;
      unawaited(_load());
    }
    return const SangforAccountsState();
  }

  Future<void> _load() async {
    try {
      final raw = await preferences.getSangforAccountsJson();
      if (raw == null || raw.isEmpty) return;
      final decoded = json.decode(raw) as Map<String, Object?>;
      final accounts = [
        for (final item in decoded['accounts'] as List<Object?>? ?? const [])
          if (item is Map<String, Object?>)
            _decodeAccount(SangforAccount.fromJson(item)),
      ].where((account) => account.id.isNotEmpty).toList();
      state = SangforAccountsState(
        accounts: accounts,
        currentAccountId: decoded['currentAccountId'] as String?,
      );
    } on Object catch (error) {
      commonPrint.log(
        'load sangfor accounts failed: $error',
        logLevel: LogLevel.warning,
      );
    }
  }

  SangforAccount _decodeAccount(SangforAccount account) =>
      account.copyWith(password: decodeObfuscatedPassword(account.password));

  SangforAccount _encodeAccount(SangforAccount account) =>
      account.copyWith(password: encodeObfuscatedPassword(account.password));

  Future<void> _save() async {
    final encoded = SangforAccountsState(
      accounts: [for (final account in state.accounts) _encodeAccount(account)],
      currentAccountId: state.currentAccountId,
    );
    await preferences.saveSangforAccountsJson(
      json.encode({
        'accounts': [for (final account in encoded.accounts) account.toJson()],
        'currentAccountId': encoded.currentAccountId,
      }),
    );
  }

  Future<SangforAccount> upsert(SangforAccount account) async {
    final id = account.id.isEmpty
        ? '${DateTime.now().microsecondsSinceEpoch}-${state.accounts.length}'
        : account.id;
    final saved = account.copyWith(id: id);
    final accounts = [...state.accounts];
    final index = accounts.indexWhere((item) => item.id == id);
    if (index == -1) {
      accounts.add(saved);
    } else {
      accounts[index] = saved;
    }
    state = state.copyWith(
      accounts: accounts,
      currentAccountId: state.currentAccountId ?? id,
    );
    await _save();
    return saved;
  }

  Future<void> delete(String id) async {
    state = state.copyWith(
      accounts: state.accounts.where((account) => account.id != id).toList(),
      currentAccountId: state.currentAccountId == id
          ? null
          : state.currentAccountId,
    );
    await _save();
  }

  Future<void> select(String id) async {
    if (!state.accounts.any((account) => account.id == id)) return;
    state = state.copyWith(currentAccountId: id);
    await _save();
  }
}

final sangforRuntimeProvider =
    NotifierProvider<SangforRuntimeController, SangforRuntimeSnapshot>(
      SangforRuntimeController.new,
    );

class SangforRuntimeController extends Notifier<SangforRuntimeSnapshot> {
  int _revision = 0;

  @override
  SangforRuntimeSnapshot build() => const SangforRuntimeSnapshot();

  @visibleForTesting
  void setSnapshot(SangforRuntimeSnapshot snapshot) {
    state = snapshot;
  }

  Future<bool> connect(
    SangforAccount account, {
    SangforCodeProvider? codeProvider,
  }) async {
    if (state.isBusy) return false;
    if (ref.read(safeModeProvider)) {
      return false;
    }
    final revision = ++_revision;
    state = SangforRuntimeSnapshot(
      state: SangforWorkState.connecting,
      accountId: account.id,
    );
    try {
      final active = await ref
          .read(sangforServiceProvider)
          .connect(
            account,
            codeProvider: codeProvider ?? _missingCodeProvider,
            onStopped: (error) {
              if (revision != _revision) return;
              state = SangforRuntimeSnapshot(
                state: error == null
                    ? SangforWorkState.disconnected
                    : SangforWorkState.error,
                error: error?.toString(),
              );
            },
          );
      if (revision != _revision) return false;
      state = SangforRuntimeSnapshot(
        state: SangforWorkState.connected,
        accountId: account.id,
        virtualAddress: active.session.virtualAddress,
        proxyPort: active.proxyPort,
        routeCount: active.routeCount,
      );
      return true;
    } on Object catch (error) {
      if (revision != _revision) return false;
      state = SangforRuntimeSnapshot(
        state: SangforWorkState.error,
        accountId: account.id,
        error: error.toString(),
      );
      return false;
    }
  }

  Future<void> disconnect() async {
    if (state.state == SangforWorkState.disconnected) return;
    ++_revision;
    state = state.copyWith(state: SangforWorkState.disconnecting, error: null);
    try {
      await ref.read(sangforServiceProvider).disconnect();
      state = const SangforRuntimeSnapshot();
    } on Object catch (error) {
      state = SangforRuntimeSnapshot(
        state: SangforWorkState.error,
        error: error.toString(),
      );
      rethrow;
    }
  }

  static Future<String> _missingCodeProvider() => throw const SangforException(
    SangforErrorCode.mfaRequired,
    'The server requires a verification code',
  );
}
