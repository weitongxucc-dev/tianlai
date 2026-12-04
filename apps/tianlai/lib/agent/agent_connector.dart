enum AgentConnectorStatus {
  disconnected,
  connected,
  expired,
  revoked,
  unavailable,
}

typedef AgentConnectorScope = ({
  String id,
  String label,
  String? account,
  DateTime? expiresAt,
});

typedef AgentConnectorSource = ({
  String id,
  String title,
  String locator,
  String content,
  DateTime updatedAt,
  bool valid,
});

abstract interface class AgentReadOnlyConnector {
  String get id;
  String get name;
  AgentConnectorStatus get status;
  List<AgentConnectorScope> get scopes;

  Future<List<AgentConnectorSource>> search(String query);

  Future<void> revoke();
}

/// Boundary fixture for local tests. It models scope and invalidation without
/// pretending to be an external account or connector.
class InMemoryReadOnlyConnector implements AgentReadOnlyConnector {
  InMemoryReadOnlyConnector({
    required this.id,
    required this.name,
    required this.scopes,
    required List<AgentConnectorSource> sources,
  }) : _sources = sources;

  @override
  final String id;
  @override
  final String name;
  @override
  final List<AgentConnectorScope> scopes;
  final List<AgentConnectorSource> _sources;
  AgentConnectorStatus _status = AgentConnectorStatus.connected;

  @override
  AgentConnectorStatus get status => _status;

  @override
  Future<List<AgentConnectorSource>> search(String query) async {
    if (_status != AgentConnectorStatus.connected) return const [];
    final value = query.trim().toLowerCase();
    return [
      for (final source in _sources)
        if (source.valid && source.content.toLowerCase().contains(value))
          source,
    ];
  }

  @override
  Future<void> revoke() async {
    _status = AgentConnectorStatus.revoked;
  }

  void invalidate(String sourceId) {
    final index = _sources.indexWhere((source) => source.id == sourceId);
    if (index == -1) return;
    final source = _sources[index];
    _sources[index] = (
      id: source.id,
      title: source.title,
      locator: source.locator,
      content: source.content,
      updatedAt: source.updatedAt,
      valid: false,
    );
  }
}
