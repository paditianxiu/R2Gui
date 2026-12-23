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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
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
    return Container(
      width: double.infinity,
      color: colors.surfaceContainerLowest,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(17),
            ),
            child: Icon(
              M3EIcons.insert_drive_file_outlined,
              color: colors.onPrimaryContainer,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: theme.textTheme.headlineSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  metadata.join('  /  '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class StructureView extends StatefulWidget {
  const StructureView({super.key, required this.analysis});

  final BinaryAnalysis analysis;

  @override
  State<StructureView> createState() => _StructureViewState();
}

class _StructureViewState extends State<StructureView> {
  int _category = 0;

  @override
  Widget build(BuildContext context) {
    final analysis = widget.analysis;
    final regions = _category == 0 ? analysis.sections : analysis.segments;
    final symbols = _category == 2 ? analysis.imports : analysis.exports;
    final counts = [
      analysis.sections.length,
      analysis.segments.length,
      analysis.imports.length,
      analysis.exports.length,
    ];
    const labels = ['节区', '段', '导入', '导出'];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: M3ECard(
            variant: M3ECardVariant.filled,
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 28,
                runSpacing: 12,
                children: [
                  _Fact(
                    '文件类型',
                    analysis.fileType.isEmpty
                        ? analysis.format
                        : analysis.fileType,
                  ),
                  _Fact('字节序', analysis.endian.isEmpty ? '—' : analysis.endian),
                  _Fact(
                    '入口点',
                    analysis.entries.isEmpty
                        ? '—'
                        : _hex(analysis.entries.first),
                  ),
                  if (analysis.entries.length > 1)
                    _Fact('入口点数量', '${analysis.entries.length}'),
                ],
              ),
            ),
          ),
        ),
        M3ETabs(
          tabs: [
            for (var i = 0; i < labels.length; i++)
              M3ETab(label: '${labels[i]} ${counts[i]}'),
          ],
          selectedIndex: _category,
          onTabSelected: (index) => setState(() => _category = index),
          variant: M3ETabsVariant.secondary,
        ),
        Expanded(
          child: counts[_category] == 0
              ? Center(child: Text('没有${labels[_category]}记录'))
              : ListView.builder(
                  key: ValueKey(_category),
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                  itemCount: counts[_category],
                  itemBuilder: (context, index) {
                    if (_category < 2) {
                      final row = regions[index];
                      return ListTile(
                        title: Text(
                          row.name.isEmpty ? '未命名' : row.name,
                          style: _mono,
                        ),
                        subtitle: Text(
                          'VA ${_hex(row.address)}  ·  文件偏移 ${_hex(row.offset)}',
                          style: _mono,
                        ),
                        trailing: Text(
                          '${row.permissions}\n${_bytes(row.size)}',
                          textAlign: TextAlign.end,
                        ),
                      );
                    }
                    final row = symbols[index];
                    return ListTile(
                      title: Text(
                        row.name.isEmpty ? '未命名' : row.name,
                        style: _mono,
                      ),
                      subtitle: row.address == null
                          ? null
                          : Text(_hex(row.address), style: _mono),
                      trailing: Text(row.type),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        Text(value, style: theme.textTheme.titleSmall),
      ],
    );
  }
}

class StringView extends StatefulWidget {
  const StringView({super.key, required this.strings});

  final List<BinaryString> strings;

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
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  itemCount: entries.length,
                  separatorBuilder: (context, index) =>
                      const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    final details = [
                      _hex(entry.address ?? entry.offset),
                      if (entry.section.isNotEmpty) entry.section,
                      if (entry.encoding.isNotEmpty) entry.encoding,
                      '${entry.length} 字符',
                    ];
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 9,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SelectableText(entry.value, style: _mono),
                          Text(
                            details.join('  ·  '),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class FunctionView extends StatefulWidget {
  const FunctionView({
    super.key,
    required this.analysis,
    required this.active,
    required this.readCode,
  });

  final BinaryAnalysis analysis;
  final bool active;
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
    _selected =
        analysis.functions
            .where((f) => analysis.entries.contains(f.address))
            .firstOrNull ??
        analysis.functions.firstOrNull;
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
              : ListView.builder(
                  itemCount: functions.length,
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                  itemBuilder: (context, index) {
                    final function = functions[index];
                    return ListTile(
                      key: ValueKey(function.address),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      selected: function == _selected,
                      selectedTileColor: Theme.of(context)
                          .colorScheme
                          .secondaryContainer,
                      title: Text(
                        function.name.isEmpty
                            ? _hex(function.address)
                            : function.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _mono,
                      ),
                      subtitle: Text(
                        '${_hex(function.address)}  ·  ${_bytes(function.size)}',
                        style: _mono,
                      ),
                      onTap: () => _pick(function),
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
