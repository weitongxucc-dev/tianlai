import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'connector_contract.dart';
import 'connector_registry.dart';

const todoClientId = String.fromEnvironment('TIANLAI_TODO_CLIENT_ID');
const _scope =
    'openid profile offline_access https://graph.microsoft.com/Tasks.Read';
const _invalid = ConnectorFailure('无法核对 Microsoft To Do 返回的内容。');
const _lists = '/v1.0/me/todo/lists';
typedef TodoRequest =
    Future<({int status, Map body})> Function(
      Uri uri, {
      String? bearer,
      Map<String, String>? form,
    });

String _str(Object? value, {int limit = 1024}) {
  if (value is! String ||
      value.trim().isEmpty ||
      value.length > limit ||
      value.contains(RegExp(r'[\x00-\x1F]'))) {
    throw _invalid;
  }
  return value.trim();
}

class TodoSession {
  TodoSession({this.request, this.clientId = todoClientId});
  final TodoRequest? request;
  final String clientId;
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  bool closed = false;
  void close() {
    closed = true;
    _http.close(force: true);
  }

  Future<({int status, Map body})> _send(
    Uri uri, {
    String? bearer,
    Map<String, String>? form,
  }) async {
    final req = await _http.openUrl(form == null ? 'GET' : 'POST', uri);
    req.followRedirects = false;
    if (form != null) {
      req.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
      );
      req.write(Uri(queryParameters: form).query);
    } else {
      req.headers.set('Authorization', 'Bearer $bearer');
    }
    final res = await req.close();
    if (res.statusCode != 200 && res.statusCode != 400) {
      return (status: res.statusCode, body: const {});
    }
    final bytes = <int>[];
    await for (final chunk in res) {
      if (bytes.length + chunk.length > 1024 * 1024) throw _invalid;
      bytes.addAll(chunk);
    }
    final json = jsonDecode(utf8.decode(bytes));
    if (json is! Map) throw _invalid;
    return (status: res.statusCode, body: json);
  }

  Future<Map> _call(
    Uri uri, {
    String? bearer,
    Map<String, String>? form,
  }) async {
    if (closed) throw const ConnectorRevoked();
    try {
      final r = await (request ?? _send)(
        uri,
        bearer: bearer,
        form: form,
      ).timeout(const Duration(seconds: 15));
      if (closed) throw const ConnectorRevoked();
      if (r.status == 429) throw const ConnectorRateLimited();
      if (r.status == 401 || r.status == 403) {
        throw const ConnectorAuthExpired();
      }
      if (r.status == 400 && form != null) {
        if (r.body['error'] == 'authorization_pending' ||
            r.body['error'] == 'slow_down') {
          return r.body;
        }
        if (r.body['error'] == 'authorization_declined') {
          throw const ConnectorFailure('已取消登录。');
        }
        throw const ConnectorAuthExpired();
      }
      if (r.status != 200) {
        throw const ConnectorFailure('Microsoft 服务暂不可用，请稍后再试。');
      }
      return r.body;
    } on FormatException {
      throw _invalid;
    } on TimeoutException {
      throw const ConnectorFailure('Microsoft 连接超时。');
    } on IOException {
      throw const ConnectorFailure('无法连接 Microsoft，请检查网络。');
    } on StateError {
      throw const ConnectorFailure('连接已中止。');
    }
  }

  Future<Map> _auth(String endpoint, Map<String, String> form) {
    if (clientId.isEmpty) {
      throw const ConnectorFailure('此构建尚未配置 Microsoft 应用 ID。');
    }
    return _call(
      Uri.https(
        'login.microsoftonline.com',
        '/consumers/oauth2/v2.0/$endpoint',
      ),
      form: {'client_id': clientId, ...form},
    );
  }

  Map<String, String> _credentials(Map data, [String? previous]) {
    final scopes = _str(data['scope'])
        .toLowerCase()
        .split(' ')
        .map((e) => e.replaceFirst('https://graph.microsoft.com/', ''))
        .toSet();
    if (!scopes.contains('tasks.read') ||
        scopes.difference({
          'tasks.read',
          'openid',
          'profile',
          'offline_access',
        }).isNotEmpty ||
        data['expires_in'] is! int ||
        data['expires_in'] <= 0) {
      throw const ConnectorAuthExpired();
    }
    return {
      'accessToken': _str(data['access_token'], limit: 32768),
      'refreshToken': _str(data['refresh_token'] ?? previous, limit: 32768),
      'expires':
          '${DateTime.now().millisecondsSinceEpoch + (data["expires_in"] as int) * 1000}',
    };
  }

  Future<({String account, Map<String, String> credentials})> login(
    void Function(String) showCode,
  ) async {
    final challenge = await _auth('devicecode', {'scope': _scope});
    final seconds = challenge['expires_in'];
    final interval = challenge['interval'] ?? 5;
    if (seconds is! int ||
        seconds < 1 ||
        seconds > 1800 ||
        interval is! int ||
        interval < 1 ||
        interval > 60) {
      throw _invalid;
    }
    final code = _str(challenge['device_code'], limit: 8192);
    final deadline = DateTime.now().add(Duration(seconds: seconds));
    showCode(_str(challenge['user_code'], limit: 32));
    var delay = interval;
    while (!closed && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(Duration(seconds: delay));
      if (closed || !DateTime.now().isBefore(deadline)) break;
      final data = await _auth('token', {
        'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
        'device_code': code,
      });
      if (data['error'] == 'authorization_pending') continue;
      if (data['error'] == 'slow_down') {
        delay += 5;
        continue;
      }
      final credentials = _credentials(data);
      // Display only. Access is always /me over Graph, never based on this label.
      try {
        final parts = _str(data['id_token'], limit: 32768).split('.');
        if (parts.length != 3) throw _invalid;
        final claims = jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
        );
        if (claims is! Map || claims['aud'] != clientId) throw _invalid;
        return (
          account: _str(
            claims['preferred_username'] ?? claims['name'],
            limit: 254,
          ),
          credentials: credentials,
        );
      } on FormatException {
        throw _invalid;
      }
    }
    throw const ConnectorFailure('登录已结束，请重新获取登录码。');
  }

  Future<Map<String, String>> refresh(String previous) async {
    final data = await _auth('token', {
      'grant_type': 'refresh_token',
      'refresh_token': previous,
      'scope': _scope,
    });
    return _credentials(data, previous);
  }

  Future<List<Map>> _pages(
    String path,
    String fields,
    String bearer, {
    Future<void> Function()? check,
  }) async {
    var url = Uri.https('graph.microsoft.com', path, {
      r'$select': fields,
      r'$top': '50',
    });
    final result = <Map>[];
    final visited = <Uri>{};
    for (var n = 0; n < 40; n++) {
      if (!visited.add(url)) throw _invalid;
      await check?.call();
      final data = await _call(url, bearer: bearer);
      final rows = data['value'];
      if (rows is! List ||
          rows.any((e) => e is! Map) ||
          result.length + rows.length > 2000) {
        throw _invalid;
      }
      result.addAll(rows.cast<Map>());
      final next = data['@odata.nextLink'];
      if (next == null) return result;
      final link = Uri.tryParse(_str(next, limit: 8192));
      if (link == null ||
          link.scheme != 'https' ||
          link.host != 'graph.microsoft.com' ||
          link.port != 443 ||
          link.userInfo.isNotEmpty ||
          link.hasFragment ||
          link.path != url.path ||
          link.queryParameters.keys.any(
            (k) => !const {
              r'$select',
              r'$top',
              r'$skip',
              r'$skiptoken',
            }.contains(k),
          ) ||
          link.queryParametersAll[r'$select']?.singleOrNull != fields) {
        throw _invalid;
      }
      url = link;
    }
    throw const ConnectorFailure('清单超过读取上限，请选择较小的清单。');
  }

  Future<Map<String, String>> lists(String bearer) async {
    final rows = await _pages(_lists, 'id,displayName', bearer);
    return {for (final r in rows) _str(r['id']): _str(r['displayName'])};
  }

  Future<List<ConnectorItem>> _tasks(
    String id,
    String list,
    String bearer,
    Future<void> Function() check,
  ) async {
    if (!RegExp(r'^[a-zA-Z0-9_=+-]{1,1024}$').hasMatch(list)) throw _invalid;
    final rows = await _pages(
      '$_lists/$list/tasks',
      'id,title,status,dueDateTime',
      bearer,
      check: check,
    );
    final now = DateTime.now();
    final items = <ConnectorItem>[];
    final ids = <String>{};
    for (final r in rows) {
      final key = _str(r['id']);
      final title = _str(r['title']);
      if (!ids.add(key) ||
          title.contains(bearer) ||
          key.contains(bearer) ||
          !const {
            'notStarted',
            'inProgress',
            'completed',
            'waitingOnOthers',
            'deferred',
          }.contains(r['status']) ||
          !r.containsKey('dueDateTime')) {
        throw _invalid;
      }
      final due = r['dueDateTime'];
      String? day;
      DateTime? at;
      if (due != null) {
        if (due is! Map) throw _invalid;
        final time = _str(due['dateTime']);
        final zone = _str(due['timeZone']);
        final local = DateTime.tryParse('${time}Z');
        if (!RegExp(
              r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d{1,7})?$',
            ).hasMatch(time) ||
            local == null ||
            local.toIso8601String().substring(0, 19) != time.substring(0, 19)) {
          throw _invalid;
        }
        if (time.substring(11).replaceAll(RegExp('[0:.]'), '').isEmpty) {
          day = time.substring(0, 10);
        } else {
          final offset = switch (zone) {
            'UTC' || 'Etc/UTC' => 0,
            'China Standard Time' || 'Asia/Shanghai' => 8,
            _ => throw const ConnectorFailure('清单包含暂不支持的时区，请在原应用核对。'),
          };
          at = local.subtract(Duration(hours: offset)).toLocal();
        }
      }
      items.add(
        ConnectorItem(
          connectorId: id,
          kind: ConnectorKind.microsoftTodo,
          externalId: key,
          title: title,
          completed: r['status'] == 'completed',
          dueDay: day,
          dueAt: at,
          excerpt: '',
          sourceUrl: Uri.https('to-do.office.com', '/tasks/'),
          fetchedAt: now,
        ),
      );
    }
    return items;
  }
}

