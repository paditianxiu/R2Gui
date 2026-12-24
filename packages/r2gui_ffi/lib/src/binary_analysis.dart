import 'dart:convert';

/// A section or segment in the file's binary format.
typedef BinaryRegion = ({
  String name,
  String permissions,
  BigInt? address,
  BigInt? offset,
  int size,
});

/// An imported or exported symbol and its optional virtual address.
typedef BinarySymbol = ({String name, String type, BigInt? address});

/// A relocation entry in the binary's relocation table.
typedef BinaryRelocation = ({
  String type,
  BigInt? address,
  BigInt? offset,
  bool isIfunc,
});

/// A reference from [source] to [target] recorded by radare2 analysis.
typedef BinaryReference = ({
  BigInt source,
  BigInt target,
  String type,
  String permission,
  String sourceName,
  String targetName,
});

/// A function discovered by radare2's analysis pass.
typedef BinaryFunction = ({String name, BigInt address, int size});

/// A string found in the file and the region containing it, when available.
typedef BinaryString = ({
  String value,
  String section,
  String encoding,
  BigInt? address,
  BigInt? offset,
  int length,
});

/// File metadata and the results of structural and function analysis.
final class BinaryAnalysis {
  BinaryAnalysis.fromRadare2({
    required String infoJson,
    required String sectionsJson,
    required String segmentsJson,
    required String entriesJson,
    required String importsJson,
    required String exportsJson,
    required String functionsJson,
    required String stringsJson,
    required String referencesJson,
    String librariesJson = '[]',
    String relocationsJson = '[]',
    String symbolsJson = '[]',
  }) : sections = _list(sectionsJson).map(_region).toList(growable: false),
       segments = _list(segmentsJson).map(_region).toList(growable: false),
       imports = _list(importsJson).map(_symbol).toList(growable: false),
       exports = _list(exportsJson).map(_symbol).toList(growable: false),
       libraries = _strings(librariesJson),
       relocations = _list(relocationsJson)
           .map(
             (row) => (
               type: _text(row['type']),
               address: _address(row['vaddr']),
               offset: _address(row['paddr']),
               isIfunc: row['is_ifunc'] == true,
             ),
           )
           .toList(growable: false),
       symbols = _list(symbolsJson).map(_symbol).toList(growable: false),
       entries = [
         for (final row in _list(entriesJson)) ?_address(row['vaddr']),
       ],
       functions = [
         for (final row in _list(functionsJson))
           if (_address(row['addr'] ?? row['offset']) case final address?)
             (
               name: _text(row['name']),
               address: address,
               size: _size(row['size']),
             ),
       ]..sort((a, b) => a.address.compareTo(b.address)),
       strings = [
         for (final row in _list(stringsJson))
           (
             value: _text(row['string']),
             section: _text(row['section']),
             encoding: _text(row['type']),
             address: _address(row['vaddr']),
             offset: _address(row['paddr']),
             length: _size(row['length']),
           ),
       ],
       references = [
         for (final row in _list(referencesJson))
           if (_address(row['from']) case final source?)
             if (_address(row['addr']) case final target?)
               (
                 source: source,
                 target: target,
                 type: _text(row['type']).trim(),
                 permission: _text(row['perm']).trim(),
                 sourceName: _text(row['name']).trim(),
                 targetName: _text(row['refname']).trim(),
               ),
       ] {
    final info = jsonDecode(infoJson) as Map<String, dynamic>;
    final core = _map(info['core']);
    final binary = _map(info['bin']);
    final type = _text(core['format']);
    format = type.isEmpty ? 'Raw' : type;
    architecture = _text(binary['arch']);
    bits = _size(binary['bits']);
    operatingSystem = _text(binary['os']);
    endian = _text(binary['endian']);
    size = _size(core['size']);
    fileType = _text(core['type']);
  }

  late final String format;
  late final String architecture;
  late final String operatingSystem;
  late final String endian;
  late final String fileType;
  late final int bits;
  late final int size;
  final List<BinaryRegion> sections;
  final List<BinaryRegion> segments;
  final List<BigInt> entries;
  final List<BinarySymbol> imports;
  final List<BinarySymbol> exports;
  final List<String> libraries;
  final List<BinaryRelocation> relocations;
  final List<BinarySymbol> symbols;
  final List<BinaryFunction> functions;
  final List<BinaryString> strings;
  final List<BinaryReference> references;
}

/// Code for an individual function or the file's initial seek position.
typedef BinaryCode = ({String disassembly, String decompilation});

