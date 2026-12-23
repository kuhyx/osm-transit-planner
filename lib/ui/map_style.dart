import 'package:vector_tile_renderer/vector_tile_renderer.dart';

/// The source of all layers.
const mapSource = 'map';

typedef _Json = Map<String, Object>;

/// How the downloaded map looks: the colours of openstreetmap.org, so that it
/// is not a different map when the network goes away. The layers are those of
/// https://docs.protomaps.com/basemaps/layers.
Theme offlineTheme() => ThemeReader().read({
  'version': 8,
  'sources': {
    mapSource: {'type': 'vector'},
  },
  'layers': [
    {
      'id': 'background',
      'type': 'background',
      'paint': {'background-color': '#f2efe9'},
    },
    for (final MapEntry(key: color, value: kinds) in _land.entries)
      _fill('landuse', color, _kind(kinds)),
    _fill('water', '#aad3df', _shape('Polygon')),
    _line('water', '#aad3df', _shape('LineString'), {12: 1, 16: 4}),
    _fill('landuse', '#bbbbcc', _kind(['runway', 'taxiway', 'apron'])),
    {
      ..._fill('buildings', '#d9d0c9', _shape('Polygon')),
      'minzoom': 13,
      'paint': {'fill-color': '#d9d0c9', 'fill-outline-color': '#c4b6ab'},
    },
    _line('roads', '#fa8072', _kind(['path']), {14: 0.5, 17: 2}, dash: [3, 2]),
    // First all edges, then all roads, so that crossings stay open.
    for (final (_, edge, kinds, widths) in _roads)
      _line('roads', edge, _detail(kinds), _wider(widths)),
    for (final (color, _, kinds, widths) in _roads)
      _line('roads', color, _detail(kinds), widths),
    _line('roads', '#777777', _kind(['rail']), {9: 0.6, 16: 2}),
    _line('boundaries', '#a77bb0', null, {8: 0.8, 14: 1.5}, dash: [4, 3]),
    _label('roads', '#333333', 14, 11, along: true),
    _label(
      'water',
      '#4d80b3',
      13,
      11,
      along: true,
      filter: _shape('LineString'),
    ),
    _label('pois', '#0b5ed7', 15, 10, filter: _kind(_stops)),
    _label('pois', '#734a08', 16, 10, filter: _kind(_sights)),
    _label('places', '#444444', 12, 12, filter: _kind(_quarters)),
    _label('places', '#222222', 7, 14, filter: _kind(['locality'])),
  ],
});

const _land = {
  '#e0dfdf': ['residential'],
  '#ebdbe8': ['industrial', 'railway'],
  '#f2dad9': ['commercial', 'retail'],
  '#eef0d5': ['farmland', 'orchard', 'farmyard'],
  '#ffffe5': ['school', 'university', 'college', 'hospital', 'kindergarten'],
  '#cdebb0': ['grass', 'grassland', 'meadow', 'allotments', 'village_green'],
  '#c8d7ab': ['scrub', 'wetland', 'golf_course'],
  '#c8facc': ['park', 'garden', 'recreation_ground', 'zoo'],
  '#add19e': ['forest', 'wood', 'nature_reserve'],
  '#aacbaf': ['cemetery'],
  '#aae0cb': ['pitch', 'playground', 'stadium'],
  '#f5e9c6': ['sand', 'beach'],
  '#dddde8': ['pedestrian', 'platform'],
};

const _stops = ['station', 'tram_stop', 'bus_stop', 'halt'];
const _sights = [
  'museum',
  'theatre',
  'attraction',
  'park',
  'mall',
  'hospital',
  'university',
  'stadium',
  'zoo',
];
const _quarters = ['neighbourhood', 'macrohood'];

/// Fill, edge, kinds of road, and the width at some zooms.
const List<(String, String, List<String>, Map<int, num>)> _roads = [
  (
    '#ffffff',
    '#bbbbbb',
    [
      'residential',
      'unclassified',
      'living_street',
      'service',
      'pedestrian',
      'tertiary_link',
    ],
    {12: 0.4, 14: 2, 16: 6},
  ),
  ('#ffffff', '#8f8f8f', ['tertiary'], {11: 0.8, 14: 4, 16: 9}),
  (
    '#f7fabf',
    '#707d05',
    ['secondary', 'secondary_link'],
    {9: 0.8, 14: 5, 16: 11},
  ),
  ('#fcd6a4', '#a06b00', ['primary', 'primary_link'], {8: 0.8, 14: 5, 16: 12}),
  ('#f9b29c', '#c84e2f', ['trunk', 'trunk_link'], {7: 1, 14: 6, 16: 13}),
  ('#e892a2', '#dc2a67', ['motorway', 'motorway_link'], {6: 1, 14: 6, 16: 13}),
];

/// What is not written in our letters gets a name that is, where there is one.
const List<Object> _name = [
  'case',
  ['has', 'script'],
  [
    'coalesce',
    ['get', 'name:pl'],
    ['get', 'name:en'],
    ['get', 'name'],
  ],
  ['get', 'name'],
];

Map<int, num> _wider(Map<int, num> widths) =>
    widths.map((zoom, width) => MapEntry(zoom, width + 1.2));

List<Object> _kind(List<String> kinds) => ['in', 'kind', ...kinds];
List<Object> _detail(List<String> kinds) => ['in', 'kind_detail', ...kinds];
List<Object> _shape(String type) => ['==', r'$type', type];

_Json _layer(String type, String layer, Object look, List<Object>? filter) => {
  'id': '$layer $look',
  'type': type,
  'source': mapSource,
  'source-layer': layer,
  'filter': ?filter,
};

_Json _fill(String layer, String color, List<Object>? filter) => {
  ..._layer('fill', layer, color, filter),
  'paint': {'fill-color': color},
};

_Json _line(
  String layer,
  String color,
  List<Object>? filter,
  Map<int, num> widths, {
  List<num>? dash,
}) => {
  ..._layer('line', layer, '$color $widths', filter),
  'minzoom': widths.keys.first,
  'layout': {'line-cap': 'round', 'line-join': 'round'},
  'paint': {
    'line-color': color,
    'line-width': [
      'interpolate',
      ['linear'],
      ['zoom'],
      for (final MapEntry(:key, :value) in widths.entries) ...[key, value],
    ],
    'line-dasharray': ?dash,
  },
};

_Json _label(
  String layer,
  String color,
  int zoom,
  num size, {
  bool along = false,
  List<Object>? filter,
}) => {
  ..._layer('symbol', layer, color, filter),
  'minzoom': zoom,
  'layout': {
    'text-field': _name,
    'text-size': size,
    if (along) 'symbol-placement': 'line',
  },
  'paint': {
    'text-color': color,
    'text-halo-color': '#ffffff',
    'text-halo-width': 1.2,
  },
};
