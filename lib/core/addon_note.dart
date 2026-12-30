/// SMB `addon-note.js`: add-on fees are summarised on one line of the note.
library;

abstract final class AddonNote {
  static const prefix = '【附加項目】';

  /// Also the lines earlier StrawMB versions wrote, in each display language.
  static const _prefixes = [prefix, '附加項目：', 'Add-ons: ', '追加項目：'];

  static bool _isSummary(String line) => _prefixes.any(line.trim().startsWith);

  static List<String> _lines(String note) => note.split('\n').where((l) => l.isNotEmpty).toList();

  /// The note without its add-on line.
  static String strip(String note) => _lines(note).where((l) => !_isSummary(l)).join('\n');

  /// The add-ons of a note, without the prefix.
  static String summary(String note) {
    for (final raw in _lines(note)) {
      final line = raw.trim();
      for (final p in _prefixes) {
        if (line.startsWith(p)) return line.substring(p.length);
      }
    }
    return '';
  }

  /// Label and signed minor units of every add-on in a note.
  static List<({String label, int minor})> items(String note) {
    final out = <({String label, int minor})>[];
    for (final part in summary(note).split('、')) {
      final text = part.trim();
      final sign = text.lastIndexOf(RegExp(r'[+-]'));
      if (sign < 0) continue;
      final value = double.tryParse(text.substring(sign + 1).replaceAll(',', ''));
      final label = text.substring(0, sign).trim();
      if (value == null || !value.isFinite || label.isEmpty || value == 0) continue;
      out.add((label: label, minor: ((text[sign] == '-' ? -value : value) * 100).round()));
    }
    return out;
  }

  static final _amount = RegExp(r'([+-])(\d[\d,]*(?:\.\d+)?)(?=\s*(?:、|,\s|$))');

  /// Net minor units the add-ons put on top of the entry.
  static int deltaMinor(String note) {
    final line = _lines(note).map((l) => l.trim()).where(_isSummary).firstOrNull;
    if (line == null) return 0;
    var total = 0.0;
    for (final m in _amount.allMatches(line)) {
      final value = double.tryParse(m[2]!.replaceAll(',', ''));
      if (value != null) total += m[1] == '-' ? -value : value;
    }
    return (total * 100).round();
  }
}
