import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'repository.dart';

const kReleasesUrl = 'https://github.com/GF3000/MiEncoder/releases/latest';
const _apiUrl = 'https://api.github.com/repos/GF3000/MiEncoder/releases/latest';

/// Versión publicada en GitHub más nueva que la instalada.
class AppUpdate {
  final String version;

  /// Descarga directa del APK, o la página de la versión si no lo lleva.
  final String url;
  const AppUpdate(this.version, this.url);
}

/// "v1.10.0" → [1, 10, 0]. null si no tiene ese formato.
List<int>? parseVersion(String v) {
  final m = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)(?:\+\d+)?$').firstMatch(v.trim());
  return m == null ? null : [for (var i = 1; i <= 3; i++) int.parse(m[i]!)];
}

/// ¿[candidate] es posterior a [installed]? false si alguna no se entiende.
bool isNewerVersion(String candidate, String installed) {
  final a = parseVersion(candidate), b = parseVersion(installed);
  if (a == null || b == null) return false;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

/// Busca versiones nuevas en GitHub, como mucho una vez por día natural.
///
/// El día se gasta cuando GitHub responde (aunque sea con un error). Sin
/// conexión no se gasta, para que una tablet que suele estar sin wifi lo
/// vuelva a intentar la próxima vez que se abra.
class UpdateService {
  final Repository repo;

  /// Versión instalada, p. ej. "1.3.0".
  final String installed;
  final DateTime Function() clock;
  final http.Client _client;
  bool _busy = false;

  /// Última versión nueva conocida (se recuerda entre arranques), o null.
  final available = ValueNotifier<AppUpdate?>(null);

  UpdateService({
    required this.repo,
    required this.installed,
    DateTime Function()? clock,
    http.Client? client,
  }) : clock = clock ?? DateTime.now,
       _client = client ?? http.Client();

  /// Recupera lo que se supo en la última consulta, sin usar la red.
  Future<void> init() async => _setAvailable(await repo.updateState());

  void _setAvailable(Map<String, Object?> s) {
    final v = s['version'], url = s['url'];
    available.value =
        v is String && url is String && isNewerVersion(v, installed)
        ? AppUpdate(v, url)
        : null;
  }

  /// Consulta GitHub si hoy no se ha hecho ya. Devuelve la versión nueva solo
  /// si se acaba de consultar, para no repetir el aviso el mismo día.
  Future<AppUpdate?> checkDaily() async {
    if (_busy) return null;
    _busy = true;
    try {
      final state = await repo.updateState();
      final now = clock();
      final today = '${now.year}-${now.month}-${now.day}';
      if (state['checkedOn'] == today) return null;

      final res = await _client
          .get(
            Uri.parse(_apiUrl),
            headers: {'Accept': 'application/vnd.github+json'},
          )
          .timeout(const Duration(seconds: 10));
      final checked = {...state, 'checkedOn': today};
      await repo.saveUpdateState(checked);
      if (res.statusCode != 200) return null;

      final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
      final latest = {
        ...checked,
        'version': (json['tag_name'] as String).replaceFirst('v', ''),
        'url': _downloadUrl(json),
      };
      await repo.saveUpdateState(latest);
      _setAvailable(latest);
      return available.value;
    } catch (e) {
      debugPrint('No se pudo buscar actualizaciones: $e');
      return null;
    } finally {
      _busy = false;
    }
  }

  static String _downloadUrl(Map json) {
    for (final a in (json['assets'] as List? ?? const [])) {
      if ((a['name'] as String).endsWith('.apk')) {
        return a['browser_download_url'] as String;
      }
    }
    return json['html_url'] as String? ?? kReleasesUrl;
  }
}
