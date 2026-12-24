import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:r2_flutter/analysis_views.dart';
import 'package:r2_flutter/control_flow_view.dart';
import 'package:r2_flutter/main.dart';
import 'package:r2gui_ffi/r2gui_ffi.dart';

void main() {
  testWidgets('R2Gui shows its file inspection entry point', (tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    expect(find.text('R2Gui'), findsOneWidget);
    final button = tester.widget<M3EButton>(
      find.byKey(const ValueKey('open-file')),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('A function exposes code and its flow graph at a narrow width', (
    tester,
  ) async {
    const pseudoC =
        'uint64_t entry0(void) {\n'
        '    puts("return 0x0"); /* if 7 */\n'
        "    return '\\n' + 0x2a;\n"
        '}';
    tester.view.physicalSize = const Size(390, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final analysis = BinaryAnalysis.fromRadare2(
      infoJson: '{"core":{"format":"elf64"}}',
      sectionsJson: '[]',
      segmentsJson: '[]',
      entriesJson: '[{"vaddr":"0x1000"}]',
      importsJson: '[]',
      exportsJson: '[]',
      functionsJson: '[{"addr":"0x1000","name":"entry0","size":"0xc"}]',
      stringsJson: '[]',
      referencesJson: '[{"from":"0x1004","addr":"0x2000","type":"CALL","perm":"EXEC","name":"entry0","refname":"target"}]',
    );
    final requests = <BigInt?>[];
    await tester.pumpWidget(
      M3EMaterialApp(
        data: M3EThemeData.light(),
        home: Scaffold(
          body: FunctionView(
            active: true,
            analysis: analysis,
            readCode: (address) async {
              requests.add(address);
              return FunctionCode(
                text: (disassembly: 'mov eax, 42', decompilation: pseudoC),
                instructions: [
                  (
                    address: BigInt.from(0x1004),
                    bytes: 'b82a000000',
                    assembly: 'mov eax, 42',
                  ),
                ],
                graph: (
                  address: BigInt.from(0x1000),
                  blocks: [
                    BasicBlock(
                      address: BigInt.from(0x1020),
                      size: 8,
                      jump: BigInt.from(0x1020),
                      instructions: [
                        (
                          address: BigInt.from(0x1020),
                          bytes: 'ebfe',
                          assembly: 'jmp 0x1020',
                        ),
                      ],
                    ),
                    BasicBlock(
                      address: BigInt.from(0x1000),
                      size: 8,
                      jump: BigInt.from(0x1010),
                      fail: BigInt.from(0x1008),
                      switchTargets: [BigInt.from(0x1030)],
                      instructions: [
                        for (var offset = 0; offset < 10; offset++)
                          (
                            address: BigInt.from(0x1000 + offset),
                            bytes: '90',
                            assembly: 'nop',
                          ),
                      ],
                    ),
                    BasicBlock(
                      address: BigInt.from(0x1008),
                      size: 8,
                      jump: BigInt.from(0x1000),
                      instructions: [
                        (
                          address: BigInt.from(0x1008),
                          bytes: 'ebf6',
                          assembly: 'jmp 0x1000',
                        ),
                      ],
                    ),
                    BasicBlock(
                      address: BigInt.from(0x1010),
                      size: 8,
                      jump: BigInt.from(0x1020),
                      instructions: [
                        (
                          address: BigInt.from(0x1010),
                          bytes: 'e90b',
                          assembly: 'jmp 0x1020',
                        ),
                      ],
                    ),
                    BasicBlock(
                      address: BigInt.from(0x1030),
                      size: 0,
                      instructions: const [],
                    ),
                    BasicBlock(
                      address: BigInt.from(0x1040),
                      size: 0,
                      instructions: const [],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('entry0'));
    await tester.pumpAndSettle();
    expect(find.text('地址'), findsOneWidget);
    expect(find.text('汇编指令'), findsOneWidget);
    expect(find.text('b82a000000'), findsOneWidget);
    final address = tester.widget<Text>(find.text('0x1004'));
    final instruction = tester.widget<Text>(find.text('mov eax, 42'));
    final mnemonic = (instruction.textSpan! as TextSpan).children!.first;
    expect(mnemonic.style?.color, isNotNull);
    expect(address.style?.color, isNot(mnemonic.style?.color));
    await tester.tap(find.text('反编译'));
    await tester.pumpAndSettle();
    expect(find.text('r2ghidra · C 伪代码'), findsOneWidget);
    final output = tester.widget<SelectableText>(
      find.byWidgetPredicate(
        (widget) =>
            widget is SelectableText &&
            widget.textSpan?.toPlainText() == pseudoC,
      ),
    );
    final highlighted = output.textSpan!;
    expect(highlighted.toPlainText(), pseudoC);
    final styles = {
      for (final span in highlighted.children!.whereType<TextSpan>())
        if (span.style != null) span.text: span.style!,
    };
    expect(styles['/* if 7 */']?.color, isNotNull);
    expect(styles['/* if 7 */']?.fontStyle, isNot(FontStyle.italic));
    expect(styles, isNot(contains('if')));
    expect(styles, isNot(contains('0x0')));
    final tokenColors = [
      for (final token in ['return', 'uint64_t', '"return 0x0"', '0x2a'])
        styles[token]?.color,
    ];
    expect(tokenColors, everyElement(isNotNull));
    expect(tokenColors.toSet(), hasLength(4));
    expect(styles["'\\n'"]?.color, styles['"return 0x0"']?.color);
    expect(requests, [BigInt.from(0x1000)]);
    await tester.tap(find.text('流程图'));
    await tester.pumpAndSettle();
    final graph = find.byType(ControlFlowView);
    expect(find.text('6 个基本块'), findsOneWidget);
    expect(find.text('还有 2 条指令'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
    Finder block(String address) =>
        find.descendant(of: graph, matching: find.text(address));
    for (final address in [
      '0x1000',
      '0x1008',
      '0x1010',
      '0x1020',
      '0x1030',
      '0x1040',
    ]) {
      expect(block(address), findsOneWidget);
    }
    final viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer),
    );
    final graphCanvas = viewer.child! as SizedBox;
    expect(graphCanvas.width, lessThan(1300));
    expect(graphCanvas.height, lessThan(1100));
    expect(
      tester.getBottomRight(find.text('还有 2 条指令')).dy,
      lessThan(tester.getTopLeft(block('0x1008')).dy),
    );
    final painter = find.descendant(
      of: graph,
      matching: find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter != null,
      ),
    );
    final colors = Theme.of(tester.element(graph)).colorScheme;
    expect(
      painter.first,
      paints
        ..path(color: colors.primary)
        ..path(color: colors.tertiary)
        ..path(color: colors.error)
        ..path(color: colors.primary)
        ..path(color: colors.primary)
        ..path(color: colors.primary),
    );
    await tester.tap(block('0x1000'));
    await tester.pumpAndSettle();
    expect(find.text('基本块 0x1000'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('0x1009'), 120);
    expect(find.text('0x1009').hitTestable(), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('适应画布'));
    await tester.pumpAndSettle();
    final fittedScale = viewer.transformationController!.value
        .getMaxScaleOnAxis();
    expect(fittedScale, lessThan(1));
    await tester.tap(find.byTooltip('放大'));
    await tester.pumpAndSettle();
    expect(
      viewer.transformationController!.value.getMaxScaleOnAxis(),
      greaterThan(fittedScale),
    );
    await tester.tap(find.text('反汇编'));
    await tester.pumpAndSettle();
    expect(find.text('b82a000000'), findsOneWidget);
    await tester.tap(find.byTooltip('返回函数列表'));
    await tester.pumpAndSettle();
    expect(find.text('1 个函数'), findsOneWidget);
  });

  testWidgets('The structure page searches and expands binary sections', (
    tester,
  ) async {
    final analysis = BinaryAnalysis.fromRadare2(
      infoJson: '{"core":{"format":"elf64","type":"DYN"},"bin":{"arch":"arm","bits":64,"os":"android","endian":"little"}}',
      sectionsJson: '[{"name":".text","vaddr":"0x1000","paddr":"0x400","size":"0x80","perm":"r-x"},{"name":".fini_array","vaddr":"0x2000","paddr":"0x800","size":"0x10","perm":"rw-"}]',
      segmentsJson: '[]',
      entriesJson: '[]',
      importsJson: '[]',
      exportsJson: '[]',
      functionsJson: '[]',
      stringsJson: '[]',
      referencesJson: '[]',
    );
    await tester.pumpWidget(
      M3EMaterialApp(
        data: M3EThemeData.light(),
        home: Scaffold(
          body: StructureView(analysis: analysis, filename: 'libsample.so'),
        ),
      ),
    );
    expect(
      find.text('libsample.so  ·  AArch64  ·  ELF64  ·  小端  ·  DYN'),
      findsOneWidget,
    );
    expect(find.text('节区'), findsOneWidget);
    await tester.tap(find.text('节区'));
    await tester.pumpAndSettle();
    expect(find.text('.text'), findsOneWidget);
    await tester.enterText(find.byType(M3ETextField), 'fini_array');
    await tester.pumpAndSettle();
    expect(find.text('.fini_array'), findsOneWidget);
    expect(find.text('.text'), findsNothing);
  });

  testWidgets(
    'A string tap shows its cross-references in an M3E bottom sheet',
    (tester) async {
      final analysis = BinaryAnalysis.fromRadare2(
        infoJson: '{"core":{"format":"elf64"}}',
        sectionsJson: '[]',
        segmentsJson: '[]',
        entriesJson: '[]',
        importsJson: '[]',
        exportsJson: '[]',
        functionsJson: '[]',
        stringsJson: '[{"string":"welcome","section":".rodata","vaddr":"0x2000","length":7}]',
        referencesJson: '[{"from":"0x1040","addr":"0x2000","type":"CALL","perm":"EXEC","name":"caller","refname":"target"},{"from":"0x1080","addr":"0x20c0","type":"READ","perm":"READ","name":"reader","refname":"message"}]',
      );
      BigInt? opened;
      await tester.pumpWidget(
        M3EMaterialApp(
          data: M3EThemeData.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => StringView(
                strings: analysis.strings,
                onTapAddress: (address, label) => showReferenceSheet(
                  context,
                  title: '字符串引用 · $label',
                  references: analysis.references.where(
                    (reference) =>
                        reference.source == address ||
                        reference.target == address,
                  ),
                  onOpenAddress: (address) => opened = address,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('welcome'));
      await tester.pumpAndSettle();
      expect(find.text('字符串引用 · welcome'), findsOneWidget);
      expect(find.text('caller → target'), findsOneWidget);
      final sheetField = find.byType(M3ETextField).last;
      await tester.enterText(sheetField, 'message');
      await tester.pumpAndSettle();
      expect(find.text('0 条交叉引用'), findsOneWidget);
      expect(find.text('没有匹配的交叉引用'), findsOneWidget);
      await tester.enterText(sheetField, 'target');
      await tester.pumpAndSettle();
      await tester.tap(find.text('caller → target'));
      await tester.pumpAndSettle();
      expect(opened, BigInt.from(0x1040));
    },
  );

  testWidgets('Android function long press opens its cross-reference sheet', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final analysis = BinaryAnalysis.fromRadare2(
      infoJson: '{"core":{"format":"elf64"}}',
      sectionsJson: '[]',
      segmentsJson: '[]',
      entriesJson: '[]',
      importsJson: '[]',
      exportsJson: '[]',
      functionsJson: '[{"addr":"0x1000","name":"caller","size":"0x20"}]',
      stringsJson: '[]',
      referencesJson: '[{"from":"0x1004","addr":"0x2000","type":"CALL","perm":"EXEC","name":"caller","refname":"target"}]',
    );
    await tester.pumpWidget(
      M3EMaterialApp(
        data: M3EThemeData.light(),
        home: Scaffold(
          body: FunctionView(
            active: false,
            analysis: analysis,
            readCode: (_) async => FunctionCode(
              text: (disassembly: '', decompilation: ''),
              instructions: const [],
            ),
          ),
        ),
      ),
    );
    await tester.longPressAt(
      tester.getCenter(find.byKey(ValueKey(BigInt.from(0x1000)))),
    );
    await tester.pumpAndSettle();
    expect(find.text('函数引用 · caller'), findsOneWidget);
    expect(find.text('caller → target'), findsOneWidget);
  });

  testWidgets('Linux function right click opens its cross-reference sheet', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final analysis = BinaryAnalysis.fromRadare2(
      infoJson: '{"core":{"format":"elf64"}}',
      sectionsJson: '[]',
      segmentsJson: '[]',
      entriesJson: '[]',
      importsJson: '[]',
      exportsJson: '[]',
      functionsJson: '[{"addr":"0x1000","name":"caller","size":"0x20"}]',
      stringsJson: '[]',
      referencesJson: '[{"from":"0x1004","addr":"0x2000","type":"CALL","perm":"EXEC","name":"caller","refname":"target"}]',
    );
    await tester.pumpWidget(
      M3EMaterialApp(
        data: M3EThemeData.light(),
        home: Scaffold(
          body: FunctionView(
            active: false,
            analysis: analysis,
            readCode: (_) async => FunctionCode(
              text: (disassembly: '', decompilation: ''),
              instructions: const [],
            ),
          ),
        ),
      ),
    );
    await tester.tapAt(
      tester.getCenter(find.byKey(ValueKey(BigInt.from(0x1000)))),
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('函数引用 · caller'), findsOneWidget);
    expect(find.text('caller → target'), findsOneWidget);
  });

  test('The FFI returns analysis and bundled r2ghidra decompilation for a Linux ELF', () async {
    final path = Platform.resolvedExecutable;
    final binary = await Radare2.analyzeFile(path);
    expect(binary.format, startsWith('elf'));
    expect(binary.sections, isNotEmpty);
    expect(binary.strings, isNotEmpty);
    expect(binary.functions, isNotEmpty);
    expect(binary.references, isNotEmpty);
    expect(binary.libraries, isNotEmpty);
    expect(binary.symbols, isNotEmpty);
    final code = await Radare2.readCode(path, address: binary.entries.first);
    expect(code.disassembly.trim(), isNotEmpty);
    expect(code.decompilation, contains('{'));
    final structured = await Radare2.readFunctionCode(
      path,
      address: binary.entries.first,
    );
    expect(structured.instructions.first.address, binary.entries.first);
    expect(structured.instructions.first.bytes, isNotEmpty);
    expect(structured.instructions.first.assembly, isNotEmpty);
    expect(structured.graph?.address, binary.entries.first);
    final entryBlock = structured.graph!.blocks.firstWhere(
      (block) => block.address == binary.entries.first,
    );
    expect(entryBlock.instructions.first.address, binary.entries.first);
    expect(entryBlock.instructions.first.assembly, isNotEmpty);

    // An unsupported Sleigh ID throws in Ghidra. With Flutter's engine
    // loaded, the bridge must catch it through its own C++ unwinder.
    final failed = await Radare2.runFile(path, [
      's 0x${binary.entries.first.toRadixString(16)}',
      'af',
      'pdgL',
      'e r2ghidra.lang=R2GuiUnknown:LE:64:default',
      'pdgj',
    ]);
    expect(failed.last, contains('Ghidra Decompiler Error'));
    expect(
      (await Radare2.readCode(
        path,
        address: binary.entries.first,
      )).decompilation,
      contains('{'),
    );
  }, skip: !Platform.isLinux);
}
