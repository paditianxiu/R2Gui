import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:r2gui_ffi/r2gui_ffi.dart';

import 'analysis_views.dart';

/// A file stays available until its last queued analysis finishes. Android's
/// SAF documents can require a private copy for function lookups after opening.
class _AnalysisFile {
  _AnalysisFile(this.path, this._directory);

  final String path;
  final Directory? _directory;
  Future<void> _pending = Future.value();

  static Future<_AnalysisFile> open(PlatformFile file) async {
    if (file.path case final path?) return _AnalysisFile(path, null);

    final directory = await Directory.systemTemp.createTemp('r2gui-');
    try {
      final copy = File('${directory.path}/input');
      final sink = copy.openWrite();
      try {
        await sink.addStream(file.readAsByteStream());
      } finally {
        await sink.close();
      }
      return _AnalysisFile(copy.path, directory);
    } catch (_) {
      await directory.delete(recursive: true);
      rethrow;
    }
  }

  Future<T> run<T>(Future<T> Function(String) action) {
    final next = _pending.then((_) => action(path));
    _pending = next.then((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<void> close() async {
    await _pending;
    final directory = _directory;
    if (directory != null) {
      try {
        await directory.delete(recursive: true);
      } on FileSystemException catch (error) {
        debugPrint('R2Gui: $error');
      }
    }
  }
}

class AnalysisWorkspace extends StatefulWidget {
  const AnalysisWorkspace({super.key});

  @override
  State<AnalysisWorkspace> createState() => _AnalysisWorkspaceState();
}

class _AnalysisWorkspaceState extends State<AnalysisWorkspace> {
  _AnalysisFile? _file;
  String? _filename;
  BinaryAnalysis? _analysis;
  bool _opening = false;
  bool _analyzing = false;
  String? _error;
  int _page = 0;
  BigInt? _functionAddress;

  Future<void> _open() async {
    if (_opening) return;
    setState(() => _opening = true);
    _AnalysisFile? candidate;
    try {
      final picked = await FilePicker.pickFile();
      if (picked == null || !mounted) return;
      setState(() {
        _analyzing = true;
        _error = null;
      });
      final file = candidate = await _AnalysisFile.open(picked);
      if (!mounted) return;
      final analysis = await file.run(Radare2.analyzeFile);
      if (!mounted) return;
      final previous = _file;
      setState(() {
        _file = file;
        _filename = picked.name;
        _analysis = analysis;
        _page = 0;
        _functionAddress = null;
      });
      candidate = null;
      if (previous != null) unawaited(previous.close());
    } catch (error) {
      if (mounted) setState(() => _error = '无法分析文件：$error');
    } finally {
      if (candidate != null) unawaited(candidate.close());
      if (mounted) {
        setState(() {
          _opening = false;
          _analyzing = false;
        });
      }
    }
  }

  @override
  void dispose() {
    final file = _file;
    if (file != null) unawaited(file.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final analysis = _analysis;
    final file = _file;
    final theme = Theme.of(context);
    final openFile = Radare2.isSupported && !_opening ? _open : null;
    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: M3EAppBar.top(
        leading: Padding(
          padding: const EdgeInsetsDirectional.only(start: 12),
          child: Icon(
            M3EIcons.memory_rounded,
            color: theme.colorScheme.primary,
          ),
        ),
        titleText: 'R2Gui',
        backgroundColor: theme.colorScheme.surfaceContainerLowest,
        actions: [
          if (analysis != null && _opening)
            const M3ELoadingIndicator(
              variant: M3ELoadingIndicatorVariant.contained,
              semanticLabel: '正在分析文件',
            )
          else if (analysis != null)
            M3EButton.tonal(
              icon: const Icon(M3EIcons.folder_open_rounded),
              label: const Text('打开文件'),
              onPressed: openFile,
            ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (_error case final error?)
              MaterialBanner(
                content: SelectableText(error),
                leading: const Icon(M3EIcons.error_outline),
                actions: [
                  TextButton(
                    onPressed: () => setState(() => _error = null),
                    child: const Text('关闭'),
                  ),
                ],
              ),
            if (analysis != null && file != null) ...[
              M3ETabs(
                selectedIndex: _page,
                onTabSelected: (page) => setState(() => _page = page),
                variant: M3ETabsVariant.secondary,
                tabs: const [
                  M3ETab(
                    label: '结构',
                    icon: Icon(M3EIcons.account_tree_outlined),
                  ),
                  M3ETab(label: '函数', icon: Icon(M3EIcons.code_rounded)),
                  M3ETab(
                    label: '字符串',
                    icon: Icon(M3EIcons.text_fields_rounded),
                  ),
                ],
              ),
              Expanded(
                child: IndexedStack(
                  index: _page,
                  children: [
                    StructureView(
                      key: ValueKey((file, 0)),
                      analysis: analysis,
                      filename: _filename!,
                    ),
                    FunctionView(
                      key: ValueKey((file, 1, _functionAddress)),
                      analysis: analysis,
                      active: _page == 1,
                      initialAddress: _functionAddress,
                      readCode: (address) => file.run(
                        (path) =>
                            Radare2.readFunctionCode(path, address: address),
                      ),
                    ),
                    StringView(
                      key: ValueKey((file, 2)),
                      strings: analysis.strings,
                      onTapAddress: (address, label) => showReferenceSheet(
                        context,
                        title: '字符串引用 · $label',
                        references: analysis.references.where(
                          (reference) =>
                              reference.source == address ||
                              reference.target == address,
                        ),
                        onOpenAddress: _openFunctionAt,
                      ),
                    ),
                  ],
                ),
              ),
            ] else
              Expanded(
                child: _StartView(openFile: openFile, analyzing: _analyzing),
              ),
          ],
        ),
      ),
    );
  }

  void _openFunctionAt(BigInt address) {
    setState(() {
      _page = 1;
      _functionAddress = address;
    });
  }
}

class _StartView extends StatelessWidget {
  const _StartView({required this.openFile, required this.analyzing});

  final VoidCallback? openFile;
  final bool analyzing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (constraints.maxHeight - 40).clamp(0, double.infinity),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 530),
              child: M3EShapeContainer(
                color: colors.surfaceContainerLow,
                kind: M3EShapeKind.gem,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 30,
                    vertical: 50,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      M3EShapeContainer(
                        width: 78,
                        height: 78,
                        color: colors.primaryContainer,
                        kind: M3EShapeKind.cookie12Sided,
                        child: Icon(
                          M3EIcons.memory_rounded,
                          size: 42,
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        '二进制分析',
                        style: theme.textTheme.headlineMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        !Radare2.isSupported
                            ? '支持 Linux 和 Android。'
                            : analyzing
                            ? '正在读取结构并识别函数和字符串…'
                            : '打开本地文件，查看结构、函数和字符串。',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 24),
                      if (Radare2.isSupported)
                        analyzing
                            ? const M3ELoadingIndicator(
                                variant: M3ELoadingIndicatorVariant.contained,
                                semanticLabel: '正在分析文件',
                              )
                            : M3EButton.filled(
                                key: const ValueKey('open-file'),
                                icon: const Icon(M3EIcons.folder_open_rounded),
                                label: const Text('打开文件'),
                                onPressed: openFile,
                              ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
