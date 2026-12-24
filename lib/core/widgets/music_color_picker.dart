import '../../l10n/windows_music_strings.dart';
import '../../l10n/ik_lyrics_style_strings.dart';

import 'package:flutter/material.dart';

class LyricsColorSection extends StatelessWidget {
  const LyricsColorSection({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    // 色板只在本次展开期间保留位置，避免展开状态和滚动距离共用设置页的存储键。
    child: PageStorage(
      bucket: PageStorageBucket(),
      child: ExpansionTile(
        leading: const Icon(Icons.palette_outlined),
        title: const Text(IkLyricsStyleStrings.colors),
        shape: const Border(),
        tilePadding: EdgeInsets.zero,
        children: children,
      ),
    ),
  );
}

/// 歌词与外观共用的紧凑色板，完整色谱入口始终可见。
class MusicColorPalette extends StatelessWidget {
  const MusicColorPalette({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.touchTargets = false,
    this.compactTouchTargets = false,
    this.fallbackColor,
    this.presets = const [],
    this.defaultColor,
    this.onDefaultColor,
  });

  final String label;
  final Color value;
  final ValueChanged<Color>? onChanged;
  final bool touchTargets;
  final bool compactTouchTargets;
  final Color? fallbackColor;
  final List<Color> presets;
  final Color? defaultColor;
  final VoidCallback? onDefaultColor;

  static const colors = [
    Color(0xffffffff),
    Color(0xff000000),
    Color(0xff71858e),
    Color(0xff172a32),
    Color(0xfff44336),
    Color(0xffff8a36),
    Color(0xfff2cc75),
    Color(0xffffeb3b),
    Color(0xff92cf50),
    Color(0xff31c27c),
    Color(0xff11877f),
    Color(0xff78d9c5),
    Color(0xff26c6da),
    Color(0xff80b8f0),
    Color(0xff3978ed),
    Color(0xff7059d9),
    Color(0xffb56bd6),
    Color(0xffe961a1),
    Color(0xffe9b5c6),
    Color(0xffa67435),
  ];

  @override
  Widget build(BuildContext context) {
    final selected = value.withValues(alpha: 1);
    final defaultSelected =
        defaultColor != null && value.toARGB32() == defaultColor!.toARGB32();
    final scheme = Theme.of(context).colorScheme;
    final extent = touchTargets ? 48.0 : 28.0;
    final width = touchTargets && compactTouchTargets ? 36.0 : extent;
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (defaultColor != null)
                  Semantics(
                    label: '$label ${IkLyricsStyleStrings.reset}',
                    selected: defaultSelected,
                    button: true,
                    child: Tooltip(
                      message: '$label ${IkLyricsStyleStrings.reset}',
                      child: InkWell(
                        key: ValueKey('$label-default-color'),
                        onTap: onChanged == null
                            ? null
                            : onDefaultColor ?? () => onChanged!(defaultColor!),
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: width,
                          height: extent,
                          child: Center(
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                color: defaultColor!.withValues(alpha: .16),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: defaultSelected
                                      ? scheme.primary
                                      : scheme.outlineVariant,
                                  width: defaultSelected ? 2.5 : 1,
                                ),
                              ),
                              child: Icon(
                                defaultSelected
                                    ? Icons.check_rounded
                                    : Icons.format_color_reset_outlined,
                                size: 15,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                for (final color in {
                  selected,
                  ...(presets.isEmpty ? colors : presets),
                })
                  Semantics(
                    label: '$label ${_hex(color)}',
                    selected: !defaultSelected && selected == color,
                    button: true,
                    child: Tooltip(
                      message: _hex(color),
                      child: InkWell(
                        onTap: onChanged == null
                            ? null
                            : () => onChanged!(color),
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: width,
                          height: extent,
                          child: Center(
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: !defaultSelected && selected == color
                                      ? scheme.primary
                                      : scheme.outlineVariant,
                                  width: !defaultSelected && selected == color
                                      ? 2.5
                                      : 1,
                                ),
                              ),
                              child: !defaultSelected && selected == color
                                  ? Icon(
                                      Icons.check_rounded,
                                      size: 15,
                                      color: color.computeLuminance() > .45
                                          ? Colors.black
                                          : Colors.white,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 4),
        IconButton.filledTonal(
          tooltip: IkLyricsStyleStrings.customColor,
          onPressed: onChanged == null
              ? null
              : () async {
                  final picked = await showMusicColorPicker(
                    context,
                    label: label,
                    initialColor: value,
                    fallbackColor: fallbackColor,
                  );
                  if (picked != null && context.mounted) onChanged!(picked);
                },
          icon: const Icon(Icons.color_lens_outlined, size: 20),
        ),
      ],
    );
  }
}

String _hex(Color color) =>
    '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}';

Future<Color?> showMusicColorPicker(
  BuildContext context, {
  required String label,
  required Color initialColor,
  Color? fallbackColor,
}) {
  Widget editor(BuildContext context) => _MusicColorEditor(
    label: label,
    initialColor: initialColor,
    fallbackColor: fallbackColor,
  );
  if (MediaQuery.sizeOf(context).width < 600) {
    return showModalBottomSheet<Color>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: editor(context),
      ),
    );
  }
  return showDialog<Color>(
    context: context,
    builder: (context) =>
        Dialog(child: SizedBox(width: 440, child: editor(context))),
  );
}

class _MusicColorEditor extends StatefulWidget {
  const _MusicColorEditor({
    required this.label,
    required this.initialColor,
    this.fallbackColor,
  });

