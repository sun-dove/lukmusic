import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/music_color_picker.dart';
import '../../../features/floating_lyrics/presentation/providers/floating_lyrics_provider.dart';
import '../../../l10n/ik_lyrics_style_strings.dart';
import '../ik_glass.dart';
import '../ik_controls.dart';

/// Android 桌面歌词外观与锁图标设置，颜色及透明度变化立即同步至浮层。
class IkAndroidFloatingLyricsAppearance extends ConsumerStatefulWidget {
  const IkAndroidFloatingLyricsAppearance({
    super.key,
    this.showLockIconControl = true,
    this.preview = true,
    this.colorControls,
  });

  final bool showLockIconControl;
  final bool preview;
  final List<Widget>? colorControls;

  @override
  ConsumerState<IkAndroidFloatingLyricsAppearance> createState() =>
      _IkAndroidFloatingLyricsAppearanceState();
}

class _IkAndroidFloatingLyricsAppearanceState
    extends ConsumerState<IkAndroidFloatingLyricsAppearance> {
  String? _issue;
  int _generation = 0;
  double _radius = 56;

  Future<void> _change(Future<void> Function() save) async {
    final generation = ++_generation;
    try {
      await save();
      if (mounted && generation == _generation) {
        setState(() => _issue = null);
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _issue = '保存失败，请重新调整后重试');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(floatingLyricsProvider);
    final notifier = ref.read(floatingLyricsProvider.notifier);
    final opacity = settings.backgroundOpacity ?? settings.backgroundColor.a;
    final previewOpacity = settings.backgroundColor.a == 0 ? 0.0 : opacity;
    final background = MusicColorPalette(
      label: IkLyricsStyleStrings.background,
      value: settings.backgroundColor,
      touchTargets: true,
      compactTouchTargets: true,
      defaultColor: Colors.transparent,
      onChanged: (color) =>
          _change(() => notifier.updateAppearance(backgroundColor: color)),
    );
    final shadow = settings.shadowOpacity == 0
        ? const <Shadow>[]
        : [
            Shadow(
              color: Colors.black.withValues(alpha: settings.shadowOpacity),
              blurRadius: 2 + settings.shadowOpacity * 8,
              offset: const Offset(0, 2),
            ),
          ];
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.preview)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: IkGlassSurface(
                radius: _radius,
                capsule: true,
                color: Colors.transparent,
                child: Container(
                  key: const ValueKey('android-floating-lyrics-preview'),
                  padding: const EdgeInsets.all(22),
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: settings.backgroundColor.withValues(
                      alpha: previewOpacity,
                    ),
                    borderRadius: BorderRadius.circular(_radius),
                  ),
                  child: Column(
                    children: [
                      Text(
                        IkLyricsStyleStrings.previewMain,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: settings.fontFamily,
                          fontSize: settings.fontSize,
                          color: settings.highlightColor,
                          height: 1.5,
                          shadows: shadow,
                        ),
                      ),
                      if (!settings.singleLine)
                        Text(
                          IkLyricsStyleStrings.previewNext,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: settings.fontFamily,
                            fontSize: settings.fontSize * .75,
                            color: settings.textColor,
                            height: 1.5,
                            shadows: shadow,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          if (widget.preview)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('预览圆角'),
              trailing: Text('${_radius.round()} dp', style: ikFigures),
              subtitle: Slider(
                min: 0,
                max: 56,
                value: _radius,
                onChanged: (v) => setState(() => _radius = v),
              ),
            ),
          if (widget.colorControls case final controls?)
            LyricsColorSection(
              key: const ValueKey('ik-lyrics-colors'),
              children: [
                ...controls,
                IkSettingRow.mobile(
                  title: IkLyricsStyleStrings.background,
                  control: background,
                  fullWidthControl: true,
                ),
              ],
            )
          else
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(IkLyricsStyleStrings.background),
              subtitle: background,
            ),
          _slider(
            title: IkLyricsStyleStrings.opacity,
            value: opacity,
            onChanged: (value) => _change(
              () => notifier.updateAppearance(backgroundOpacity: value),
            ),
          ),
          _slider(
            title: IkLyricsStyleStrings.shadow,
            value: settings.shadowOpacity,
            onChanged: (value) =>
                _change(() => notifier.updateAppearance(shadowOpacity: value)),
          ),
          if (widget.showLockIconControl)
            SwitchListTile(
              key: const ValueKey('android-floating-lyrics-lock-icon'),
              contentPadding: EdgeInsets.zero,
              title: const Text('显示锁图标'),
              subtitle: settings.showLockIcon
                  ? null
                  : const Text('锁定后点浮层旁的三点菜单可解锁'),
              value: settings.showLockIcon,
              onChanged: (value) =>
                  _change(() => notifier.updateAppearance(showLockIcon: value)),
            ),
          if (_issue != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _issue!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }

  Widget _slider({
    required String title,
    required double value,
    required ValueChanged<double> onChanged,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        trailing: Text('${(value * 100).round()}%', style: ikFigures),
      ),
      Slider(
        key: ValueKey('android-floating-lyrics-$title'),
        value: value.clamp(0.0, 1.0),
        min: 0,
        max: 1,
        divisions: 100,
        onChanged: onChanged,
      ),
    ],
  );
}
