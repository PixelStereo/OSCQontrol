import 'dart:async';
import 'dart:convert';
import 'dart:io';

class OscParameter {
  const OscParameter({
    required this.address,
    required this.name,
    required this.type,
    required this.access,
    required this.value,
    required this.minimum,
    required this.maximum,
    required this.choices,
  });

  final String address;
  final String name;
  final String type;
  final int access;
  final Object? value;
  final double minimum;
  final double maximum;
  final List<String> choices;

  bool get isWritable => (access & 2) != 0;
  bool get isReadable => (access & 1) != 0;
}

class OscDeviceInfo {
  const OscDeviceInfo({
    required this.name,
    required this.oscPort,
    required this.webSocketPort,
    required this.supportsListen,
    required this.parameters,
  });

  final String name;
  final int oscPort;
  final int webSocketPort;
  final bool supportsListen;
  final List<OscParameter> parameters;
}

class OscQueryClient {
  OscQueryClient() : _http = HttpClient()..connectionTimeout = const Duration(seconds: 4);

  final HttpClient _http;

  Future<OscDeviceInfo> loadNamespace(String host, int httpPort) async {
    final info = await _getJson(_uri(host, httpPort, '/', 'HOST_INFO'));
    final root = await _getJson(_uri(host, httpPort, '/', null));
    final extensions = info['EXTENSIONS'];
    final hostName = (info['NAME'] ?? '').toString();
    final oscPort = _toInt(info['OSC_PORT']) ?? httpPort;
    final wsPort = _toInt(info['WS_PORT']) ?? httpPort;

    return OscDeviceInfo(
      name: hostName,
      oscPort: oscPort,
      webSocketPort: wsPort,
      supportsListen: extensions is Map && extensions['LISTEN'] == true,
      parameters: flattenNamespace(root),
    );
  }

  Future<Object?> readValue(String host, int httpPort, String address) async {
    final result = await _getJson(_uri(host, httpPort, address, 'VALUE'));
    final value = result['VALUE'];
    return value is List && value.isNotEmpty ? value.first : value;
  }

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
    final request = await _http.getUrl(uri).timeout(const Duration(seconds: 4));
    request.headers.accept.add(ContentType.json.mimeType);
    final response = await request.close().timeout(const Duration(seconds: 5));
    final body = await utf8.decoder.bind(response).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('OSCQuery returned HTTP ${response.statusCode}', uri: uri);
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('OSCQuery response was not a JSON object');
    }
    return decoded;
  }

  Uri _uri(String host, int port, String path, String? query) => Uri(
        scheme: 'http',
        host: host.replaceAll(RegExp(r'^\[|\]$'), ''),
        port: port,
        path: path,
        query: query,
      );

  static List<OscParameter> flattenNamespace(Map<String, dynamic> root) {
    final found = <OscParameter>[];

    void visit(Object? rawNode, String fallback) {
      if (rawNode is! Map<String, dynamic>) return;
      final address = (rawNode['FULL_PATH'] ?? fallback).toString();
      final type = (rawNode['TYPE'] ?? '').toString();
      final access = _toInt(rawNode['ACCESS']) ?? 3;
      final rawRange = rawNode['RANGE'];
      final range = rawRange is List && rawRange.isNotEmpty
          ? rawRange.first
          : rawRange;
      final rangeMap = range is Map<String, dynamic> ? range : const <String, dynamic>{};
      final rawChoices = rangeMap['VALS'];
      final choices = rawChoices is List ? rawChoices.map((value) => value.toString()).toList() : <String>[];
      final scalar = const {'f', 'i', 'T', 'F'}.contains(type);
      final choice = type == 's' && choices.isNotEmpty;
      final contents = rawNode['CONTENTS'];

      if ((scalar || choice) && contents is! Map && (access & 2) != 0) {
        final rawValue = rawNode['VALUE'];
        final value = rawValue is List && rawValue.isNotEmpty ? rawValue.first : rawValue;
        final minimum = choice ? 0.0 : _toDouble(rangeMap['MIN']) ?? 0.0;
        final requestedMaximum = choice
            ? (choices.length - 1).toDouble()
            : _toDouble(rangeMap['MAX']) ?? 1.0;
        final maximum = requestedMaximum > minimum ? requestedMaximum : minimum + 1.0;
        found.add(OscParameter(
          address: address,
          name: (rawNode['DESCRIPTION'] ?? address.split('/').where((part) => part.isNotEmpty).lastOrNull ?? address).toString(),
          type: type,
          access: access,
          value: value,
          minimum: minimum,
          maximum: maximum,
          choices: choices,
        ));
      }

      if (contents is Map<String, dynamic>) {
        for (final entry in contents.entries) {
          final childPath = address == '/' ? '/${entry.key}' : '$address/${entry.key}';
          visit(entry.value, childPath);
        }
      }
    }

    visit(root, '/');
    return found;
  }

  static int? _toInt(Object? value) => value is num ? value.toInt() : int.tryParse('$value');
  static double? _toDouble(Object? value) => value is num ? value.toDouble() : double.tryParse('$value');

  void close() => _http.close(force: true);
}
