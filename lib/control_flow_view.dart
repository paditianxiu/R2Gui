import 'dart:math' as math;

import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:r2gui_ffi/r2gui_ffi.dart';

import 'disassembly_view.dart';

/// Displays the basic blocks and directed edges of a single function.
class ControlFlowView extends StatefulWidget {
  const ControlFlowView({super.key, required this.graph});

  final ControlFlowGraph graph;

  @override
  State<ControlFlowView> createState() => _ControlFlowViewState();
}

class _ControlFlowViewState extends State<ControlFlowView> {
  static const _minScale = 0.08;
  static const _maxScale = 3.0;
  final _transform = TransformationController();
  late _GraphLayout _layout;
  BigInt? _selected;

  @override
  void initState() {
    super.initState();
    _layout = _GraphLayout(widget.graph);
  }

  @override
  void didUpdateWidget(covariant ControlFlowView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.graph == widget.graph) return;
    _layout = _GraphLayout(widget.graph);
    _selected = null;
    _transform.value = Matrix4.identity();
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _zoom(Size viewport, double factor) {
    final center = viewport.center(Offset.zero);
    final anchor = _transform.toScene(center);
    final scale = (_transform.value.getMaxScaleOnAxis() * factor).clamp(
      _minScale,
      _maxScale,
    );
    _setTransform(scale, center - anchor * scale);
  }

  void _fit(Size viewport) {
    final canvas = _layout.size;
    final scale = math
        .min(viewport.width / canvas.width, viewport.height / canvas.height)
        .clamp(_minScale, 1.0);
    final offset =
        viewport.center(Offset.zero) - (canvas * scale).center(Offset.zero);
    _setTransform(scale, offset);
  }

  void _setTransform(double scale, Offset offset) {
    _transform.value = Matrix4.diagonal3Values(scale, scale, scale)
      ..setTranslationRaw(offset.dx, offset.dy, 0);
  }

