/// The colour picker where the system has none.
library;

import 'package:material_ui/material_ui.dart';

import 'kit.dart';

const _swatches = [
  0x121212, 0x242424, 0x0f172a, 0x1e293b, 0x051814, 0x112520, 0xffffff, 0xf3f4f6, 0xfefce8, 0xf0f9ff, //
  0xeeeeee, 0x334155, 0x111827, 0xffc107, 0xf59e0b, 0xef4444, 0xec4899, 0xa855f7, 0x6366f1, 0x38bdf8, //
  0x0ea5e9, 0x14b8a6, 0x66d9a6, 0x22c55e, 0x84cc16,
];

/// The app's own colour picker. Pops 0xRRGGBB.
class ColorDialog extends StatefulWidget {
  const ColorDialog(this.title, this.value, {super.key});
  final String title;
  final int value;

  @override
  State<ColorDialog> createState() => _ColorDialogState();
}

class _ColorDialogState extends State<ColorDialog> {
  late final _hex = TextEditingController(text: widget.value.toRadixString(16).padLeft(6, '0'));

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _hex.text.trim().replaceFirst('#', '');
    final typed = RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(text) ? int.parse(text, radix: 16) : null;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 300,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in _swatches)
                    Semantics(
                      button: true,
                      label: '#${c.toRadixString(16).padLeft(6, '0')}',
                      child: InkWell(
                        onTap: () => Navigator.pop(context, c),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Color(0xff000000 | c),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: context.smb.muted.withValues(alpha: 0.5)),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _hex,
                autocorrect: false,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(prefixText: '#', hintText: 'RRGGBB'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(T('取消'))),
        TextButton(onPressed: typed == null ? null : () => Navigator.pop(context, typed), child: Text(T('套用'))),
      ],
    );
  }
}
