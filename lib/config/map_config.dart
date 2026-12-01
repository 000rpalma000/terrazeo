import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart'
    show Theme, ThemeReader;

/// Mapa de fondo: teselas vectoriales de **OpenFreeMap** (gratis, sin clave
/// ni límite de peticiones; https://openfreemap.org), pintadas por
/// `vector_map_tiles` dentro de `flutter_map`, debajo de las capas propias.
///
/// * **Estilo:** Positron de OpenFreeMap, guardado en la app
///   (`assets/map/estilo_mapa.json`, sin iconos ni el relieve de zoom bajo).
///   Así el aspecto no depende de la red y no cambia sin que lo sepamos.
/// * **Teselas:** la URL lleva la versión semanal del planeta
///   (`…/planet/20261122_124456_pt/{z}/{x}/{y}.pbf`). Se lee del TileJSON
///   de OpenFreeMap como mucho una vez al día y se guarda; sin red se usa la
///   guardada y, si no hay ninguna, [_teselasRespaldo].
/// * **Caché:** cada tesela se guarda en el teléfono 30 días (como mucho
///   200 MB, en la carpeta de caché del sistema). La clave no incluye la versión, así que un cambio de versión
///   no tira la caché.
class MapConfig {
  /// Identificador de la app para la cabecera User-Agent de las teselas.
  static const userAgent = 'com.lat41lab.terrazeo';

  /// Atribución que exige OpenFreeMap (va delante de la de OpenStreetMap).
  static const atribucionTeselas = '© OpenFreeMap © OpenMapTiles';

  static const _tileJson = 'https://tiles.openfreemap.org/planet';
  static const _teselasRespaldo =
      'https://tiles.openfreemap.org/planet/20261122_124456_pt/{z}/{x}/{y}.pbf';
  static const _vigenciaTileJson = Duration(days: 1);
  static const _cabeceras = {'User-Agent': userAgent};

  static Future<_Fondo>? _fondo;

  /// Capa del mapa de fondo, para poner la primera en `FlutterMap.children`.
  /// Mientras se lee el estilo (unos milisegundos) se ve el color de fondo.
  static Widget capaFondo() => FutureBuilder<_Fondo>(
        future: _fondo ??= _cargar()
          ..catchError((Object e) {
            _fondo = null; // se reintenta en la próxima construcción
            throw e;
          }),
        builder: (context, snap) {
          final f = snap.data;
          if (f == null) return const SizedBox.shrink();
          return VectorTileLayer(
            theme: f.tema,
            tileProviders: TileProviders({
              'openmaptiles': NetworkVectorTileProvider(
                urlTemplate: f.urlTeselas,
                httpHeaders: _cabeceras,
                maximumZoom: 14,
              ),
            }),
            fileCacheTtl: const Duration(days: 30),
            fileCacheMaximumSizeInBytes: 200 * 1000 * 1000,
            maximumZoom: 20,
          );
        },
      );

  static Future<_Fondo> _cargar() async {
    _borrarCacheAntigua();
    final estilo = jsonDecode(
        await rootBundle.loadString('assets/map/estilo_mapa.json'));
    final tema = ThemeReader().read(estilo as Map<String, dynamic>);
    return _Fondo(tema, await _urlTeselas());
  }

  /// Hasta la 1.0.0 el mapa eran imágenes de MapTiler guardadas por
  /// flutter_map en `fm_cache` (hasta 200 MB). Ya no se usan: se borran.
  static void _borrarCacheAntigua() async {
    try {
      final d = Directory(
          '${(await getApplicationCacheDirectory()).path}/fm_cache');
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
  }

  /// Plantilla de URL de las teselas, del TileJSON (guardado o de la red).
  static Future<String> _urlTeselas() async {
    File? f;
    String? guardada;
    try {
      f = File('${(await getApplicationSupportDirectory()).path}/'
          'openfreemap_tilejson.json');
      if (await f.exists()) {
        guardada = _plantilla(await f.readAsString());
        if (guardada != null &&
            DateTime.now().difference(await f.lastModified()) <
                _vigenciaTileJson) {
          return guardada;
        }
      }
    } catch (_) {}
    try {
      final r = await http
          .get(Uri.parse(_tileJson), headers: _cabeceras)
          .timeout(const Duration(seconds: 8));
      final nueva = r.statusCode == 200 ? _plantilla(r.body) : null;
      if (nueva != null) {
        try {
          await f?.writeAsString(r.body);
        } catch (_) {}
        return nueva;
      }
      debugPrint('[mapa] TileJSON: HTTP ${r.statusCode}');
    } catch (e) {
      debugPrint('[mapa] TileJSON no disponible: $e');
    }
    return guardada ?? _teselasRespaldo;
  }

  static String? _plantilla(String tileJson) {
    try {
      final t = (jsonDecode(tileJson) as Map)['tiles'] as List;
      final u = t.first as String;
      return u.startsWith('https://') ? u : null;
    } catch (_) {
      return null;
    }
  }
}

class _Fondo {
  _Fondo(this.tema, this.urlTeselas);
  final Theme tema;
  final String urlTeselas;
}
