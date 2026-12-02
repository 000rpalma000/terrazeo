import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';

import '../models/bar.dart';
import '../models/building_height.dart';
import '../models/geo.dart';
import '../models/partes_edificio.dart';
import '../models/indice_espacial.dart';
import '../models/shadow_map.dart';
import 'datos_lat41.dart';

/// Todo lo que hace falta de OSM en una zona: bares, edificios y espacio
/// público (calles, plazas, parques).
class ZonaOsm {
  final List<Bar> bares;

  /// Contornos de los edificios: "¿este punto cae dentro de un edificio?",
  /// fachadas y viento.
  final List<BuildingFootprint> edificios;

  /// Lo que proyecta sombra: los contornos, o sus partes con su altura
  /// (building:part) cuando las hay (ver [sombrasConPartes]).
  final List<BuildingFootprint> sombras;

  /// Geometrías por las que se puede estar de pie (para "mover al espacio
  /// abierto más cercano").
  final List<List<LatLng>> lineasPublicas;

  const ZonaOsm({
    required this.bares,
    required this.edificios,
    required this.sombras,
    required this.lineasPublicas,
  });

  static const vacia =
      ZonaOsm(bares: [], edificios: [], sombras: [], lineasPublicas: []);
}

/// Un bloque fijo de la rejilla (~555 × 550 m en Barcelona). Las zonas se
/// descargan y se guardan en caché por bloques, así que moverse un poco
/// reutiliza lo ya descargado en vez de pedir otra zona casi igual.
class Tesela {
  final int i; // fila (latitud)
  final int j; // columna (longitud)
  const Tesela(this.i, this.j);

  static const tamLat = 0.005;
  static const tamLon = 0.0066;

  factory Tesela.de(LatLng p) => Tesela(
        (p.latitude / tamLat).floor(),
        (p.longitude / tamLon).floor(),
      );

  String get clave => '${i}_$j';
  double get sur => i * tamLat;
  double get oeste => j * tamLon;
  double get norte => (i + 1) * tamLat;
  double get este => (j + 1) * tamLon;
  LatLng get centro => LatLng(sur + tamLat / 2, oeste + tamLon / 2);

