import 'dart:io';

import 'package:axrtube/stress/stress.dart';
import 'package:axrtube/stress/stress_book.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late final marks = () {
    final folder = temporaryFolder();
    for (final file in Directory('voice').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last, bytes = file.readAsBytesSync();
      final isPacked = name.endsWith('.gz');
      File('${folder.path}/${name.replaceFirst('.gz', '')}').writeAsBytesSync(isPacked ? gzip.decode(bytes) : bytes);
    }
    return Stress.open(folder.path);
  }();

  test('сумма слова та же, что у сборщика словаря', () => expect(StressBook.key('берег'), 74601374793));

  test('обычные слова: знак после ударной, «е» становится «ё», служебные и короткие молчат', () {
    final (text, isSure) = marks.set('Ученые придумали, как облегчить жизнь, если договор в силе. Кот и он.');
    expect(text, 'Учёные приду́мали, как облегчи́ть жизнь, если догово́р в си́ле. Кот и он.');
    expect(isSure, isTrue);
  });

  test('знак человека и буква «ё» не трогаются, английское остаётся', () {
    expect(marks.set('За́мок, ёлка, YouTube и цукенгш').$1, 'За́мок, ёлка, YouTube и цукенгш');
  });

  test('спорное слово ждёт, пока не попросят выбрать по смыслу', () {
    expect(marks.set('Старый замок', isCareful: false), ('Ста́рый замок', false));
  });

  test('по смыслу: крепость и ключ', () {
    expect(marks.set('Рыцарь вернулся в свой замок.').$1, contains('за́мок'));
    expect(marks.set('Он закрыл дверь на замок.').$1, contains('замо́к'));
    expect(marks.set('Он сидел дома весь день.').$1, contains('до́ма'));
    expect(marks.set('Высокие дома закрыли солнце.').$1, contains('дома́'));
  });
}
