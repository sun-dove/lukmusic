import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/music_color_picker.dart';
import '../../features/player/presentation/providers/lyrics_offset_provider.dart';
import '../../l10n/ik_lyrics_style_strings.dart';
import 'ik_controls.dart';
import 'ik_estimated_word_preview.dart';
import 'ik_lyrics_render_mode.dart';
import 'ik_single_font_preview.dart';

/// 播放详情和桌面歌词共用的内嵌样式编辑，不弹出设置对话框。
class IkLyricsStylePanel extends StatelessWidget {
  const IkLyricsStylePanel({
    super.key,
    required this.title,
    required this.systemFonts,
    required this.fontFamily,
    required this.fontSize,
    required this.backgroundColor,
    required this.currentLineColor,
    required this.otherLineColor,
    required this.shadowOpacity,
    required this.onFontFamily,
    required this.onFontSize,
    required this.onBackgroundColor,
    required this.onCurrentLineColor,
    required this.onOtherLineColor,
    required this.onShadowOpacity,
    this.onReset,
    this.onClose,
    this.defaultBackgroundColor = Colors.transparent,
    this.onDefaultBackgroundColor,
    this.backgroundOpacity,
    this.onBackgroundOpacity,
    this.busy = false,
    this.singleRowPalette = false,
    this.currentFontLabel,
    this.issue,
    this.timingControl,
    this.wordPreviewControl,
    this.fontLabels = const {},
    this.onImportFont,
  }) : _mobile = false,
       loadFontSample = null,
       compactMobileColors = false;

  const IkLyricsStylePanel.mobile({
    super.key,
    required this.title,
    required this.systemFonts,
    required this.fontFamily,
    required this.fontSize,
    required this.backgroundColor,
    required this.currentLineColor,
    required this.otherLineColor,
    required this.shadowOpacity,
    required this.onFontFamily,
    required this.onFontSize,
    required this.onBackgroundColor,
    required this.onCurrentLineColor,
    required this.onOtherLineColor,
    required this.onShadowOpacity,
    this.onReset,
    this.onClose,
    this.defaultBackgroundColor = Colors.transparent,
    this.onDefaultBackgroundColor,
    this.backgroundOpacity,
    this.onBackgroundOpacity,
    this.busy = false,
    this.issue,
    this.fontLabels = const {},
    this.onImportFont,
    this.loadFontSample,
    this.compactMobileColors = false,
    this.currentFontLabel,
    this.timingControl,
    this.wordPreviewControl,
  }) : _mobile = true,
       singleRowPalette = false;

  final String title;
  final List<String> systemFonts;
  final String? fontFamily;
  final double fontSize, shadowOpacity;
  final Color backgroundColor, currentLineColor, otherLineColor;
  final ValueChanged<String?> onFontFamily;
  final ValueChanged<double> onFontSize, onShadowOpacity;
  final ValueChanged<Color> onBackgroundColor,
      onCurrentLineColor,
      onOtherLineColor;
  final VoidCallback? onReset, onClose;
  final Color defaultBackgroundColor;
  final VoidCallback? onDefaultBackgroundColor;
  final double? backgroundOpacity;
  final ValueChanged<double>? onBackgroundOpacity;
  final bool busy;
  final bool singleRowPalette;
  final String? currentFontLabel;
  final String? issue;
  final bool _mobile;
  final bool compactMobileColors;
  final Map<String, String> fontLabels;
  final VoidCallback? onImportFont;
  final Future<void> Function(String)? loadFontSample;
  final Widget? timingControl;
  final Widget? wordPreviewControl;

