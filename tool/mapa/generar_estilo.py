"""Genera assets/map/estilo_mapa.json (Terrazeo y Alombra) a partir del
estilo Positron de OpenFreeMap, con los colores ajustados para parecerse al
"dataviz" de MapTiler que usaban las apps hasta la 1.0.0.

    curl -o /tmp/positron.json https://tiles.openfreemap.org/styles/positron
    python3 tool/mapa/generar_estilo.py /tmp/positron.json \
        assets/map/estilo_mapa.json ../ruta_sombra/assets/map/estilo_mapa.json

Cambios sobre Positron:
  * Sin iconos (escudos de carretera, aeropuertos, puntos de ciudad): la app
    no carga el sprite. Los textos se quedan.
  * Sin el relieve raster de zoom bajo (las apps empiezan en zoom 11).
  * Edificios algo más oscuros y con borde, parques verdes, agua azulada y
    calles blancas, como en el mapa anterior.
"""
import json
import sys

VERSION = '1'

QUITAR = {'highway-shield-non-us', 'highway-shield-us-interstate',
          'road_shield_us', 'airport'}

COLORES = {
    'background': {'background-color': 'rgb(240,240,238)'},
    'park': {'fill-color': 'rgb(214,232,204)'},
    'landcover_wood': {'fill-color': 'rgb(206,226,196)'},
    'water': {'fill-color': 'rgb(190,214,230)'},
    'waterway': {'line-color': 'rgb(190,214,230)'},
    'building': {'fill-color': 'rgb(224,224,221)',
                 'fill-outline-color': 'rgb(204,204,201)'},
    'highway_minor': {'line-color': '#ffffff', 'line-opacity': 1},
    'highway_path': {'line-color': '#fbfbfb'},
}

origen, *destinos = sys.argv[1:]
d = json.load(open(origen))
capas = []
for l in d['layers']:
    if l['id'] in QUITAR or l.get('source') == 'ne2_shaded':
        continue
    lay = l.get('layout', {})
    for k in ('icon-image', 'icon-size', 'icon-allow-overlap', 'icon-optional'):
        lay.pop(k, None)
    l.setdefault('paint', {}).update(COLORES.get(l['id'], {}))
    capas.append(l)
d['layers'] = capas
d['sources'] = {'openmaptiles': {'type': 'vector',
                                 'url': 'https://tiles.openfreemap.org/planet'}}
d.pop('sprite', None)
d['name'] = 'Positron (OpenFreeMap) para Lat41 Lab'
# La app guarda las teselas ya pintadas con el nombre "<id>-v<versión>":
# hay que subir VERSION en cada cambio de colores o capas, o se seguirán
# viendo las de antes hasta 30 días.
d['id'] = 'lat41'
d.setdefault('metadata', {})['version'] = VERSION
texto = json.dumps(d, separators=(',', ':'), ensure_ascii=False)
for f in destinos:
    open(f, 'w').write(texto)
print(f'{len(capas)} capas, {len(texto)} bytes')
