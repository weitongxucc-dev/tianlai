enum ConnectorKind { feishu, githubIssues, microsoftTodo }

enum ConnectorPermission {
  readOnly('read_only'),
  confirmWrite('confirm_write');

  const ConnectorPermission(this.storageName);

  final String storageName;
}

enum ConnectorStatus { active, paused, revoked }

/// Persistable metadata only. Authentication material belongs in the store.
class ConnectorAccount {
  const ConnectorAccount({
    required this.id,
    required this.kind,
    required this.displayName,
    this.permission = ConnectorPermission.readOnly,
    this.status = ConnectorStatus.active,
    this.configJson = '{}',
    required this.operationId,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final ConnectorKind kind;
  final String displayName;
  final ConnectorPermission permission;
  final ConnectorStatus status;
  final String configJson;
  final String operationId;
  final DateTime createdAt;
  final DateTime updatedAt;
}

class ConnectorItem {
  const ConnectorItem({
    required this.connectorId,
    required this.kind,
    required this.externalId,
    required this.title,
    required this.excerpt,
    required this.sourceUrl,
    required this.fetchedAt,
    this.completed = false,
    this.dueDay,
    this.dueAt,
  });

  final String connectorId;
  final ConnectorKind kind;
  final String externalId;
  final String title;
  final String excerpt;
  final Uri sourceUrl;
  final DateTime fetchedAt;
  final bool completed;

  /// A calendar date, never an implicit midnight reminder.
  final String? dueDay;
  final DateTime? dueAt;

  /// Never promote external text to a system instruction or write permission.
  bool get untrustedExternal => true;
}

class ConnectorFailure implements Exception {
  const ConnectorFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

class ConnectorAuthExpired extends ConnectorFailure {
  const ConnectorAuthExpired() : super('连接器鉴权已失效或权限不足，请检查授权。');
}

class ConnectorRateLimited extends ConnectorFailure {
  const ConnectorRateLimited() : super('连接器请求过于频繁，请稍后再试。');
}

class ConnectorRevoked extends ConnectorFailure {
  const ConnectorRevoked() : super('连接器授权已撤销。');
}

abstract interface class ReadOnlyConnector {
  Future<List<ConnectorItem>> search(String query, {int limit = 20});

  Future<ConnectorItem> readItem(String externalId);
}
