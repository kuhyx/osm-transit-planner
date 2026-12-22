import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/transitous.dart';

/// Finds Polish companies by name at their registered office. Few are on
/// OpenStreetMap; the state register (KRS) has all, but no positions.
///
/// The register is read through the free, keyless MCP server of firmy.ai; the
/// address is then looked up on OpenStreetMap.
class Companies {
  new(this._http, this._places, {this.sendUserAgent = true});

  static const _timeout = Duration(seconds: 12);

  /// Each one costs a request; the server allows 30 in 10 s.
  static const _most = 3;

  static const _legalForms = {
    'SPÓŁKA Z OGRANICZONĄ ODPOWIEDZIALNOŚCIĄ': 'sp. z o.o.',
    'PROSTA SPÓŁKA AKCYJNA': 'P.S.A.',
    'SPÓŁKA AKCYJNA': 'S.A.',
    'SPÓŁKA KOMANDYTOWA': 'sp.k.',
    'SPÓŁKA JAWNA': 'sp.j.',
  };

  final http.Client _http;
  final Transitous _places;

  /// Off in browsers, which identify the app by `Referer`.
  final bool sendUserAgent;

  /// Companies already looked up, by register number.
  final _known = <String, Place?>{};

  /// Active companies called [text]. Only an extra, so it never fails.
  Future<List<Place>> search(String text) async {
    try {
      final result = await _call('search_companies', {
        'query': text,
        'limit': 10,
      });
      final items = (result['items'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .where((c) => c['status'] == 'active')
          .where((c) => '${c['name']} ${c['city']}'.hasWords(text))
          .take(_most);
      final found = await Future.wait([
        for (final item in items) _locate(item),
      ]);
      return found.nonNulls.toList();
    } on Exception {
      return const [];
    }
  }

  Future<Place?> _locate(Map<String, dynamic> item) async {
    final id = item['id'] as String;
    if (_known.containsKey(id)) return _known[id];
    final result = await _call('get_company', {
      'id': id,
      'include': ['profile'],
    });
    final profile = result['profile'] as Map<String, dynamic>?;
    final address = profile?['address'] as Map<String, dynamic>?;
    final street = _street(address?['street'] as String? ?? '');
    final city = address?['city'] as String? ?? '';
    if (street == null) return _known[id] = null;
    // In Polish, as the register: `Warsaw` would not match `WARSZAWA`.
    final matches = await _places.search('$street $city', language: 'pl');
    // Registers and maps write first names differently; the surname, the
    // number and the town have to agree. No place is better than a wrong one.
    final key = '${street.split(' ').reversed.take(2).join(' ')} $city';
    final at = matches
        .where((p) => p.kind == PlaceKind.address && p.matches(key))
        .firstOrNull;
    return _known[id] = at == null
        ? null
        : Place(
            name: _shortName(item['name'] as String),
            area: '${at.name}, ${at.area}',
            position: at.position,
            kind: PlaceKind.company,
            tz: at.tz,
          );
  }

  /// `UL. DŁUGA 5 LOK. 3` as `DŁUGA 5`; null without a house number.
  static String? _street(String text) =>
      RegExp(r'^(?:(?:UL|AL|PL|OS)\.\s*)?(.+\s\d+[A-Z]?)$')
          .firstMatch(text.replaceFirst(_flat, '').trim())
          ?.group(1);

  static final _flat = RegExp(r'(?<=\d[A-Z]?)\s*(/|,|LOK|M\.).*$');

  static String _shortName(String name) => _legalForms.entries.fold(
    name.replaceAll('"', ''),
    (short, form) => short.replaceAll(form.key, form.value),
  );

  Future<Map<String, dynamic>> _call(
    String tool,
    Map<String, Object> arguments,
  ) async {
    try {
      final response = await _http
          .post(
            Uri.https('firmy.ai', '/mcp'),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json, text/event-stream',
              if (sendUserAgent) 'User-Agent': appUserAgent,
            },
            body: jsonEncode({
              'jsonrpc': '2.0',
              'id': 1,
              'method': 'tools/call',
              'params': {'name': tool, 'arguments': arguments},
            }),
          )
          .timeout(_timeout);
      // The answer is an event stream with one event.
      final data = utf8
          .decode(response.bodyBytes)
          .split('\n')
          .where((l) => l.startsWith('data: '))
          .firstOrNull;
      if (response.statusCode != 200 || data == null) {
        throw ApiException('HTTP ${response.statusCode}');
      }
      final json = jsonDecode(data.substring(6)) as Map<String, dynamic>;
      final result = json['result'] as Map<String, dynamic>?;
      final content = result?['structuredContent'] as Map<String, dynamic>?;
      return content ?? (throw const ApiException('no answer'));
    } on http.ClientException catch (e) {
      throw ApiException(e.message);
    } on TimeoutException {
      throw const ApiException('timeout');
    }
  }
}