  /// Teselas que cubren la caja [s,w]–[n,e].
  static List<Tesela> cubriendo(double s, double w, double n, double e) {
    final a = Tesela.de(LatLng(s, w)), b = Tesela.de(LatLng(n, e));
    return [
      for (var i = a.i; i <= b.i; i++)
        for (var j = a.j; j <= b.j; j++) Tesela(i, j),
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is Tesela && other.i == i && other.j == j;
  @override
  int get hashCode => Object.hash(i, j);
}

/// Locales empaquetados en la app (assets/data/bares.json, generado con
/// tool/datos/generar_teselas.py). Se pintan al instante, sin red.
class BaresEmpaquetados {
  final List<Bar> bares;

  /// Caja cubierta [s, w, n, e]. Fuera, los locales llegan con las
  /// cuadrículas de los datos propios.
  final List<double> bbox;
  final String generado;

  const BaresEmpaquetados(this.bares, this.bbox, this.generado);

  bool cubre(LatLng p) =>
      bbox.length == 4 &&
      p.latitude >= bbox[0] &&
      p.longitude >= bbox[1] &&
      p.latitude <= bbox[2] &&
      p.longitude <= bbox[3];

  /// La caja [s, w, n, e] cae entera dentro de lo empaquetado.
  bool cubreZona(double s, double w, double n, double e) =>
      bbox.length == 4 &&
      s >= bbox[0] &&
      w >= bbox[1] &&
      n <= bbox[2] &&
      e <= bbox[3];

  static Future<BaresEmpaquetados> cargar() async {
    try {
      final txt = await rootBundle.loadString('assets/data/bares.json');
      return await Isolate.run(() {
        final d = jsonDecode(txt) as Map<String, dynamic>;
        return BaresEmpaquetados(
          [
            for (final f in (d['bares'] as List))
              Bar.fromFila((f as List).cast<dynamic>()),
          ],
          [for (final v in (d['bbox'] as List)) (v as num).toDouble()],
          (d['generado'] ?? '').toString(),
        );
      });
    } catch (_) {
      return const BaresEmpaquetados([], [], '');
    }
  }
}

class OsmAreaService {
  OsmAreaService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  late final _datos = DatosLat41(_client, directorio: _cacheDir);

  /// Edificios y calles cambian poco: un mes de caché.
  static const Duration _ttlCache = Duration(days: 30);

  /// Versión del formato de caché: subirla invalida las cachés viejas.
  static const _versionCache = 'v3'; // v3: cuadrículas con building:part

  static const amenityBares =
      'bar|pub|cafe|restaurant|biergarten|fast_food|ice_cream';
  static const _viasPublicas =
      'footway|path|pedestrian|living_street|steps|residential|service|'
      'unclassified|tertiary|secondary|track|road|cycleway';

  /// Carga [teselas]: primero las guardadas en disco y después las que
  /// falten de los datos propios (ver [descargarTeselas]). Si la red falla, las que faltan no
  /// aparecen en el resultado. Lanza solo si no se pudo cargar ninguna.
  Future<Map<Tesela, ZonaOsm>> cargarTeselas(List<Tesela> teselas) async {
    final res = await leerGuardadas(teselas);
    final faltan = [
      for (final t in teselas)
        if (!res.containsKey(t)) t,
    ];
    if (faltan.isEmpty) return res;
    try {
      res.addAll(await descargarTeselas(faltan));
    } catch (_) {
      if (res.isEmpty) rethrow;
    }
    return res;
  }

  /// Las [teselas] que hay guardadas en disco y no han caducado. No usa la
  /// red: es rápido y sirve para pintar lo conocido mientras llega el resto.
  /// Todas se procesan en un mismo isolate (arrancar uno por tesela cuesta
  /// más de lo que se gana).
  Future<Map<Tesela, ZonaOsm>> leerGuardadas(List<Tesela> teselas) async {
    final dir = await _cacheDir();
    if (dir == null) return {};
    final vigentes = <Tesela>[];
    for (final t in teselas) {
      final f = _fichero(dir, t);
      try {
        if (!await f.exists()) continue;
        final edad = DateTime.now().difference(await f.lastModified());
        if (edad < _ttlCache) vigentes.add(t);
      } catch (_) {}
    }
    if (vigentes.isEmpty) return {};
    final zonas =
        await _leerTeselas([for (final t in vigentes) _fichero(dir, t).path]);
    return {
      for (var k = 0; k < vigentes.length; k++)
        if (zonas[k] != null) vigentes[k]: zonas[k]!,
    };
  }

  /// Lee y procesa teselas guardadas en otro isolate (`null` si alguna está
  /// dañada). Es estática a propósito: así el cierre que viaja al isolate solo
  /// lleva las rutas (un método de instancia arrastraría el servicio y su
  /// cliente HTTP, que no se pueden enviar).
  static Future<List<ZonaOsm?>> _leerTeselas(List<String> rutas) =>
      Isolate.run(() => [
            for (final ruta in rutas)
              () {
                try {
                  return _parsearElementos(
                      jsonDecode(File(ruta).readAsStringSync()));
                } catch (_) {
                  return null;
                }
              }(),
          ]);

  /// Descarga [faltan] de los datos propios (`data.lat41lab.com`, ver
  /// `tool/datos/README.md`) y las guarda en disco. Ya no se usa Overpass.
  ///
  /// Las que quedan fuera de las ciudades cubiertas vuelven vacías (sin
  /// edificios ni locales; la pantalla avisa de que allí no hay datos) y no
  /// se guardan: si se añade esa ciudad, llegarán solas. Lanza si no hay
  /// manifiesto (sin red la primera vez) o si no llega ninguna de las
  /// cubiertas; las que fallen se vuelven a pedir en el siguiente movimiento.
  Future<Map<Tesela, ZonaOsm>> descargarTeselas(List<Tesela> faltan) async {
    if (faltan.isEmpty) return {};
    final m = await _datos.manifiesto();
    if (m == null) throw const HttpException('lat41: sin manifiesto');
    final propias = [
      for (final t in faltan)
        if (m.cubre(t.i, t.j)) t,
    ];
    final res = <Tesela, ZonaOsm>{
      for (final t in faltan)
        if (!m.cubre(t.i, t.j)) t: ZonaOsm.vacia,
    };
    if (propias.isEmpty) return res;
    final bajadas = await _descargarPropias(propias, m);
    if (bajadas.isEmpty) {
      throw const HttpException('lat41: no ha llegado ninguna cuadrícula');
    }
    return res..addAll(bajadas);
  }

  /// Vías que cuentan como espacio público.
  static final _viasPublicasSet = _viasPublicas.split('|').toSet();

  /// Cuadrículas de los datos propios, en paralelo. Las que fallan no
  /// aparecen en el resultado.
  Future<Map<Tesela, ZonaOsm>> _descargarPropias(
      List<Tesela> ts, Manifiesto m) async {
    final dir = await _cacheDir();
    final res = <Tesela, ZonaOsm>{};
    final cron = Stopwatch()..start();
    await Future.wait([
      for (final t in ts)
        () async {
          try {
            final cuerpo = m.vacia(t.i, t.j) ? null : await _datos.cuadricula(t.clave);
            final (json, zona) = await _convertirEnIsolate(cuerpo);
            res[t] = zona;
            if (dir != null) {
              try {
                await _fichero(dir, t).writeAsString(json);
              } catch (_) {}
            }
          } catch (e) {
            debugPrint('[lat41] ${t.clave}: $e');
          }
        }(),
    ]);
    debugPrint('[lat41] ${res.length}/${ts.length} cuadrículas en '
        '${cron.elapsedMilliseconds} ms');
    return res;
  }

  /// Convierte una cuadrícula propia (o una vacía, con `null`) al formato
  /// de elementos de OSM (`DatosLat41.aElementos`), la procesa y devuelve también el JSON para la caché.
  static Future<(String, ZonaOsm)> _convertirEnIsolate(String? cuerpo) =>
      Isolate.run(() {
        final els = cuerpo == null
            ? const <Map<String, dynamic>>[]
            : DatosLat41.aElementos(cuerpo, vias: _viasPublicasSet);
        return (jsonEncode(els), _parsearElementos(els));
      });

  /// Si [p] cae dentro de un edificio, devuelve el punto público más cercano
  /// (≤ [maxM] m). Si no está sobre un edificio, devuelve [p] (mismo objeto).
  /// `null` si está en un edificio y no hay espacio público cerca.
  ///
  /// Barato: proyecta [p] sobre cada segmento de vía (con descarte por caja
  /// envolvente), sin muestrear.
  static LatLng? ajustarAEspacioPublico(
    LatLng p,
    List<BuildingFootprint> edificios,
    List<List<LatLng>> lineas, {
    double maxM = 60,
  }) {
    return ajustarConIndices(
        p, IndiceEdificios(edificios), IndiceSegmentos(lineas),
        maxM: maxM);
  }

  /// Igual que [ajustarAEspacioPublico] pero con los edificios y las vías ya
  /// indexados: solo mira lo que hay en las celdas de alrededor de [p], en vez
  /// de recorrerlo todo por cada punto.
  static LatLng? ajustarConIndices(
    LatLng p,
    IndiceEdificios edificios,
    IndiceSegmentos vias, {
    double maxM = 60,
  }) {
    if (!edificios.dentroDeAlguno(p)) return p;
    LatLng? mejor;
    var mejorD = maxM;
    for (final (a, b) in vias.cerca(p, maxM)) {
      final c = Geo.puntoMasCercanoEnSegmento(p, a, b);
      final d = Geo.distancia(p, c);
      if (d < mejorD && !edificios.dentroDeAlguno(c)) {
        mejorD = d;
        mejor = c;
      }
    }
    return mejor;
  }

  // --- Parseo (se ejecuta en un isolate) ----------------------------------

  static final _reBares = RegExp('^($amenityBares)\$');

  /// El mismo procesado que usa la app, para las pruebas con datos reales.
  @visibleForTesting
  static ZonaOsm parsearParaPruebas(List<dynamic> elementos) =>
      _parsearElementos(elementos);

  static ZonaOsm _parsearElementos(List<dynamic> elements) {
    final bares = <Bar>[];
    final edificiosCrudos = <Crudo>[];
    final partesCrudas = <Crudo>[];
    final lineas = <List<LatLng>>[];

    for (final raw in elements) {
      final el = (raw as Map).cast<String, dynamic>();
      final tags = (el['tags'] as Map?)?.cast<String, dynamic>() ?? const {};

      final amenity = (tags['amenity'] ?? '').toString();
      if (_reBares.hasMatch(amenity)) {
        final tieneCoord = el['lat'] != null ||
            (el['center'] is Map && el['center']['lat'] != null);
        if (tieneCoord) {
          try {
            bares.add(Bar.fromOverpass(el));
          } catch (_) {}
        }
        continue;
      }

      if (el['type'] != 'way') continue;
      final geom = (el['geometry'] as List?)?.cast<Map>();
      if (geom == null || geom.length < 2) continue;
      final pts = [
        for (final g in geom)
          LatLng((g['lat'] as num).toDouble(), (g['lon'] as num).toDouble()),
      ];

      if (tags.containsKey('building')) {
        if (pts.length >= 3) edificiosCrudos.add((ring: pts, tags: tags));
      } else if (tags.containsKey('building:part')) {
        // Partes con su altura (datos propios); nunca son espacio público.
        if (pts.length >= 3 &&
            (tags.containsKey('height') || tags.containsKey('building:levels'))) {
          partesCrudas.add((ring: pts, tags: tags));
        }
      } else {
        lineas.add(pts);
      }
    }

    final estimador = BuildingHeightEstimator()
      ..calibrar(edificiosCrudos.map((e) => e.tags));
    final edificios = [
      for (final e in edificiosCrudos)
        BuildingFootprint(ring: e.ring, heightM: estimador.estimar(e.tags)),
    ];

    return ZonaOsm(
        bares: bares,
        edificios: edificios,
        sombras: sombrasConPartes(edificiosCrudos, partesCrudas, estimador),
        lineasPublicas: lineas);
  }

  // --- Caché en disco ---------------------------------------------------

  Directory? _dirCache;

  Future<Directory?> _cacheDir() async {
    if (_dirCache != null) return _dirCache;
    try {
      final base = await getApplicationSupportDirectory();
      final d = Directory('${base.path}/overpass_cache');
      if (!await d.exists()) await d.create(recursive: true);
      // Borra cachés de formatos anteriores (zonas circulares, v1…).
      unawaited(d
          .list()
          .where((f) {
            final n = f.path.split('/').last;
            // El manifiesto de los datos propios vive aquí también.
            return !n.startsWith('t$_versionCache') && !n.startsWith('lat41_');
          })
          .forEach((f) => f.delete().catchError((_) => f))
          .catchError((_) {}));
      return _dirCache = d;
    } catch (_) {
      return null;
    }
  }

  File _fichero(Directory dir, Tesela t) =>
      File('${dir.path}/t${_versionCache}_${t.clave}.json');

  void dispose() => _client.close();
}
