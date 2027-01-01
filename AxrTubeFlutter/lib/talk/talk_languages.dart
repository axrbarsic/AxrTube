import 'package:flutter/material.dart';

import '../look/look.dart';
import '../look/press.dart';
import 'talk_options.dart';
import 'talker.dart';

/// Эфир, диалог или текст.
class TalkModes extends StatelessWidget {
  const TalkModes({required this.value, required this.onChanged, super.key});

  final TalkMode value;
  final ValueChanged<TalkMode>? onChanged;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        height: 44,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(22)),
        child: Row(
          children: [
            for (final mode in TalkMode.values)
              Expanded(
                child: Press(
                  squeezes: false,
                  onTap: onChanged == null ? null : () => onChanged!(mode),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: mode == value ? look.chipSelected : look.chipSelected.withValues(alpha: 0),
                      borderRadius: BorderRadius.circular(19),
                    ),
                    child: Text(
                      mode.title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: mode == value ? look.chipSelectedText : look.primary,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// С какого языка на какой. В диалоге это языки двух людей.
class TalkLanguages extends StatelessWidget {
  const TalkLanguages(this._talker, {super.key});

  final Talker _talker;

  @override
  Widget build(BuildContext context) {
    final options = _talker.options, packs = _talker.packs, look = Look.of(context);
    final isPair = options.mode == TalkMode.pair, isOpen = _talker.isIdle;
    final from = isPair ? options.mine : options.from, to = isPair ? options.other : options.to;
    final heard = options.mode == TalkMode.text ? packs.written : packs.heard;
    final canSwap = isOpen && from != TalkOptions.auto && heard.containsKey(to);

    void put(String from, String to) {
      if (isPair) {
        options
          ..mine = from
          ..other = to;
      } else {
        options
          ..from = from
          ..to = to;
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Row(
        children: [
          Expanded(
            child: _Pick(
              label: isPair ? 'Ваш язык' : 'С какого языка',
              value: from,
              options: {if (!isPair) TalkOptions.auto: 'Любой язык', ...heard},
              // Одинаковые языки переводить не во что: меняем их местами.
              onChanged: isOpen
                  ? (next) => put(next, next == to ? (from == TalkOptions.auto ? _spare(next) : from) : to)
                  : null,
            ),
          ),
          IconPress(
            isPair ? Icons.swap_horiz : Icons.arrow_forward,
            label: 'Поменять языки местами',
            color: canSwap ? look.primary : look.secondary,
            onTap: canSwap ? () => put(to, from) : null,
          ),
          Expanded(
            child: _Pick(
              label: isPair ? 'Язык собеседника' : 'На какой язык',
              value: to,
              options: isPair ? heard : packs.written,
              onChanged: isOpen ? (next) => put(next == from ? to : from, next) : null,
            ),
          ),
        ],
      ),
    );
  }

  static String _spare(String language) => language == 'ru' ? 'en' : 'ru';
}

class _Pick extends StatelessWidget {
  const _Pick({required this.label, required this.value, required this.options, required this.onChanged});

  final String label, value;
  final Map<String, String> options;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), onChanged = this.onChanged;
    return PopupMenuButton<String>(
      tooltip: label,
      enabled: onChanged != null,
      initialValue: value,
      onSelected: onChanged,
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(minWidth: 200, maxHeight: 440),
      color: look.elevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      itemBuilder: (_) => [
        for (final MapEntry(:key, value: title) in options.entries)
          PopupMenuItem(
            value: key,
            child: Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: key == value ? FontWeight.w700 : FontWeight.w400,
                color: look.primary,
              ),
            ),
          ),
      ],
      child: Container(
        height: 44,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(12)),
        child: Text(
          options[value] ?? value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 15, color: onChanged == null ? look.secondary : look.primary),
        ),
      ),
    );
  }
}
