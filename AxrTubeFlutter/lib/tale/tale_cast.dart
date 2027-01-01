import 'package:flutter/material.dart';

import '../app/services.dart';
import '../crowd/room.dart';
import '../crowd/troupe.dart';
import '../dub/phrases.dart';
import '../dub/voices.dart';
import '../settings/rows.dart';
import '../settings/settings.dart';
import 'tale_roles.dart';
import 'tale_studio.dart';
import 'tale_text.dart';

/// Роли текста и голос каждой. Ролей нет — на экране пусто.
class TaleCast extends StatelessWidget {
  const TaleCast(this._studio, {super.key});

  final TaleStudio _studio;

  /// Роли ищем, только когда текст поменялся: он бывает на сотню страниц.
  static (String, List<String>) _found = ('', const []);

  static List<String> _namesOf(String text) {
    if (!identical(_found.$1, text)) _found = (text, TaleText.roles(text));
    return _found.$2;
  }

  static Map<String, int> voicesOf(TaleStudio studio, Settings settings) =>
      settings.taleRoles ? TaleRoles.voices(_namesOf(studio.text), studio.roles, settings.voice) : const {};

  /// Стенограмма ролика. Если телефон уже различил в нём людей, каждому — своя роль и свой голос.
  static String tell(List<Phrase> phrases, Room? room, TaleStudio studio, int favourite) {
    if (room == null || room.people.length < 2) return phrases.map((phrase) => phrase.text).join(' ');
    final text = StringBuffer(), troupe = Troupe(favourite);
    int? last;
    for (final (:start, :end, text: words) in phrases) {
      final who = room.speaker(start, end) ?? last ?? 0, name = 'Голос ${who + 1}';
      studio.roles[name] = troupe.voiceOf(who, room.heightOf(who));
      text.write(who == last ? ' $words' : '${last == null ? '' : '\n\n'}$name: $words');
      last = who;
    }
    return '$text';
  }

  @override
  Widget build(BuildContext context) {
    final settings = Scope.of(context).settings;
    if (_studio.isBusy || _namesOf(_studio.text).isEmpty) return const SizedBox();
    return SettingsSection(
      title: 'Роли',
      note: settings.taleRoles
          ? 'Имена вслух не читаются. Остальной текст читает голос, выбранный выше.'
          : 'Весь текст читает один голос, вместе с именами.',
      children: [
        SwitchRow(title: 'Читать по ролям', value: settings.taleRoles, onChanged: (isOn) => settings.taleRoles = isOn),
        for (final MapEntry(key: name, value: voice) in voicesOf(_studio, settings).entries)
          ChoiceRow(title: name, value: voice, options: Voices.titles, onChanged: (next) => _studio.give(name, next)),
      ],
    );
  }
}
