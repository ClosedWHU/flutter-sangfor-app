import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/sangfor/models.dart';
import 'package:fl_clash/sangfor/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';

import '../accounts/accounts.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_sangfor/flutter_sangfor.dart';

class SangforDashboardView extends ConsumerStatefulWidget {
  const SangforDashboardView({super.key});

  @override
  ConsumerState<SangforDashboardView> createState() =>
      _SangforDashboardViewState();
}

class _SangforDashboardViewState extends ConsumerState<SangforDashboardView> {
  late final ScrollController _controller;

  @override
  void initState() {
    super.initState();
    _controller = sheetScrollController(context);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _connect(
    BuildContext context,
    WidgetRef ref,
    SangforAccount account,
  ) async {
    final l = context.appLocalizations;
    final ok = await ref
        .read(sangforRuntimeProvider.notifier)
        .connect(
          account,
          codeProvider: () async {
            final code = await dialogs.showVerificationCodeInput();
            if (code == null || code.isEmpty) {
              throw const SangforException(
                SangforErrorCode.cancelled,
                'Verification was cancelled',
              );
            }
            return code;
          },
        );
    if (!ok && context.mounted) {
      final error = ref.read(sangforRuntimeProvider).error;
      if (error != null) {
        unawaited(
          dialogs.showAlert(
            title: l.connectFailed,
            message: TextSpan(text: error),
          ),
        );
      }
    }
  }

  Future<void> _tapPrimary(
    BuildContext context,
    WidgetRef ref,
    SangforAccountsState accounts,
    SangforRuntimeSnapshot runtime,
  ) async {
    final account = accounts.currentAccount;
    if (runtime.isConnected &&
        (account == null || runtime.accountId == account.id)) {
      await ref.read(sangforRuntimeProvider.notifier).disconnect();
      return;
    }
    if (account == null) {
      await showFormSheet<void>(
        context: context,
        builder: (_) => const AccountForm(),
      );
      return;
    }
    if (!account.canConnect) return;
    await _connect(context, ref, account);
  }

  String _statusLabel(AppLocalizations l, SangforWorkState state) =>
      switch (state) {
        SangforWorkState.disconnected => l.disconnected,
        SangforWorkState.connecting => l.connecting,
        SangforWorkState.connected => l.connected,
        SangforWorkState.disconnecting => l.disconnecting,
        SangforWorkState.error => l.connectionError,
      };

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final accounts = ref.watch(sangforAccountsProvider);
    final runtime = ref.watch(sangforRuntimeProvider);
    final account = accounts.currentAccount;
    final connected = runtime.isConnected;
    final busy = runtime.isBusy;
    final switching =
        runtime.accountId != null && runtime.accountId != account?.id;
    final actionLabel = connected && !switching
        ? l.disconnect
        : busy
        ? _statusLabel(l, runtime.state)
        : account == null
        ? l.addAccount
        : switching
        ? l.switchAccount
        : l.connect;
    return Scaffold(
      title: l.dashboard,
      body: PrismListView(
        controller: _controller,
        padding: context.listInsets.page(
          top: context.sectionsTopPadding,
          bottom: 20 + context.bottomInset,
        ),
        itemCount: 1,
        itemBuilder: (_, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            generateSection(
              items: [
                ListItem(
                  leading: GlyphIcon(
                    connected ? AppGlyphs.checkCircle : AppGlyphs.vpn,
                    color: connected
                        ? context.colorScheme.primary
                        : context.colorScheme.onSurfaceVariant,
                  ),
                  title: Text(_statusLabel(l, runtime.state)),
                  subtitle: Text(
                    account == null
                        ? l.noAccountSelected
                        : '${account.displayLabel} · ${account.server}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (runtime.virtualAddress != null)
                  ListItem(
                    leading: const GlyphIcon(AppGlyphs.devices),
                    title: Text(l.virtualAddress),
                    trailing: Text(runtime.virtualAddress!),
                  ),
                if (runtime.proxyPort != null)
                  ListItem(
                    leading: const GlyphIcon(AppGlyphs.proxies),
                    title: Text(l.localProxy),
                    trailing: Text('127.0.0.1:${runtime.proxyPort}'),
                  ),
                if (connected)
                  ListItem(
                    leading: const GlyphIcon(AppGlyphs.layers),
                    title: Text(l.routedResources),
                    trailing: Text('${runtime.routeCount}'),
                  ),
              ],
            ),
            generateSection(
              items: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Center(
                    child: TonalButton(
                      size: TonalButtonSize.bar,
                      glyph: connected ? AppGlyphs.close : AppGlyphs.bolt,
                      label: actionLabel,
                      onPressed:
                          busy ||
                              (!connected &&
                                  account != null &&
                                  !account.canConnect)
                          ? null
                          : () => unawaited(
                              _tapPrimary(context, ref, accounts, runtime),
                            ),
                    ),
                  ),
                ),
              ],
            ),
            if (runtime.error != null)
              generateSection(
                items: [
                  ListItem(
                    leading: GlyphIcon(
                      AppGlyphs.error,
                      color: context.colorScheme.error,
                    ),
                    title: Text(l.connectFailed),
                    subtitle: Text(runtime.error!),
                  ),
                ],
              ),
            generateSection(
              items: [
                ListItem(
                  leading: const GlyphIcon(AppGlyphs.info),
                  title: Text(l.splitTunneling),
                  subtitle: Text(l.splitTunnelingDesc),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