  Future<void> _selectMobileFont(BuildContext context) async {
    const import = '\u0000import';
    final fonts = {'', ?fontFamily, ...systemFonts};
    final samples = {
      if (!ikAndroidFontImport && loadFontSample != null)
        for (final font in fonts.where(
          (family) => fontLabels.containsKey(family),
        ))
          font: loadFontSample!(font)
              .then((_) => true, onError: (Object _) => false),
    };
    final selected = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .8,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final font in fonts)
                ListTile(
                  minTileHeight: 56,
                  selected: font == (fontFamily ?? ''),
                  title: Text(
                    font.isEmpty
                        ? IkLyricsStyleStrings.inheritFont
                        : fontLabels[font] ?? font,
                  ),
                  subtitle: samples[font] == null
                      ? null
                      : FutureBuilder<bool>(
                          future: samples[font],
                          builder: (context, data) => Text(
                            data.data == false
                                ? IkLyricsStyleStrings.fontReadUnavailable
                                : IkLyricsStyleStrings.previewMain,
                            style: TextStyle(
                              fontFamily: data.data == true ? font : null,
                            ),
                          ),
                        ),
                  onTap: () => Navigator.pop(context, font),
                ),
              if (onImportFont != null)
                ListTile(
                  leading: const Icon(Icons.file_open_outlined),
                  title: const Text(IkLyricsStyleStrings.importFont),
                  subtitle: const Text(IkLyricsStyleStrings.importFontHint),
                  onTap: () => Navigator.pop(context, import),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected == null || !context.mounted) return;
    if (selected == import) {
      onImportFont?.call();
      return;
    }
    onFontFamily(selected.isEmpty ? null : selected);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final colorControls = <Widget>[
      _color(
        context,
        IkLyricsStyleStrings.background,
        backgroundColor,
        onBackgroundColor,
        defaultColor: defaultBackgroundColor,
        onDefaultColor: onDefaultBackgroundColor,
      ),
      _color(
        context,
        IkLyricsStyleStrings.currentLine,
        currentLineColor,
        onCurrentLineColor,
      ),
      _color(
        context,
        IkLyricsStyleStrings.otherLines,
        otherLineColor,
        onOtherLineColor,
      ),
    ];
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                if (onClose != null)
                  IconButton(
                    tooltip: IkLyricsStyleStrings.close,
                    constraints: _mobile
                        ? const BoxConstraints.tightFor(width: 48, height: 48)
                        : null,
                    onPressed: onClose,
                    icon: const Icon(Icons.close_rounded, size: 19),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (timingControl != null) ...[
              timingControl!,
              const SizedBox(height: 8),
            ],
            if (wordPreviewControl != null) ...[
              wordPreviewControl!,
              const SizedBox(height: 8),
            ],
            if (_mobile && !ikFixedFont)
              ListTile(
                key: const ValueKey('ik-mobile-lyrics-font'),
                contentPadding: EdgeInsets.zero,
                minTileHeight: 56,
                title: const Text(IkLyricsStyleStrings.font),
                subtitle: Text(
                  fontLabels[fontFamily] ??
                      fontFamily ??
                      IkLyricsStyleStrings.inheritFont,
                ),
                trailing: const Icon(Icons.keyboard_arrow_down_rounded),
                onTap: busy ? null : () => _selectMobileFont(context),
              )
            else if (!ikSingleFontPreview)
              IkSelect<String>(
                label: IkLyricsStyleStrings.font,
                value: fontFamily ?? '',
                items: {
                  '': IkLyricsStyleStrings.inheritFont,
                  for (final font in {?fontFamily, ...systemFonts})
                    font: fontLabels[font] ?? font,
                },
                onChanged: (font) => onFontFamily(font.isEmpty ? null : font),
                enabled: !busy,
                alignToDesign: true,
              ),
            if (!ikSingleFontPreview && !_mobile && onImportFont != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: busy ? null : onImportFont,
                  icon: const Icon(Icons.file_open_outlined, size: 18),
                  label: const Text(IkLyricsStyleStrings.importFont),
                ),
              ),
            if (!ikSingleFontPreview && currentFontLabel != null) ...[
              const SizedBox(height: 6),
              Text(
                IkLyricsStyleStrings.currentFont(currentFontLabel!),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            _range(
              IkLyricsStyleStrings.fontSize,
              fontSize,
              14,
              48,
              onFontSize,
              suffix: ' px',
            ),
            if (_mobile)
              LyricsColorSection(
                key: const ValueKey('ik-lyrics-style-colors'),
                children: colorControls,
              )
            else
              ...colorControls,
            if (backgroundOpacity != null && onBackgroundOpacity != null)
              _range(
                IkLyricsStyleStrings.opacity,
                backgroundOpacity! * 100,
                0,
                100,
                (value) => onBackgroundOpacity!(value / 100),
                suffix: '%',
              ),
            _range(
              IkLyricsStyleStrings.shadow,
              shadowOpacity * 100,
              0,
              100,
              (value) => onShadowOpacity(value / 100),
              suffix: '%',
            ),
            if (issue != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  issue!,
                  style: TextStyle(color: colors.error, fontSize: 12),
                ),
              ),
            if (onReset != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: busy ? null : onReset,
                  style: _mobile
                      ? TextButton.styleFrom(minimumSize: const Size(48, 48))
                      : null,
                  child: const Text(IkLyricsStyleStrings.reset),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _range(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> change, {
    required String suffix,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(label)),
            Text('${value.round()}$suffix'),
          ],
        ),
        _IkStyleSlider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          enabled: !busy,
          onCommit: change,
        ),
      ],
    ),
  );

  Widget _color(
    BuildContext context,
    String label,
    Color value,
    ValueChanged<Color> change, {
    Color? defaultColor,
    VoidCallback? onDefaultColor,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label),
          const SizedBox(height: 7),
          MusicColorPalette(
            label: label,
            value: value,
            touchTargets: _mobile,
            compactTouchTargets: compactMobileColors,
            defaultColor: defaultColor,
            onDefaultColor: onDefaultColor,
            onChanged: busy ? null : change,
          ),
        ],
      ),
    );
  }
}

class IkLyricsRenderModeControl extends ConsumerStatefulWidget {
  const IkLyricsRenderModeControl({super.key});

  @override
  ConsumerState<IkLyricsRenderModeControl> createState() =>
      _IkLyricsRenderModeControlState();
}

