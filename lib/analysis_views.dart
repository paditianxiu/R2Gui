import 'dart:async';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:r2gui_ffi/r2gui_ffi.dart';

import 'c_syntax_highlight.dart';
import 'control_flow_view.dart';
import 'disassembly_view.dart';

String _hex(BigInt? address) =>
    address == null ? '—' : '0x${address.toRadixString(16)}';

String _bytes(int size) => switch (size) {
  < 1024 => '$size B',
  < 1048576 => '${(size / 1024).toStringAsFixed(1)} KiB',
  _ => '${(size / 1048576).toStringAsFixed(1)} MiB',
};

const _mono = TextStyle(fontFamily: 'monospace');

class FileHeader extends StatelessWidget {
  const FileHeader({super.key, required this.name, required this.analysis});

  final String name;
  final BinaryAnalysis analysis;

  @override
  Widget build(BuildContext context) {
    final metadata = [
      analysis.format.toUpperCase(),
      if (analysis.architecture.isNotEmpty)
        [
          analysis.architecture,
          if (analysis.bits != 0) '${analysis.bits} 位',
        ].join(' · '),
      if (analysis.operatingSystem.isNotEmpty) analysis.operatingSystem,
      _bytes(analysis.size),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: M3EListItem(
        headline: name,
        supportingText: metadata.join('  ·  '),
        leading: M3EListAvatar(
          child: Icon(M3EIcons.insert_drive_file_outlined),
        ),
      ),
    );
  }
}

class StructureView extends StatefulWidget {
  const StructureView({
    super.key,
    required this.analysis,
    required this.filename,
  });

  final BinaryAnalysis analysis;
  final String filename;

  @override
  State<StructureView> createState() => _StructureViewState();
}

class _StructureViewState extends State<StructureView> {
  String _query = '';
  late List<_StructureGroup> _groups;
  final Map<String, int> _visibleItemCounts = {};
  Timer? _filterTimer;

  @override
  void initState() {
    super.initState();
    _groups = _buildGroups(widget.analysis);
  }

