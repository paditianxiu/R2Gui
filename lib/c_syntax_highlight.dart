import 'package:material_ui/material_ui.dart';

// Match comments and quoted literals before identifiers so text inside them
// keeps its own color. Every unmatched character is kept in the output.
final _tokens = RegExp(
  r'(?<comment>//[^\r\n]*|/\*[\s\S]*?(?:\*/|$))'
  r'''|(?<literal>(?:u8|[LuU])?"(?:\\[\s\S]|[^"\\\r\n])*"'''
  r'''|(?:[LuU])?'(?:\\[\s\S]|[^'\\\r\n])*')'''
  r'|(?<directive>^[ \t]*#[ \t]*[A-Za-z_]\w*)'
  r'|(?<number>\b0[xX](?:[\da-fA-F]+(?:\.[\da-fA-F]*)?|\.[\da-fA-F]+)'
  r'(?:[pP][+-]?\d+[fFlL]?|[uUlL]*)'
  r'|\b0[bB][01]+[uUlL]*'
  r'|(?:\b\d+\.\d*|\.\d+)(?:[eE][+-]?\d+)?[fFlL]?'
  r'|\b\d+[eE][+-]?\d+[fFlL]?|\b\d+[uUlL]*)'
  r'|(?<identifier>[A-Za-z_]\w*)',
  multiLine: true,
);

final _integerType = RegExp(
  r'^u?int(?:(?:_least|_fast)?(?:8|16|32|64)|max|ptr)_t$',
);

const _keywords = {
  'alignas',
  'alignof',
  'auto',
  'break',
  'case',
  'const',
  'constexpr',
  'continue',
  'default',
  'do',
  'else',
  'enum',
  'extern',
  'for',
  'goto',
  'if',
  'inline',
  'register',
  'restrict',
  'return',
  'sizeof',
  'static',
  'static_assert',
  'struct',
  'switch',
  'thread_local',
  'typedef',
  'typeof',
  'typeof_unqual',
  'union',
  'volatile',
  'while',
  '_Alignas',
  '_Alignof',
  '_Atomic',
  '_Generic',
  '_Noreturn',
  '_Static_assert',
  '_Thread_local',
  'true',
  'false',
  'NULL',
  'nullptr',
};

const _types = {
  'bool', 'char', 'double', 'float', 'int', 'long', 'short', 'signed',
  'unsigned', 'void', '_BitInt', '_Bool', '_Complex', '_Imaginary',
  'size_t', 'ssize_t', 'ptrdiff_t', 'wchar_t', 'va_list',
  // radare2 also emits these aliases in its pseudo-C.
  'byte', 'word', 'dword', 'qword', 'ut8', 'ut16', 'ut32', 'ut64',
  'st8', 'st16', 'st32', 'st64',
};

/// Styles C-like output while preserving the source used for text selection.
TextSpan highlightC(String source, ColorScheme colors) {
  final dark = colors.brightness == Brightness.dark;
  final literalColor = dark ? const Color(0xffa7d8a3) : const Color(0xff276033);
  final numberColor = dark ? const Color(0xffffbd81) : const Color(0xff854416);
  final spans = <TextSpan>[];
  var offset = 0;

  for (final match in _tokens.allMatches(source)) {
    final text = match[0]!;
    final style = switch (match) {
      _ when match.namedGroup('comment') != null => TextStyle(
        color: colors.onSurfaceVariant,
      ),
      _ when match.namedGroup('literal') != null => TextStyle(
        color: literalColor,
      ),
      _ when match.namedGroup('number') != null => TextStyle(
        color: numberColor,
      ),
      _ when match.namedGroup('directive') != null => TextStyle(
        color: colors.secondary,
        fontWeight: FontWeight.w600,
      ),
      _ when _keywords.contains(text) => TextStyle(
        color: colors.primary,
        fontWeight: FontWeight.w600,
      ),
      _ when _types.contains(text) || _integerType.hasMatch(text) => TextStyle(
        color: colors.tertiary,
      ),
      _ => null,
    };
    if (style == null) continue;
    if (offset < match.start) {
      spans.add(TextSpan(text: source.substring(offset, match.start)));
    }
    spans.add(TextSpan(text: text, style: style));
    offset = match.end;
  }

  if (offset < source.length) {
    spans.add(TextSpan(text: source.substring(offset)));
  }
  return TextSpan(children: spans);
}
