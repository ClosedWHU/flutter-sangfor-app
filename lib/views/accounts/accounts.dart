import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/sangfor/models.dart';
import 'package:fl_clash/sangfor/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AccountsView extends ConsumerStatefulWidget {
  const AccountsView({super.key});

  @override
  ConsumerState<AccountsView> createState() => _AccountsViewState();
}

class _AccountsViewState extends ConsumerState<AccountsView> {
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

  Future<void> _editAccount(BuildContext context, [SangforAccount? account]) {
    return showFormSheet<void>(
      context: context,
      builder: (_) => AccountForm(account: account),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final state = ref.watch(sangforAccountsProvider);
    return Scaffold(
      title: appLocalizations.accounts,
      actions: [
        IconButton(
          tooltip: appLocalizations.addAccount,
          onPressed: () => unawaited(_editAccount(context)),
          icon: const GlyphIcon(AppGlyphs.addCircle),
        ),
      ],
      body: NullStatusSwitcher(
        isEmpty: state.accounts.isEmpty,
        nullStatus: NullStatus(
          label: appLocalizations.noAccounts,
          description: appLocalizations.accountsEmptyDesc,
          illustration: NullStatusIllustration.profile,
          action: TonalButton(
            size: TonalButtonSize.bar,
            glyph: AppGlyphs.addCircle,
            label: appLocalizations.addAccount,
            onPressed: () => unawaited(_editAccount(context)),
          ),
        ),
        child: PrismListView(
          controller: _controller,
          padding: context.listInsets.page(
            top: context.sectionsTopPadding,
            bottom: 20 + context.bottomInset,
          ),
          itemCount: 1,
          itemBuilder: (_, _) => generateSection(
            items: [
              for (final account in state.accounts)
                ListItem(
                  leading: GlyphIcon(
                    account.type == SangforAccountType.atrust
                        ? AppGlyphs.lock
                        : AppGlyphs.vpn,
                  ),
                  title: Text(account.displayLabel),
                  subtitle: Text(
                    '${account.type == SangforAccountType.atrust ? 'aTrust' : 'EasyConnect'} · ${account.server}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (account.id == state.currentAccountId)
                        GlyphIcon(
                          AppGlyphs.check,
                          color: context.colorScheme.primary,
                        ),
                      IconButton(
                        tooltip: appLocalizations.editAccount,
                        onPressed: () =>
                            unawaited(_editAccount(context, account)),
                        icon: const GlyphIcon(AppGlyphs.edit),
                      ),
                    ],
                  ),
                  onTap: () => unawaited(
                    ref
                        .read(sangforAccountsProvider.notifier)
                        .select(account.id),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _AccountField { server, username, password, loginDomain }

class AccountForm extends ConsumerStatefulWidget {
  const AccountForm({super.key, this.account});

  final SangforAccount? account;

  @override
  ConsumerState<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends ConsumerState<AccountForm> {
  late final TextEditingController _labelController;
  late final TextEditingController _serverController;
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  late final TextEditingController _loginDomainController;
  late SangforAccountType _type;
  late bool _allowUnverifiedCertificates;
  var _attempted = false;

  @override
  void initState() {
    super.initState();
    final account = widget.account;
    _labelController = TextEditingController(text: account?.label ?? '');
    _serverController = TextEditingController(text: account?.server ?? '');
    _usernameController = TextEditingController(text: account?.username ?? '');
    _passwordController = TextEditingController(text: account?.password ?? '');
    _loginDomainController = TextEditingController(
      text: account?.loginDomain ?? '',
    );
    _type = account?.type ?? SangforAccountType.atrust;
    _allowUnverifiedCertificates =
        account?.allowUnverifiedCertificates ?? false;
  }

  @override
  void dispose() {
    _labelController.dispose();
    _serverController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _loginDomainController.dispose();
    super.dispose();
  }

  ({_AccountField field, String message})? _issue(AppLocalizations l) {
    final server = Uri.tryParse(_serverController.text.trim());
    if (server == null || server.scheme != 'https' || server.host.isEmpty) {
      return (field: _AccountField.server, message: l.serverAddressTip);
    }
    if (_usernameController.text.trim().isEmpty) {
      return (field: _AccountField.username, message: l.emptyTip(l.username));
    }
    if (_passwordController.text.isEmpty) {
      return (field: _AccountField.password, message: l.emptyTip(l.password));
    }
    if (_type == SangforAccountType.atrust &&
        _loginDomainController.text.trim().isEmpty) {
      return (
        field: _AccountField.loginDomain,
        message: l.emptyTip(l.loginDomain),
      );
    }
    return null;
  }

  void _changed(String _) {
    if (_attempted) setState(() {});
  }

  Future<void> _submit() async {
    if (_issue(context.appLocalizations) != null) {
      setState(() => _attempted = true);
      return;
    }
    final account = SangforAccount(
      id: widget.account?.id ?? '',
      label: _labelController.text.trim(),
      type: _type,
      server: _serverController.text.trim(),
      username: _usernameController.text.trim(),
      password: _passwordController.text,
      loginDomain: _loginDomainController.text.trim(),
      allowUnverifiedCertificates: _allowUnverifiedCertificates,
    );
    await ref.read(sangforAccountsProvider.notifier).upsert(account);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final account = widget.account;
    if (account == null) return;
    await ref.read(sangforAccountsProvider.notifier).delete(account.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final issue = _attempted ? _issue(l) : null;
    return FormPage(
      title: widget.account == null ? l.addAccount : l.editAccount,
      onSave: () => unawaited(_submit()),
      error: issue?.message,
      children: [
        generateSection(
          items: [
            FormRow(
              title: l.name,
              trailing: FormRowTextField(
                controller: _labelController,
                hintText: l.optional,
                textInputAction: TextInputAction.next,
                inputFormatters: TextInputLimits.limit(TextInputLimits.name),
              ),
            ),
            ListItem<SangforAccountType>.options(
              title: Text(l.accountType),
              options: SangforAccountType.values,
              value: _type,
              textBuilder: (type) =>
                  type == SangforAccountType.atrust ? 'aTrust' : 'EasyConnect',
              onChanged: (type) => setState(() => _type = type),
            ),
            FormRow(
              title: l.server,
              invalid: issue?.field == _AccountField.server,
              trailing: FormRowTextField(
                controller: _serverController,
                hintText: 'https://vpn.example.com',
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                inputFormatters: TextInputLimits.limit(TextInputLimits.url),
                onChanged: _changed,
              ),
            ),
            FormRow(
              title: l.username,
              invalid: issue?.field == _AccountField.username,
              trailing: FormRowTextField(
                controller: _usernameController,
                hintText: l.required,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                inputFormatters: TextInputLimits.limit(
                  TextInputLimits.userName,
                ),
                onChanged: _changed,
              ),
            ),
            FormRow(
              title: l.password,
              invalid: issue?.field == _AccountField.password,
              trailing: FormRowSecretTextField(
                controller: _passwordController,
                hintText: l.required,
                textInputAction: TextInputAction.next,
                inputFormatters: TextInputLimits.limit(
                  TextInputLimits.password,
                ),
                onChanged: _changed,
              ),
            ),
            if (_type == SangforAccountType.atrust)
              FormRow(
                title: l.loginDomain,
                invalid: issue?.field == _AccountField.loginDomain,
                trailing: FormRowTextField(
                  controller: _loginDomainController,
                  hintText: l.required,
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  onChanged: _changed,
                  onFieldSubmitted: (_) => unawaited(_submit()),
                ),
              ),
            if (_type == SangforAccountType.easyConnect)
              ListItem.toggle(
                title: Text(l.allowUnverifiedCertificates),
                subtitle: Text(l.allowUnverifiedCertificatesDesc),
                value: _allowUnverifiedCertificates,
                onChanged: (value) =>
                    setState(() => _allowUnverifiedCertificates = value),
              ),
          ],
        ),
        if (widget.account != null)
          generateSection(
            items: [
              FormRow(
                title: l.delete,
                titleStyle: TextStyle(color: context.colorScheme.error),
                onPressed: () => unawaited(_delete()),
              ),
            ],
          ),
      ],
    );
  }
}