class MicrosoftTodo {
  MicrosoftTodo(this.registry, this.id, {this.session});
  final ConnectorRegistry registry;
  final String id;
  final TodoSession? session;

  Future<List<ConnectorItem>> tasks() => registry.runRead<List<ConnectorItem>>(
    connectorId: id,
    action: ConnectorAuditAction.refreshTasks,
    query: '',
    resultCount: (items) => items.length,
    read: (account) async {
      final config = jsonDecode(account.configJson);
      if (account.kind != ConnectorKind.microsoftTodo ||
          account.permission != ConnectorPermission.readOnly ||
          config is! Map ||
          config['listId'] is! String) {
        throw _invalid;
      }
      final api = session ?? TodoSession();
      final stop = registry.revocations.where((v) => v == id).listen((_) {
        api.close();
      });
      try {
        var secrets = await registry.readCredentials(id);
        if (secrets == null) throw const ConnectorAuthExpired();
        if ((int.tryParse(secrets['expires'] ?? '') ?? 0) <=
            DateTime.now().millisecondsSinceEpoch + 60000) {
          final previous = secrets['refreshToken'];
          if (previous == null) throw const ConnectorAuthExpired();
          secrets = await api.refresh(previous);
          await registry.renew(id, secrets);
        }
        final token = secrets['accessToken'];
        if (token == null || token.isEmpty) throw const ConnectorAuthExpired();
        return await api._tasks(id, config['listId'], token, () async {
          await registry.requireActive(id);
        });
      } finally {
        api.close();
        await stop.cancel();
      }
    },
  );
}
