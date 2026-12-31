import 'dart:convert';
import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/web/web_shield.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

Map<String, Object?> _entry(
  String url, {
  bool isOn = true,
  List<String>? systems,
  List<String> langs = const [],
  int? mask,
}) => {
  'default_enabled': isOn,
  'platforms': ?systems,
  'langs': langs,
  'permission_mask': ?mask,
  'sources': [
    {'url': url, 'format': 'Standard'},
  ],
};

final _catalog = [
  _entry('https://a.org/main.txt', mask: 1),
  _entry('https://a.org/ios.txt', systems: ['IOS'], mask: 1),
  _entry('https://a.org/robot.txt', systems: ['ANDROID']),
  _entry('https://a.org/off.txt', isOn: false),
  _entry('https://a.org/ru.txt', isOn: false, langs: ['ru', 'uk']),
  _entry('http://a.org/open.txt'),
  _entry('https://a.org/main.txt'),
];

void main() {
  late Directory folder;
  late SavedMap memory;
  late Map<String, String> site;
  late List<String> prepared;
  var asked = 0, works = true, isPatched = true;

  WebShield shield() => WebShield(
    folder,
    memory,
    MockClient((request) async {
      asked++;
      final name = request.url.pathSegments.last;
      if (name == 'list_catalog.json') return http.Response(jsonEncode(_catalog), 200);
      if (name == 'resources.json') return http.Response('[]', 200);
      if (name == 'patches.json') return isPatched ? http.Response('[1]', 200) : http.Response('', 404);
      final text = site[name];
      return text == null ? http.Response('', 404) : http.Response.bytes(utf8.encode(text), 200);
    }),
    system: 'IOS',
    prepare: (path) async {
      prepared.add(path);
      return works;
    },
  );

  File file(String name) => File('${folder.path}/shield/$name');

  setUp(() {
    folder = temporaryFolder();
    memory = SavedMap(File('${folder.path}/web.json'));
    site = {'main.txt': '! главный', 'ios.txt': '! iPhone', 'ru.txt': '[Adblock Plus 2.0]'};
    (prepared, asked, works, isPatched) = ([], 0, true, true);
  });

  test('берём то же, что Brave включает сам, и русские списки, каждый один раз', () {
    expect(WebShield.lists(_catalog, 'IOS'), [
      (name: 'brave-00.txt', url: 'https://a.org/main.txt'),
      (name: 'brave-01.txt', url: 'https://a.org/ios.txt'),
      (name: 'other-02.txt', url: 'https://a.org/ru.txt'),
    ]);
    expect(WebShield.lists('мусор', 'IOS'), isEmpty);
  });

  test('списки приходят раз в несколько дней, движок собирается один раз', () async {
    final one = shield();
    await Future.wait([one.wake(), one.wake()]);
    expect((one.isReady, prepared.length, asked), (true, 1, 6));
    expect(file('brave-01.txt').readAsStringSync(), '! iPhone');
    await one.wake();
    expect((prepared.length, asked), (1, 6));
    // Приложение открыли заново: списки свежие, нужен только движок.
    await shield().wake();
    expect((prepared.length, asked), (2, 6));
  });

  test('сеть подвела: прежние списки целы, недостающий берётся из прежних', () async {
    await shield().wake();
    file('about.json').setLastModifiedSync(DateTime.now().subtract(const Duration(days: 9)));
    site['ru.txt'] = '<html>извините';
    site['main.txt'] = '! новый';
    final one = shield();
    await one.wake();
    expect(prepared.length, 3, reason: 'сначала старые, потом новые');
    expect(file('brave-00.txt').readAsStringSync(), '! новый');
    expect(file('other-02.txt').readAsStringSync(), startsWith('[Adblock'));

    folder = temporaryFolder();
    site = {'main.txt': '! один'};
    final alone = shield();
    await alone.wake();
    expect((alone.isReady, file('about.json').existsSync()), (false, false));
  });

  test('списки прежней версии без набора заплаток скачиваются сразу, а набор не теряется', () async {
    await shield().wake();
    file('patches.json').deleteSync();
    await shield().wake();
    expect(file('patches.json').readAsStringSync(), '[1]');
    isPatched = false;
    file('about.json').setLastModifiedSync(DateTime.now().subtract(const Duration(days: 9)));
    site['main.txt'] = '! новый';
    await shield().wake();
    expect(file('brave-00.txt').readAsStringSync(), '! новый');
    expect(file('patches.json').readAsStringSync(), '[1]');
  });

  test('движок не собрался: списки скачаются заново', () async {
    works = false;
    final one = shield();
    await one.wake();
    expect((one.isReady, file('about.json').existsSync()), (false, false));
    works = true;
    await one.wake();
    expect(one.isReady, isTrue);
  });

  test('защиту можно выключить совсем или на одном сайте, и это помнится', () async {
    final one = shield();
    expect(one.about, {'on': true, 'open': <String>[]});
    one
      ..turn('kino.org', isOpen: true)
      ..turn('b.org', isOpen: true)
      ..turn('b.org', isOpen: false)
      ..isOn = false;
    expect(shield().about, {
      'on': false,
      'open': ['kino.org'],
    });
    await one.wake();
    expect(asked, 0);
  });
}
