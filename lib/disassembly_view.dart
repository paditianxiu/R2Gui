import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:r2gui_ffi/r2gui_ffi.dart';

/// Shows structured instructions with a fixed header and a scrollable body.
class DisassemblyView extends StatelessWidget {
  const DisassemblyView({super.key, required this.instructions});

  final List<DisassemblyInstruction> instructions;

  static final _whitespace = RegExp(r'\s');
  static const _gutter = 12.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final codeStyle = theme.textTheme.bodyMedium!.copyWith(
      fontFamily: 'monospace',
      fontSize: 13,
      height: 1.45,
    );
    final addressStyle = codeStyle.copyWith(color: colors.primary);
    final bytesStyle = codeStyle.copyWith(color: colors.onSurfaceVariant);
    // Size the address column for unsigned 64-bit values when present.
    final digits = instructions.any((op) => op.address.bitLength > 32)
        ? 18
        : 10;
    final preferredAddressWidth =
        MediaQuery.textScalerOf(context).scale(8.4) * digits;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: M3ECard(
        variant: M3ECardVariant.filled,
        color: colors.surfaceContainerLow,
        padding: EdgeInsets.zero,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final addressWidth = preferredAddressWidth.clamp(
              0.0,
              constraints.maxWidth * 0.46,
            );
            // Place bytes below the instruction in narrow panes so that the
            // two primary columns remain visible without sideways scrolling.
            final wide = constraints.maxWidth >= addressWidth + 440;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ColoredBox(
                  color: colors.surfaceContainerHigh,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: _gutter,
                      vertical: 9,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: addressWidth,
                          child: Text('地址', style: theme.textTheme.labelMedium),
                        ),
                        const SizedBox(width: _gutter),
                        Expanded(
                          child: Text(
                            '汇编指令',
                            style: theme.textTheme.labelMedium,
                          ),
                        ),
                        if (wide)
                          SizedBox(
                            width: 144,
                            child: Text(
                              '机器码',
                              style: theme.textTheme.labelMedium,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: SelectionArea(
                    child: ListView.builder(
                      primary: false,
                      itemCount: instructions.length,
                      itemBuilder: (context, index) {
                        final instruction = instructions[index];
                        final assembly = instruction.assembly.trim();
                        final separator = assembly.indexOf(_whitespace);
                        final mnemonic = separator < 0
                            ? assembly
                            : assembly.substring(0, separator);
                        return ColoredBox(
                          color: index.isEven
                              ? colors.surfaceContainerLow
                              : colors.surfaceContainer,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: _gutter,
                              vertical: 7,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: addressWidth,
                                  child: Text(
                                    '0x${instruction.address.toRadixString(16)}',
                                    style: addressStyle,
                                  ),
                                ),
                                const SizedBox(width: _gutter),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text.rich(
                                        TextSpan(
                                          style: codeStyle.copyWith(
                                            color: colors.onSurface,
                                          ),
                                          children: [
                                            TextSpan(
                                              text: mnemonic,
                                              style: TextStyle(
                                                color: colors.tertiary,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            if (separator >= 0)
                                              TextSpan(
                                                text: assembly.substring(
                                                  separator,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      if (!wide && instruction.bytes.isNotEmpty)
                                        Text(
                                          instruction.bytes,
                                          style: bytesStyle,
                                        ),
                                    ],
                                  ),
                                ),
                                if (wide)
                                  SizedBox(
                                    width: 144,
                                    child: Text(
                                      instruction.bytes,
                                      style: bytesStyle,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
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