  final String label;
  final Color initialColor;
  final Color? fallbackColor;

  @override
  State<_MusicColorEditor> createState() => _MusicColorEditorState();
}

class _MusicColorEditorState extends State<_MusicColorEditor> {
  late HSVColor _color = HSVColor.fromColor(widget.initialColor);
  late final _hexController = TextEditingController(
    text: _hex(_color.toColor()),
  );
  String? _error;

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  void _select(HSVColor color) {
    setState(() {
      _color = color;
      _error = null;
      _hexController.text = _hex(color.toColor());
    });
  }

  void _readHex(String input) {
    final digits = input.trim().replaceFirst(RegExp(r'^#'), '');
    final valid = RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(digits);
    setState(() {
      _error = valid ? null : IkLyricsStyleStrings.invalidHexColor;
      if (valid) {
        _color = HSVColor.fromColor(
          Color(0xff000000 | int.parse(digits, radix: 16)),
        ).withAlpha(widget.initialColor.a);
      }
    });
  }

  void _apply() {
    if (_error == null) Navigator.pop(context, _color.toColor());
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final scheme = Theme.of(context).colorScheme;
    final picked = _color.toColor();
    return ConstrainedBox(
      key: const Key('floating-color-picker-dialog'),
      constraints: BoxConstraints(
        maxHeight:
            (media.size.height - media.viewInsets.bottom).clamp(
              0,
              double.infinity,
            ) *
            .85,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.label,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: WindowsMusicStrings.cancel,
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _spectrum(),
            const SizedBox(height: 12),
            _slider(
              key: const Key('floating-color-picker-hue'),
              label: IkLyricsStyleStrings.hue,
              value: _color.hue,
              max: 360,
              suffix: '°',
              change: (value) => _select(_color.withHue(value)),
            ),
            _slider(
              key: const Key('floating-color-picker-saturation'),
              label: IkLyricsStyleStrings.saturation,
              value: _color.saturation * 100,
              max: 100,
              suffix: '%',
              change: (value) => _select(_color.withSaturation(value / 100)),
            ),
            _slider(
              key: const Key('floating-color-picker-value'),
              label: IkLyricsStyleStrings.brightness,
              value: _color.value * 100,
              max: 100,
              suffix: '%',
              change: (value) => _select(_color.withValue(value / 100)),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('music-color-hex'),
              controller: _hexController,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: IkLyricsStyleStrings.hexColor,
                hintText: '#RRGGBB',
                errorText: _error,
                prefixIcon: Padding(
                  padding: const EdgeInsets.all(12),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: picked.withValues(alpha: 1),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: const SizedBox(width: 22, height: 22),
                  ),
                ),
                border: const OutlineInputBorder(),
              ),
              onChanged: _readHex,
              onSubmitted: (_) => _apply(),
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 4,
              children: [
                if (widget.fallbackColor != null)
                  TextButton(
                    onPressed: () =>
                        _select(HSVColor.fromColor(widget.fallbackColor!)),
                    child: const Text(IkLyricsStyleStrings.reset),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text(WindowsMusicStrings.cancel),
                ),
                FilledButton(
                  onPressed: _error == null ? _apply : null,
                  child: const Text(IkLyricsStyleStrings.applyColor),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _spectrum() => LayoutBuilder(
    builder: (context, constraints) {
      const height = 112.0;
      void select(Offset point) => _select(
        _color
            .withSaturation((point.dx / constraints.maxWidth).clamp(0, 1))
            .withValue((1 - point.dy / height).clamp(0, 1)),
      );
      return Semantics(
        label: IkLyricsStyleStrings.spectrumHint,
        child: GestureDetector(
          key: const ValueKey('music-color-spectrum'),
          onTapDown: (details) => select(details.localPosition),
          onPanUpdate: (details) => select(details.localPosition),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              height: height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.white,
                          HSVColor.fromAHSV(1, _color.hue, 1, 1).toColor(),
                        ],
                      ),
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Colors.black],
                      ),
                    ),
                  ),
                  Positioned(
                    left: (_color.saturation * constraints.maxWidth - 8).clamp(
                      0,
                      constraints.maxWidth - 16,
                    ),
                    top: ((1 - _color.value) * height - 8).clamp(
                      0,
                      height - 16,
                    ),
                    child: Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                        boxShadow: const [
                          BoxShadow(color: Colors.black54, blurRadius: 3),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _slider({
    required Key key,
    required String label,
    required double value,
    required double max,
    required String suffix,
    required ValueChanged<double> change,
  }) => Column(
    key: key,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(child: Text(label)),
          Text('${value.round()}$suffix'),
        ],
      ),
      SizedBox(
        height: 36,
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2,
            overlayShape: SliderComponentShape.noOverlay,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
          ),
          child: Slider(
            value: value.clamp(0, max),
            max: max,
            label: '${value.round()}$suffix',
            onChanged: change,
          ),
        ),
      ),
    ],
  );
}