  @override
  void didUpdateWidget(StructureView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.analysis != widget.analysis) {
      _groups = _buildGroups(widget.analysis);
      _visibleItemCounts.clear();
    }
  }

  @override
  void dispose() {
    _filterTimer?.cancel();
    super.dispose();
  }

  void _search(String value) {
    _filterTimer?.cancel();
    _filterTimer = Timer(const Duration(milliseconds: 140), () {
      if (!mounted) return;
      setState(() {
        _query = value.trim().toLowerCase();
        _visibleItemCounts.clear();
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final analysis = widget.analysis;
    final query = _query;
    final visibleGroups =
        <
          ({
            _StructureGroup group,
            List<_StructureEntry> entries,
            int totalCount,
          })
        >[];
    for (final group in _groups) {
      final limit = _visibleItemCounts[group.title] ?? 100;
      if (query.isEmpty) {
        if (group.items.isNotEmpty) {
          visibleGroups.add((
            group: group,
            entries: group.items.take(limit).toList(growable: false),
            totalCount: group.items.length,
          ));
        }
        continue;
      }

      var totalCount = 0;
      final entries = <_StructureEntry>[];
      for (final entry in group.items) {
        if (!entry.searchText.contains(query)) continue;
        totalCount++;
        if (entries.length < limit) entries.add(entry);
      }
      if (entries.isNotEmpty) {
        visibleGroups.add((
          group: group,
          entries: entries,
          totalCount: totalCount,
        ));
      }
    }
    final architecture = analysis.architecture == 'arm' && analysis.bits == 64
        ? 'AArch64'
        : analysis.architecture;
    final metadata = [
      if (widget.filename.isNotEmpty) widget.filename,
      if (architecture.isNotEmpty) architecture,
      if (analysis.format.isNotEmpty) analysis.format.toUpperCase(),
      if (analysis.endian.isNotEmpty)
        analysis.endian == 'little' ? '小端' : analysis.endian,
      if (analysis.fileType.isNotEmpty) analysis.fileType,
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: M3ETextField(
            label: '搜索名称、VA 或 OFF',
            leading: const Icon(M3EIcons.search_rounded),
            showClearButton: true,
            onChanged: _search,
          ),
        ),
        if (metadata.isNotEmpty)
          Container(
            width: double.infinity,
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            child: Text(
              metadata.join('  ·  '),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        Expanded(
          child: visibleGroups.isEmpty
              ? const Center(child: Text('没有匹配的结构记录'))
              : M3EList.scrollable(
                  key: ValueKey(query),
                  itemCount: visibleGroups.length,
                  listPadding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
                  itemBuilder: (context, index) {
                    final result = visibleGroups[index];
                    final group = result.group;
                    final entries = result.entries;
                    final limit = _visibleItemCounts[group.title] ?? 100;
                    final itemCount = entries.length;
                    final hasMore = itemCount < result.totalCount;
                    return M3EListItem(
                      headline: group.title,
                      leading: Icon(group.icon),
                      trailingText: '${result.totalCount}',
                      expanded: M3EExpandableExpanded.list(
                        M3EList(
                          embedded: true,
                          itemCount: itemCount + (hasMore ? 1 : 0),
                          onTap: hasMore
                              ? (itemIndex) {
                                  if (itemIndex != itemCount) return;
                                  setState(() {
                                    _visibleItemCounts[group.title] =
                                        limit + 100;
                                  });
                                }
                              : null,
                          emptyBuilder: const Padding(
                            padding: EdgeInsets.all(18),
                            child: Text('没有记录'),
                          ),
                          itemBuilder: (context, itemIndex) {
                            if (itemIndex == itemCount) {
                              return M3EListItem(
                                headline: '加载更多',
                                supportingText:
                                    '已显示 $itemCount / ${result.totalCount} 条',
                              );
                            }
                            final entry = entries[itemIndex];
                            return M3EListItem(
                              headline: entry.headline,
                              supportingText: entry.supportingText,
                              trailingText: entry.trailingText,
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  List<_StructureGroup> _buildGroups(BinaryAnalysis analysis) {
    final arraySections = analysis.sections.where(
      (region) => region.name == '.init_array' || region.name == '.fini_array',
    );
    return [
      _StructureGroup(
        '节区',
        M3EIcons.layers_rounded,
        _regionEntries(
          analysis.sections.where((region) => !arraySections.contains(region)),
        ),
      ),
      _StructureGroup(
        '程序段',
        M3EIcons.view_list_rounded,
        _regionEntries(analysis.segments),
      ),
      _StructureGroup(
        '依赖库',
        M3EIcons.library_books_rounded,
        _textEntries(analysis.libraries),
      ),
      _StructureGroup(
        '导入符号',
        M3EIcons.download_rounded,
        _symbolEntries(analysis.imports),
      ),
      _StructureGroup(
        '符号表',
        M3EIcons.sell_rounded,
        _symbolEntries(analysis.symbols),
      ),
      _StructureGroup(
        '重定位',
        M3EIcons.link_rounded,
        _relocationEntries(analysis.relocations),
      ),
      _StructureGroup(
        '初始化数组',
        M3EIcons.move_down_rounded,
        _regionEntries(
          arraySections.where((region) => region.name == '.init_array'),
        ),
      ),
      _StructureGroup(
        '终止数组',
        M3EIcons.view_list_rounded,
        _regionEntries(
          arraySections.where((region) => region.name == '.fini_array'),
        ),
      ),
    ];
  }

  List<_StructureEntry> _regionEntries(Iterable<BinaryRegion> regions) => [
    for (final region in regions)
      (
        headline: region.name.isEmpty ? '未命名' : region.name,
        supportingText:
            'VA ${_hex(region.address)}  →  OFF ${_hex(region.offset)}',
        trailingText: _bytes(region.size),
        searchText:
            '${region.name} VA ${_hex(region.address)} OFF ${_hex(region.offset)} ${region.permissions}'
                .toLowerCase(),
      ),
  ];

  List<_StructureEntry> _textEntries(Iterable<String> values) => [
    for (final value in values)
      (
        headline: value,
        supportingText: null,
        trailingText: null,
        searchText: value.toLowerCase(),
      ),
  ];

  List<_StructureEntry> _symbolEntries(Iterable<BinarySymbol> symbols) => [
    for (final symbol in symbols)
      (
        headline: symbol.name.isEmpty ? '未命名' : symbol.name,
        supportingText: _hex(symbol.address),
        trailingText: symbol.type,
        searchText: '${symbol.name} ${_hex(symbol.address)} ${symbol.type}'
            .toLowerCase(),
      ),
  ];

  List<_StructureEntry> _relocationEntries(
    Iterable<BinaryRelocation> relocations,
  ) => [
    for (final relocation in relocations)
      (
        headline: relocation.type.isEmpty ? '未知类型' : relocation.type,
        supportingText:
            'VA ${_hex(relocation.address)}  →  OFF ${_hex(relocation.offset)}',
        trailingText: relocation.isIfunc ? 'IFUNC' : null,
        searchText:
            '${relocation.type} VA ${_hex(relocation.address)} OFF ${_hex(relocation.offset)}'
                .toLowerCase(),
      ),
  ];
}

typedef _StructureEntry = ({
  String headline,
  String? supportingText,
  String? trailingText,
  String searchText,
});

class _StructureGroup {
  const _StructureGroup(this.title, this.icon, this.items);

  final String title;
  final IconData icon;
  final List<_StructureEntry> items;
}

class StringView extends StatefulWidget {
  const StringView({
    super.key,
    required this.strings,
    required this.onTapAddress,
  });

  final List<BinaryString> strings;
  final void Function(BigInt address, String label) onTapAddress;

  @override
  State<StringView> createState() => _StringViewState();
}

class _StringViewState extends State<StringView> {
  List<BinaryString>? _matches;

  void _filter(String input) {
    final query = input.trim().toLowerCase();
    setState(() {
      _matches = query.isEmpty
          ? null
          : widget.strings
                .where(
                  (entry) =>
                      entry.value.toLowerCase().contains(query) ||
                      entry.section.toLowerCase().contains(query) ||
                      _hex(entry.address ?? entry.offset).contains(query),
                )
                .toList(growable: false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final entries = _matches ?? widget.strings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FilterField(
          label: '搜索字符串、节区或地址',
          count: '${entries.length} 条字符串',
          onChanged: _filter,
        ),
        Expanded(
          child: entries.isEmpty
              ? Center(child: Text(_matches == null ? '没有找到字符串' : '没有匹配的字符串'))
              : M3EList.scrollable(
                  listPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  itemCount: entries.length,
                  onTap: (index) {
                    final entry = entries[index];
                    if (entry.address != null) {
                      widget.onTapAddress(entry.address!, entry.value);
                    }
                  },
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    final details = [
                      _hex(entry.address ?? entry.offset),
                      if (entry.section.isNotEmpty) entry.section,
                      if (entry.encoding.isNotEmpty) entry.encoding,
                      '${entry.length} 字符',
                    ];
                    return M3EListItem(
                      headline: entry.value,
                      supportingText: details.join('  ·  '),
                      enabled: entry.address != null,
                    );
                  },
                ),
        ),
      ],
    );
  }
}

Future<void> showReferenceSheet(
  BuildContext context, {
  required String title,
  required Iterable<BinaryReference> references,
  required ValueChanged<BigInt> onOpenAddress,
}) {
  return M3EBottomSheet.show<void>(
    context,
    initialValue: M3EBottomSheetValue.expanded,
    expandToFullScreen: true,
    builder: (context) => _ReferenceSheetContent(
      title: title,
      references: references.toList(growable: false),
      onOpenAddress: onOpenAddress,
    ),
  );
}

class _ReferenceSheetContent extends StatefulWidget {
  const _ReferenceSheetContent({
    required this.title,
    required this.references,
    required this.onOpenAddress,
  });

  final String title;
  final List<BinaryReference> references;
  final ValueChanged<BigInt> onOpenAddress;

  @override
  State<_ReferenceSheetContent> createState() => _ReferenceSheetContentState();
}

class _ReferenceSheetContentState extends State<_ReferenceSheetContent> {
  List<BinaryReference>? _matches;

  void _filter(String input) {
    final query = input.trim().toLowerCase();
    setState(() {
      _matches = query.isEmpty
          ? null
          : widget.references
                .where(
                  (reference) => [
                    reference.sourceName,
                    reference.targetName,
                    reference.type,
                    reference.permission,
                    _hex(reference.source),
                    _hex(reference.target),
                  ].any((value) => value.toLowerCase().contains(query)),
                )
                .toList(growable: false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final references = _matches ?? widget.references;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
            child: Text(
              widget.title,
              maxLines: 1,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          _FilterField(
            label: '搜索地址、符号或引用类型',
            count: '${references.length} 条交叉引用',
            onChanged: _filter,
          ),
          Expanded(
            child: references.isEmpty
                ? Center(
                    child: Text(_matches == null ? '没有找到交叉引用' : '没有匹配的交叉引用'),
                  )
                : M3EList.scrollable(
                    itemCount: references.length,
                    listPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    onTap: (index) => _open(references[index].source),
                    itemBuilder: (context, index) {
                      final reference = references[index];
                      final sourceLabel = reference.sourceName.isEmpty
                          ? _hex(reference.source)
                          : reference.sourceName;
                      final targetLabel = reference.targetName.isEmpty
                          ? _hex(reference.target)
                          : reference.targetName;
                      return M3EListItem(
                        leading: const Icon(M3EIcons.call_made_rounded),
                        headline: '$sourceLabel → $targetLabel',
                        supportingText:
                            '${_hex(reference.source)} → ${_hex(reference.target)}'
                            '  ·  ${reference.type.isEmpty ? '未知类型' : reference.type}'
                            '${reference.permission.isEmpty ? '' : ' · ${reference.permission}'}',
                        trailing: IconButton(
                          tooltip: '查看引用位置',
                          icon: const Icon(M3EIcons.arrow_forward_rounded),
                          onPressed: () => _open(reference.source),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  void _open(BigInt address) {
    Navigator.of(context).pop();
    widget.onOpenAddress(address);
  }
}

class FunctionView extends StatefulWidget {
  const FunctionView({
    super.key,
    required this.analysis,
    required this.active,
    this.initialAddress,
    required this.readCode,
  });

  final BinaryAnalysis analysis;
  final bool active;
  final BigInt? initialAddress;
  final Future<FunctionCode> Function(BigInt?) readCode;

  @override
  State<FunctionView> createState() => _FunctionViewState();
}

enum _FunctionCodeView { disassembly, decompilation, graph }

class _FunctionViewState extends State<FunctionView> {
  final _code = <BigInt?, Future<FunctionCode>>{};
  final _search = TextEditingController();
  BinaryFunction? _selected;
  bool _showDetail = false;
  _FunctionCodeView _codeView = _FunctionCodeView.disassembly;
  List<BinaryFunction>? _matches;

  @override
  void initState() {
    super.initState();
    final analysis = widget.analysis;
    final initialAddress = widget.initialAddress;
    _selected = initialAddress == null
        ? analysis.functions
                  .where((f) => analysis.entries.contains(f.address))
                  .firstOrNull ??
              analysis.functions.firstOrNull
        : analysis.functions
                  .where(
                    (function) =>
                        function.address <= initialAddress &&
                        initialAddress <
                            function.address + BigInt.from(function.size),
                  )
                  .firstOrNull ??
              analysis.functions
                  .where((function) => function.address <= initialAddress)
                  .lastOrNull ??
              analysis.functions.firstOrNull;
    _showDetail = initialAddress != null && _selected != null;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _filter(String input) {
    final query = input.trim().toLowerCase();
    setState(() {
      _matches = query.isEmpty
          ? null
          : widget.analysis.functions
                .where(
                  (f) =>
                      f.name.toLowerCase().contains(query) ||
                      _hex(f.address).contains(query),
                )
                .toList(growable: false);
    });
  }

  void _pick(BinaryFunction function) => setState(() {
    _selected = function;
    _showDetail = true;
  });

  void _showFunctionReferences(BinaryFunction function) {
    final start = function.address;
    final end = start + BigInt.from(function.size);
    showReferenceSheet(
      context,
      title: '函数引用 · ${function.name.isEmpty ? _hex(start) : function.name}',
      references: widget.analysis.references.where((reference) {
        bool contains(BigInt address) =>
            address == start ||
            (function.size > 0 && start <= address && address < end);
        return contains(reference.source) || contains(reference.target);
      }),
      onOpenAddress: (address) {
        final caller = widget.analysis.functions
            .where(
              (candidate) =>
                  candidate.address <= address &&
                  address < candidate.address + BigInt.from(candidate.size),
            )
            .firstOrNull;
        if (caller != null) _pick(caller);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        final hasFunctions = widget.analysis.functions.isNotEmpty;
        final showCode = wide || _showDetail || !hasFunctions;
        final code = showCode
            ? _buildCode(showBack: !wide && hasFunctions)
            : null;
        if (!hasFunctions) return code!;
        if (!wide) return code ?? _buildList();
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 294, child: _buildList()),
            const VerticalDivider(width: 1),
            Expanded(child: code!),
          ],
        );
      },
    );
  }

  Widget _buildList() {
    final functions = _matches ?? widget.analysis.functions;
    final selectedColor = Theme.of(context).colorScheme.secondaryContainer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FilterField(
          label: '搜索函数或地址',
          count: '${functions.length} 个函数',
          controller: _search,
          onChanged: _filter,
        ),
        Expanded(
          child: functions.isEmpty
              ? const Center(child: Text('没有匹配的函数'))
              : M3EList.scrollable(
                  itemCount: functions.length,
                  listPadding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                  colorBuilder: (index) =>
                      functions[index] == _selected ? selectedColor : null,
                  onTap: (index) => _pick(functions[index]),
                  onLongPress: defaultTargetPlatform == TargetPlatform.android
                      ? (index) => _showFunctionReferences(functions[index])
                      : null,
                  itemBuilder: (context, index) {
                    final function = functions[index];
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onSecondaryTapUp:
                          defaultTargetPlatform == TargetPlatform.linux
                          ? (_) => _showFunctionReferences(function)
                          : null,
                      child: SizedBox(
                        width: double.infinity,
                        child: M3EListItem(
                          key: ValueKey(function.address),
                          selected: function == _selected,
                          headline: function.name.isEmpty
                              ? _hex(function.address)
                              : function.name,
                          supportingText:
                              '${_hex(function.address)}  ·  ${_bytes(function.size)}',
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildCode({required bool showBack}) {
    final function = _selected;
    final address = function?.address;
    // The IndexedStack prepares all pages, so only request code when visible.
    final result = widget.active
        ? _code.putIfAbsent(address, () => widget.readCode(address))
        : _code[address];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              if (showBack) ...[
                IconButton(
                  onPressed: () => setState(() => _showDetail = false),
                  icon: const Icon(M3EIcons.arrow_back_rounded),
                  tooltip: '返回函数列表',
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  function == null
                      ? '初始偏移'
                      : function.name.isEmpty
                      ? _hex(function.address)
                      : function.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (address != null) Text(_hex(address), style: _mono),
            ],
          ),
        ),
        if (result != null)
          Expanded(
            child: FutureBuilder<FunctionCode>(
              future: result,
              builder: (context, snapshot) {
                final ready = snapshot.connectionState == ConnectionState.done;
                final data = ready ? snapshot.data : null;
                final graph = data?.graph;
                final instructions = data?.instructions ?? const [];
                final text = switch (_codeView) {
                  _FunctionCodeView.disassembly => data?.text.disassembly ?? '',
                  _FunctionCodeView.decompilation =>
                    data?.text.decompilation ?? '',
                  _FunctionCodeView.graph => '',
                };
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 232,
                                ),
                                child: M3ESegmentedButton<_FunctionCodeView>(
                                  segments: const [
                                    M3ESegment(
                                      value: _FunctionCodeView.disassembly,
                                      label: '反汇编',
                                    ),
                                    M3ESegment(
                                      value: _FunctionCodeView.decompilation,
                                      label: '反编译',
                                    ),
                                    M3ESegment(
                                      value: _FunctionCodeView.graph,
                                      label: '流程图',
                                    ),
                                  ],
                                  selected: {_codeView},
                                  onSelectionChanged: (values) => setState(() {
                                    _codeView = values.single;
                                  }),
                                  showSelectedIcon: false,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: '复制代码',
                            icon: const Icon(M3EIcons.content_copy_rounded),
                            onPressed: text.trim().isEmpty
                                ? null
                                : () async {
                                    await Clipboard.setData(
                                      ClipboardData(text: text),
                                    );
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(content: Text('已复制代码')),
                                      );
                                    }
                                  },
                          ),
                        ],
                      ),
                    ),
                    if (_codeView == _FunctionCodeView.decompilation)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                        child: Text(
                          'r2ghidra · C 伪代码',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    if (!ready)
                      const Expanded(
                        child: Center(
                          child: M3EProgressIndicator.circularWavy(
                            semanticsLabel: '正在读取代码',
                          ),
                        ),
                      )
                    else if (snapshot.hasError)
                      Expanded(
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SelectableText('无法读取代码：${snapshot.error}'),
                                M3EButton.tonal(
                                  label: const Text('重试'),
                                  onPressed: () =>
                                      setState(() => _code.remove(address)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else if (_codeView == _FunctionCodeView.graph)
                      Expanded(
                        child: graph == null || graph.blocks.isEmpty
                            ? const Center(child: Text('没有可用的流程图数据'))
                            : ControlFlowView(
                                key: ValueKey(address),
                                graph: graph,
                              ),
                      )
                    else if (_codeView == _FunctionCodeView.disassembly &&
                        instructions.isNotEmpty)
                      Expanded(
                        child: DisassemblyView(
                          key: ValueKey(address),
                          instructions: instructions,
                        ),
                      )
                    else if (text.trim().isEmpty)
                      Expanded(
                        child: Center(
                          child: Text(
                            _codeView == _FunctionCodeView.decompilation
                                ? '没有可用的伪 C 输出'
                                : '没有可用的反汇编输出',
                          ),
                        ),
                      )
                    else
                      Expanded(
                        child: _CodeSurface(
                          key: ValueKey((address, _codeView)),
                          text: text,
                          highlightAsC:
                              _codeView == _FunctionCodeView.decompilation,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }
}

class _FilterField extends StatelessWidget {
  const _FilterField({
    required this.label,
    required this.count,
    required this.onChanged,
    this.controller,
  });

  final String label;
  final String count;
  final ValueChanged<String> onChanged;
  final TextEditingController? controller;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          M3ETextField(
            controller: controller,
            label: label,
            leading: const Icon(M3EIcons.search_rounded),
            showClearButton: true,
            onChanged: onChanged,
          ),
          const SizedBox(height: 8),
          Text(count, style: Theme.of(context).textTheme.labelMedium),
        ],
      ),
    );
  }
}

class _CodeSurface extends StatelessWidget {
  const _CodeSurface({
    super.key,
    required this.text,
    required this.highlightAsC,
  });

  final String text;
  final bool highlightAsC;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: M3ECard(
        variant: M3ECardVariant.filled,
        color: colors.surfaceContainerLow,
        padding: EdgeInsets.zero,
        child: SizedBox.expand(
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.all(16),
            child: SingleChildScrollView(
              primary: false,
              scrollDirection: Axis.horizontal,
              child: SelectableText.rich(
                highlightAsC ? highlightC(text, colors) : TextSpan(text: text),
                style: _mono.copyWith(
                  fontSize: 13,
                  height: 1.55,
                  color: colors.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
