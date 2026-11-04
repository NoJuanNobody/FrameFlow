import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The OpenRouter key never goes into project files, logs, or exports.
abstract class SecretStore {
  Future<String?> readKey();
  Future<void> writeKey(String value);
  Future<void> deleteKey();
}

class MemorySecretStore implements SecretStore {
  String? value;

  @override
  Future<void> deleteKey() async => value = null;

  @override
  Future<String?> readKey() async => value;

  @override
  Future<void> writeKey(String value) async => this.value = value;
}

class SecureSecretStore implements SecretStore {
  SecureSecretStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
            aOptions: AndroidOptions(),
          );

  final FlutterSecureStorage _storage;
  static const _key = 'openrouter_api_key';

  @override
  Future<void> deleteKey() => _storage.delete(key: _key);

  @override
  Future<String?> readKey() => _storage.read(key: _key);

  @override
  Future<void> writeKey(String value) => _storage.write(key: _key, value: value);
}