class _IkLyricsRenderModeControlState
    extends ConsumerState<IkLyricsRenderModeControl> {
  bool _saving = false;
  String? _issue;

  Future<void> _setMode(IkLyricsRenderMode mode) async {
    setState(() {
      _saving = true;
      _issue = null;
    });
    try {
      await ref.read(ikLyricsRenderModeProvider.notifier).setMode(mode);
    } catch (_) {
      if (mounted) {
        setState(() => _issue = IkLyricsStyleStrings.renderSaveFailed);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(ikLyricsRenderModeProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(IkLyricsStyleStrings.renderMode),
            IkSelect<IkLyricsRenderMode>(
              key: const ValueKey('ik-lyrics-render-mode-select'),
              label: IkLyricsStyleStrings.renderMode,
              value: mode,
              items: const {
                IkLyricsRenderMode.line: IkLyricsStyleStrings.renderLine,
                IkLyricsRenderMode.timed: IkLyricsStyleStrings.renderTimed,
                IkLyricsRenderMode.estimated:
                    IkLyricsStyleStrings.renderEstimated,
              },
              onChanged: _setMode,
              enabled: !_saving,
              alignToDesign: true,
              dismissOnSystemBack: true,
            ),
          ],
        ),
        if (_issue != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _issue!,
              key: const ValueKey('ik-lyrics-render-mode-error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    );
  }
}

class IkEstimatedWordPreviewControl extends ConsumerStatefulWidget {
  const IkEstimatedWordPreviewControl({super.key});

  @override
  ConsumerState<IkEstimatedWordPreviewControl> createState() =>
      _IkEstimatedWordPreviewControlState();
}

class _IkEstimatedWordPreviewControlState
    extends ConsumerState<IkEstimatedWordPreviewControl> {
  bool _saving = false;
  String? _issue;

  Future<void> _setEnabled(bool enabled) async {
    setState(() {
      _saving = true;
      _issue = null;
    });
    try {
      await ref
          .read(ikEstimatedWordPreviewProvider.notifier)
          .setEnabled(enabled);
    } catch (_) {
      if (mounted) {
        setState(() => _issue = IkLyricsStyleStrings.wordPreviewSaveFailed);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(ikEstimatedWordPreviewProvider);
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile.adaptive(
            key: const ValueKey('ik-estimated-word-preview-switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text(IkLyricsStyleStrings.wordPreview),
            value: enabled,
            onChanged: _saving ? null : _setEnabled,
          ),
          if (_issue != null)
            Text(
              _issue!,
              key: const ValueKey('ik-estimated-word-preview-error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    );
  }
}

/// 校准当前歌曲的歌词时间。音频播放位置不受校准影响。
class IkLyricsTimingControl extends ConsumerWidget {
  const IkLyricsTimingControl({super.key});

  static const _step = Duration(milliseconds: 100);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offset = ref.watch(lyricsOffsetProvider);
    final timing = ref.read(lyricsOffsetProvider.notifier);
    final seconds = offset.inMilliseconds.abs() / 1000;
    final description = offset == Duration.zero
        ? IkLyricsStyleStrings.zeroOffset
        : IkLyricsStyleStrings.offsetDescription(offset.isNegative, seconds);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      children: [
        const Text(IkLyricsStyleStrings.timing),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: IkLyricsStyleStrings.delayStep,
              onPressed: offset > minLyricsOffset
                  ? () => timing.adjust(-_step)
                  : null,
              icon: const Icon(Icons.remove_rounded, size: 19),
            ),
            Text(description, key: const ValueKey('ik-lyric-timing-offset')),
            IconButton(
              tooltip: IkLyricsStyleStrings.advanceStep,
              onPressed: offset < maxLyricsOffset
                  ? () => timing.adjust(_step)
                  : null,
              icon: const Icon(Icons.add_rounded, size: 19),
            ),
            IconButton(
              tooltip: IkLyricsStyleStrings.resetTiming,
              onPressed: offset == Duration.zero ? null : timing.reset,
              icon: const Icon(Icons.restart_alt_rounded, size: 19),
            ),
          ],
        ),
      ],
    );
  }
}

class _IkStyleSlider extends StatefulWidget {
  const _IkStyleSlider({
    required this.value,
    required this.min,
    required this.max,
    required this.enabled,
    required this.onCommit,
  });
  final double value, min, max;
  final bool enabled;
  final ValueChanged<double> onCommit;
  @override
  State<_IkStyleSlider> createState() => _IkStyleSliderState();
}

class _IkStyleSliderState extends State<_IkStyleSlider> {
  double? _draft;
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: Slider(
      value: (_draft ?? widget.value).clamp(widget.min, widget.max),
      min: widget.min,
      max: widget.max,
      divisions: (widget.max - widget.min).round(),
      label: (_draft ?? widget.value).round().toString(),
      onChanged: widget.enabled
          ? (value) => setState(() => _draft = value)
          : null,
      onChangeEnd: widget.enabled
          ? (value) {
              setState(() => _draft = null);
              widget.onCommit(value);
            }
          : null,
    ),
  );
}
