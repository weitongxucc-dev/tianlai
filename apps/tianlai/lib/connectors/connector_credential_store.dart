import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

import 'connector_contract.dart';

abstract interface class ConnectorCredentialStore {
  Future<Map<String, String>?> read(String connectorId);

  /// Replaces the credential set for this ID.
  Future<void> write(String connectorId, Map<String, String> secrets);

  /// Removes the credential set; deleting a missing ID is a no-op.
  Future<void> delete(String connectorId);
}

/// For tests and explicitly ephemeral sessions, never a device-store fallback.
class InMemoryConnectorCredentialStore implements ConnectorCredentialStore {
  final _secrets = <String, Map<String, String>>{};

  @override
  Future<Map<String, String>?> read(String connectorId) async =>
      _secrets[connectorId];

  @override
  Future<void> write(String connectorId, Map<String, String> secrets) async {
    _secrets[connectorId] = Map.unmodifiable(secrets);
  }

  @override
  Future<void> delete(String connectorId) async {
    _secrets.remove(connectorId);
  }
}

/// Android Keystore bridge. Missing/failed native storage fails closed.
/// Native methods: read({connectorId}), write({connectorId, secrets}), and
/// delete({connectorId}). Native read must return null or a string-to-string map.
class DeviceConnectorCredentialStore implements ConnectorCredentialStore {
  const DeviceConnectorCredentialStore({
    this.archiveScope,
    MethodChannel channel = const MethodChannel(
      'app.yanzhen.tianlai/connector_credentials',
    ),
  }) : _channel = channel;

  final MethodChannel _channel;
  final String? archiveScope;

  String _storageId(String connectorId) {
    if (archiveScope == null) return connectorId;
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(connectorId)) {
      throw const ConnectorFailure('连接器标识无效。');
    }
    final bytes = utf8.encode(jsonEncode([archiveScope, connectorId]));
    return 'account_${sha256.convert(bytes)}';
  }

  @override
  Future<Map<String, String>?> read(String connectorId) async {
    final value = await _invoke<Object>('read', {
      'connectorId': _storageId(connectorId),
    });
    if (value == null) return null;
    if (value is! Map ||
        value.entries.any(
          (entry) => entry.key is! String || entry.value is! String,
        )) {
      throw const ConnectorFailure('设备安全存储返回了无效的凭据格式。');
    }
    return Map<String, String>.unmodifiable(value);
  }

  @override
  Future<void> write(String connectorId, Map<String, String> secrets) =>
      _invoke<void>('write', {
        'connectorId': _storageId(connectorId),
        'secrets': secrets,
      });

  @override
  Future<void> delete(String connectorId) =>
      _invoke<void>('delete', {'connectorId': _storageId(connectorId)});

  Future<T?> _invoke<T>(String method, Map<String, Object> arguments) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      throw const ConnectorFailure('此设备未接入连接器安全存储。');
    } on PlatformException catch (error) {
      // Native error details may echo sensitive inputs.
      if (error.code == 'invalid_connector_id') {
        throw const ConnectorFailure('连接器标识无效。');
      }
      throw const ConnectorFailure('连接器设备安全存储操作失败。');
    }
  }
}
