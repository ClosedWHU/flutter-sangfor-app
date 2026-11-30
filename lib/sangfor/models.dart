enum SangforAccountType {
  atrust,
  easyConnect;

  static SangforAccountType fromName(String? value) =>
      SangforAccountType.values.asNameMap()[value] ?? SangforAccountType.atrust;
}

class SangforAccount {
  const SangforAccount({
    required this.id,
    required this.label,
    required this.type,
    required this.server,
    required this.username,
    required this.password,
    this.loginDomain = '',
    this.allowUnverifiedCertificates = false,
  });

  factory SangforAccount.fromJson(Map<String, Object?> json) => SangforAccount(
    id: json['id'] as String? ?? '',
    label: json['label'] as String? ?? '',
    type: SangforAccountType.fromName(json['type'] as String?),
    server: json['server'] as String? ?? '',
    username: json['username'] as String? ?? '',
    password: json['password'] as String? ?? '',
    loginDomain: json['loginDomain'] as String? ?? '',
    allowUnverifiedCertificates:
        json['allowUnverifiedCertificates'] as bool? ?? false,
  );

  final String id;
  final String label;
  final SangforAccountType type;
  final String server;
  final String username;
  final String password;
  final String loginDomain;
  final bool allowUnverifiedCertificates;

  String get displayLabel => label.isEmpty ? username : label;

  Uri? get serverUri {
    final uri = Uri.tryParse(server.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return null;
    }
    return uri;
  }

  bool get canConnect =>
      serverUri != null &&
      username.trim().isNotEmpty &&
      password.isNotEmpty &&
      (type != SangforAccountType.atrust || loginDomain.trim().isNotEmpty);

  SangforAccount copyWith({
    String? id,
    String? label,
    SangforAccountType? type,
    String? server,
    String? username,
    String? password,
    String? loginDomain,
    bool? allowUnverifiedCertificates,
  }) => SangforAccount(
    id: id ?? this.id,
    label: label ?? this.label,
    type: type ?? this.type,
    server: server ?? this.server,
    username: username ?? this.username,
    password: password ?? this.password,
    loginDomain: loginDomain ?? this.loginDomain,
    allowUnverifiedCertificates:
        allowUnverifiedCertificates ?? this.allowUnverifiedCertificates,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'type': type.name,
    'server': server,
    'username': username,
    'password': password,
    'loginDomain': loginDomain,
    'allowUnverifiedCertificates': allowUnverifiedCertificates,
  };
}

class SangforAccountsState {
  const SangforAccountsState({this.accounts = const [], this.currentAccountId});

  final List<SangforAccount> accounts;
  final String? currentAccountId;

  SangforAccount? get currentAccount {
    for (final account in accounts) {
      if (account.id == currentAccountId) return account;
    }
    return null;
  }

  SangforAccountsState copyWith({
    List<SangforAccount>? accounts,
    Object? currentAccountId = _unchanged,
  }) => SangforAccountsState(
    accounts: accounts ?? this.accounts,
    currentAccountId: identical(currentAccountId, _unchanged)
        ? this.currentAccountId
        : currentAccountId as String?,
  );
}

const _unchanged = Object();

enum SangforWorkState {
  disconnected,
  connecting,
  connected,
  disconnecting,
  error,
}

class SangforRuntimeSnapshot {
  const SangforRuntimeSnapshot({
    this.state = SangforWorkState.disconnected,
    this.accountId,
    this.virtualAddress,
    this.proxyPort,
    this.routeCount = 0,
    this.error,
  });

  final SangforWorkState state;
  final String? accountId;
  final String? virtualAddress;
  final int? proxyPort;
  final int routeCount;
  final String? error;

  bool get isConnected => state == SangforWorkState.connected;
  bool get isBusy =>
      state == SangforWorkState.connecting ||
      state == SangforWorkState.disconnecting;

  SangforRuntimeSnapshot copyWith({
    SangforWorkState? state,
    Object? accountId = _unchanged,
    Object? virtualAddress = _unchanged,
    Object? proxyPort = _unchanged,
    int? routeCount,
    Object? error = _unchanged,
  }) => SangforRuntimeSnapshot(
    state: state ?? this.state,
    accountId: identical(accountId, _unchanged)
        ? this.accountId
        : accountId as String?,
    virtualAddress: identical(virtualAddress, _unchanged)
        ? this.virtualAddress
        : virtualAddress as String?,
    proxyPort: identical(proxyPort, _unchanged)
        ? this.proxyPort
        : proxyPort as int?,
    routeCount: routeCount ?? this.routeCount,
    error: identical(error, _unchanged) ? this.error : error as String?,
  );
}