  void _showBlock(BasicBlock block) {
    setState(() => _selected = block.address);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('基本块 0x${block.address.toRadixString(16)}'),
        contentPadding: EdgeInsets.zero,
        content: SizedBox(
          width: 640,
          height: 380,
          child: block.instructions.isEmpty
              ? const Center(child: Text('没有可用的指令'))
              : DisassemblyView(instructions: block.instructions),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final graph = widget.graph;
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: M3ECard(
        variant: M3ECardVariant.filled,
        color: colors.surfaceContainerLow,
        padding: EdgeInsets.zero,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final viewport = constraints.biggest;
            return Stack(
              fit: StackFit.expand,
              children: [
                InteractiveViewer(
                  transformationController: _transform,
                  constrained: false,
                  boundaryMargin: const EdgeInsets.all(double.infinity),
                  minScale: _minScale,
                  maxScale: _maxScale,
                  child: SizedBox.fromSize(
                    size: _layout.size,
                    child: CustomPaint(
                      painter: _GraphPainter(_layout, colors, _selected),
                      child: Stack(
                        children: [
                          for (final block in graph.blocks)
                            Positioned.fromRect(
                              rect: _layout.nodes[block.address]!.bounds,
                              child: _BlockCard(
                                block: block,
                                entry: block.address == graph.address,
                                selected: block.address == _selected,
                                onTap: () => _showBlock(block),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                PositionedDirectional(
                  end: 8,
                  top: 8,
                  child: M3ECard(
                    variant: M3ECardVariant.filled,
                    color: colors.surfaceContainerHighest,
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        IconButton(
                          tooltip: '放大',
                          icon: const Icon(Icons.add),
                          onPressed: () => _zoom(viewport, 1.25),
                        ),
                        IconButton(
                          tooltip: '缩小',
                          icon: const Icon(Icons.remove),
                          onPressed: () => _zoom(viewport, 0.8),
                        ),
                        IconButton(
                          tooltip: '适应画布',
                          icon: const Icon(Icons.fit_screen_outlined),
                          onPressed: () => _fit(viewport),
                        ),
                      ],
                    ),
                  ),
                ),
                PositionedDirectional(
                  start: 8,
                  end: 8,
                  bottom: 8,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: IgnorePointer(
                      child: M3ECard(
                        variant: M3ECardVariant.filled,
                        color: colors.surfaceContainerHighest,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Wrap(
                          spacing: 12,
                          children: [
                            Text('${graph.blocks.length} 个基本块'),
                            if (_layout.hasEdge(_EdgeType.jump))
                              Text(
                                '跳转',
                                style: TextStyle(color: colors.primary),
                              ),
                            if (_layout.hasEdge(_EdgeType.fallThrough))
                              Text('顺序', style: TextStyle(color: colors.error)),
                            if (_layout.hasEdge(_EdgeType.switchCase))
                              Text(
                                '分支表',
                                style: TextStyle(color: colors.tertiary),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BlockCard extends StatelessWidget {
  const _BlockCard({
    required this.block,
    required this.entry,
    required this.selected,
    required this.onTap,
  });

  static const previewLength = 8;
  final BasicBlock block;
  final bool entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final codeStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: 11,
      height: 1.45,
      color: selected ? colors.onSecondaryContainer : colors.onSurface,
    );
    final border = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(
        color: selected || entry ? colors.primary : colors.outlineVariant,
        width: selected ? 2 : 1,
      ),
    );
    return Material(
      color: selected ? colors.secondaryContainer : colors.surfaceContainer,
      shape: border,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.25,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '0x${block.address.toRadixString(16)}',
                        style: codeStyle.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (entry)
                      Text('入口', style: TextStyle(color: colors.primary)),
                  ],
                ),
                const Divider(height: 10),
                for (final op in block.instructions.take(previewLength))
                  Text.rich(
                    TextSpan(
                      style: codeStyle,
                      children: [
                        TextSpan(
                          text: '${op.address.toRadixString(16)}  ',
                          style: TextStyle(color: colors.primary),
                        ),
                        TextSpan(text: op.assembly),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (block.instructions.isEmpty)
                  Text('没有可用的指令', style: codeStyle),
                if (block.instructions.length > previewLength)
                  Text(
                    '还有 ${block.instructions.length - previewLength} 条指令',
                    style: codeStyle,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _EdgeType { jump, fallThrough, switchCase }

typedef _Edge = ({BigInt from, BigInt to, _EdgeType type});
typedef _Node = ({int row, Rect bounds});

class _GraphLayout {
  _GraphLayout(ControlFlowGraph graph) {
    final byAddress = {for (final block in graph.blocks) block.address: block};
    final outgoing = <BigInt, List<BigInt>>{};
    for (final block in byAddress.values) {
      final targets = <BigInt?, _EdgeType>{
        for (final target in block.switchTargets) target: _EdgeType.switchCase,
        block.fail: _EdgeType.fallThrough,
        block.jump: _EdgeType.jump,
      };
      final successors = outgoing[block.address] = [];
      for (final MapEntry(key: target, value: type) in targets.entries) {
        if (target == null || !byAddress.containsKey(target)) continue;
        successors.add(target);
        edges.add((from: block.address, to: target, type: type));
      }
    }

    // Assign each block once so cycles and self-loops cannot inflate the rows.
    final rows = <List<BasicBlock>>[];
    final visited = <BigInt>{};
    final entry = byAddress[graph.address];
    for (final root in [?entry, ...byAddress.values]) {
      if (!visited.add(root.address)) continue;
      var frontier = [root];
      while (frontier.isNotEmpty) {
        rows.add(frontier);
        frontier = [
          for (final block in frontier)
            for (final target in outgoing[block.address]!)
              if (visited.add(target)) byAddress[target]!,
        ];
      }
    }

    var y = 32.0;
    var right = 0.0;
    for (final (row, blocks) in rows.indexed) {
      var x = 24.0;
      var height = 0.0;
      for (final block in blocks) {
        final preview = math.min(
          block.instructions.length,
          _BlockCard.previewLength,
        );
        final lines = block.instructions.length > preview
            ? preview + 1
            : math.max(1, preview);
        final bounds = Rect.fromLTWH(x, y, 280, 54 + lines * 22.0);
        nodes[block.address] = (row: row, bounds: bounds);
        right = math.max(right, bounds.right);
        height = math.max(height, bounds.height);
        x = bounds.right + 48;
      }
      rowBottoms.add(y + height);
      y += height + 76;
    }
    size = Size(right + 88, y);
  }

  final nodes = <BigInt, _Node>{};
  final edges = <_Edge>[];
  final rowBottoms = <double>[];
  late final Size size;

  bool hasEdge(_EdgeType type) => edges.any((edge) => edge.type == type);
}

class _GraphPainter extends CustomPainter {
  _GraphPainter(this.layout, this.colors, this.selected);

  final _GraphLayout layout;
  final ColorScheme colors;
  final BigInt? selected;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (index, edge) in layout.edges.indexed) {
      final source = layout.nodes[edge.from]!;
      final target = layout.nodes[edge.to]!;
      final portOffset = switch (edge.type) {
        _EdgeType.jump => -18.0,
        _EdgeType.fallThrough => 18.0,
        _EdgeType.switchCase => 0.0,
      };
      final start = source.bounds.bottomCenter.translate(portOffset, 0);
      final end = target.bounds.topCenter.translate(portOffset, 0);
      final color = switch (edge.type) {
        _EdgeType.jump => colors.primary,
        _EdgeType.fallThrough => colors.error,
        _EdgeType.switchCase => colors.tertiary,
      };
      final highlighted =
          selected != null && (edge.from == selected || edge.to == selected);
      final paint = Paint()
        ..color = color
        ..strokeWidth = highlighted ? 3 : 1.8
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      final path = Path()..moveTo(start.dx, start.dy);
      if (target.row == source.row + 1) {
        final middle = (layout.rowBottoms[source.row] + end.dy) / 2;
        path.cubicTo(start.dx, middle, end.dx, middle, end.dx, end.dy);
      } else {
        // Bypass the rows along the right margin for back edges and long jumps.
        final lane = (index % 5) * 6.0;
        final channel = size.width - 56 + lane;
        final below = layout.rowBottoms[source.row] + 18 + lane;
        final above = end.dy - 10 - lane / 2;
        path
          ..lineTo(start.dx, below)
          ..lineTo(channel, below)
          ..lineTo(channel, above)
          ..lineTo(end.dx, above)
          ..lineTo(end.dx, end.dy);
      }
      path
        ..moveTo(end.dx - 4, end.dy - 7)
        ..lineTo(end.dx, end.dy)
        ..lineTo(end.dx + 4, end.dy - 7);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GraphPainter oldDelegate) =>
      oldDelegate.selected != selected ||
      oldDelegate.layout != layout ||
      oldDelegate.colors != colors;
}