/// One instruction returned by radare2's JSON disassembler.
typedef DisassemblyInstruction = ({
  BigInt address,
  String bytes,
  String assembly,
});

/// A basic block and its outgoing addresses as recovered by radare2.
final class BasicBlock {
  const BasicBlock({
    required this.address,
    required this.size,
    required this.instructions,
    this.jump,
    this.fail,
    this.switchTargets = const [],
  });

  final BigInt address;
  final int size;
  final List<DisassemblyInstruction> instructions;
  final BigInt? jump;
  final BigInt? fail;
  final List<BigInt> switchTargets;
}

/// A function entry address and its control-flow blocks.
typedef ControlFlowGraph = ({BigInt address, List<BasicBlock> blocks});

/// Plain-text code and the instruction data used by graphical clients.
final class FunctionCode {
  const FunctionCode({
    required this.text,
    required this.instructions,
    this.graph,
  });

  factory FunctionCode.fromRadare2(
    BinaryCode text, {
    required String functionJson,
    required String previewJson,
    String graphJson = '',
  }) {
    final function = _map(_decode(functionJson));
    final instructions = _instructions(function['ops']);
    return FunctionCode(
      text: text,
      instructions: instructions.isNotEmpty
          ? instructions
          : _instructions(_decode(previewJson)),
      graph: _graph(_decode(graphJson)),
    );
  }

  final BinaryCode text;
  final List<DisassemblyInstruction> instructions;
  final ControlFlowGraph? graph;

  static Object? _decode(String output) {
    if (output.trim().isEmpty) return null;
    try {
      return jsonDecode(output);
    } on FormatException {
      return null;
    }
  }

  static List<DisassemblyInstruction> _instructions(Object? rows) => [
    if (rows is List)
      for (final row in rows.whereType<Map<String, dynamic>>())
        if (_address(row['addr'] ?? row['offset']) case final address?)
          (
            address: address,
            bytes: _text(row['bytes']),
            assembly: _text(row['disasm'] ?? row['opcode']),
          ),
  ];

  static ControlFlowGraph? _graph(Object? value) {
    if (value is! List || value.isEmpty) return null;
    final function = _map(value.first);
    final address = _address(function['addr']);
    final rows = function['blocks'];
    if (address == null || rows is! List) return null;
    final blocks = <BasicBlock>[];
    for (final row in rows.whereType<Map<String, dynamic>>()) {
      final blockAddress = _address(row['addr']);
      if (blockAddress == null) continue;
      final cases = _map(row['switchop'])['cases'];
      final targets = <BigInt>{
        if (cases is List)
          for (final item in cases.whereType<Map<String, dynamic>>())
            ?_address(item['jump']),
      };
      blocks.add(
        BasicBlock(
          address: blockAddress,
          size: _size(row['size']),
          jump: _address(row['jump']),
          fail: _address(row['fail']),
          switchTargets: List.unmodifiable(targets),
          instructions: _instructions(row['ops']),
        ),
      );
    }
    return (address: address, blocks: List.unmodifiable(blocks));
  }
}

final _unknownAddress = (BigInt.one << 64) - BigInt.one;

// radare2 encodes addresses as hex strings to preserve unsigned 64-bit values.
// Some outputs also use plain small integers and UT64_MAX for missing offsets.
BigInt? _address(Object? value) {
  final number = switch (value) {
    int() => BigInt.from(value),
    String() => BigInt.tryParse(value),
    _ => null,
  };
  return number == null || number.isNegative || number >= _unknownAddress
      ? null
      : number;
}

int _size(Object? value) => switch (value) {
  int() => value,
  String() => int.tryParse(value) ?? 0,
  _ => 0,
};

String _text(Object? value) => value is String ? value : '';

Map<String, dynamic> _map(Object? value) =>
    value is Map<String, dynamic> ? value : const {};

Iterable<Map<String, dynamic>> _list(String value) => value.trim().isEmpty
    ? const []
    : (jsonDecode(value) as List<dynamic>).whereType<Map<String, dynamic>>();

List<String> _strings(String value) => value.trim().isEmpty
    ? const []
    : (jsonDecode(value) as List<dynamic>).whereType<String>().toList(
        growable: false,
      );

BinaryRegion _region(Map<String, dynamic> row) => (
  name: _text(row['name']),
  permissions: _text(row['perm']),
  address: _address(row['vaddr']),
  offset: _address(row['paddr']),
  size: _size(row['size']),
);

BinarySymbol _symbol(Map<String, dynamic> row) => (
  name: _text(row['name']),
  type: _text(row['type']),
  address: _address(row['vaddr'] ?? row['plt']),
);
