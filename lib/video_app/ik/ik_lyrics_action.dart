import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/platform_utils.dart';
import '../../features/floating_lyrics/data/floating_lyrics_models.dart';
import '../../features/floating_lyrics/data/floating_lyrics_service.dart';
import '../../features/floating_lyrics/presentation/providers/floating_lyrics_provider.dart';
import '../../features/player/presentation/providers/player_provider.dart';
import '../../l10n/video_strings.dart';
import '../../l10n/ik_lyrics_action_strings.dart';
import 'ik_floating_lyrics.dart';
import 'ik_desktop_lyrics_style.dart';
import 'ik_playback_clock.dart';
import 'ik_precise_floating_lyrics.dart';
import 'ik_single_font_preview.dart';
import 'mobile/ik_mobile_lyric_fonts.dart';

final ikLyricsActionProvider = StateNotifierProvider<IkLyricsAction, bool>(
  (ref) => IkLyricsAction(ref),
  dependencies: [
    ikPreciseFloatingLyricsServiceProvider,
    ikPreciseFloatingSyncProvider,
  ],
);
final ikLyricsIssueProvider = StateProvider<String?>((ref) => null);

class IkLyricsCapability {
  const IkLyricsCapability(this.supported, this.message);
  final bool supported;
  final String message;
}

final ikLyricsCapabilityProvider = Provider<IkLyricsCapability>(
  (ref) => PlatformUtils.isWindows || PlatformUtils.isAndroid
      ? const IkLyricsCapability(true, '')
      : const IkLyricsCapability(false, IkLyricsActionStrings.unsupported),
);

/// 仅独立入口覆写开关保存顺序；旧通知器仍保持原默认契约。
class IkStrictFloatingLyricsNotifier extends FloatingLyricsNotifier {
  IkStrictFloatingLyricsNotifier({
    Future<void> Function(FloatingLyricsSettings)? save,
    String? defaultFontFamily,
    String? defaultNativeFontFile,
  }) : _write = save {
    final resolvedFont = ikAndroidFontImport
        ? IkMobileLyricFonts(null).resolveFamily(state.fontFamily)
        : state.fontFamily;
    if (ikFixedFont ||
        (ikAndroidFontImport && resolvedFont != state.fontFamily)) {
      state = state
          .copyWith(resetFont: true)
          .copyWith(
            fontFamily: ikSingleFontFamily,
            nativeFontFile: defaultNativeFontFile,
          );
      return;
    }
    if (defaultFontFamily != null &&
        (state.fontFamily == null || state.fontFamily == defaultFontFamily)) {
      state = state.copyWith(
        fontFamily: defaultFontFamily,
        nativeFontFile: defaultNativeFontFile,
      );
    }
  }
  final Future<void> Function(FloatingLyricsSettings)? _write;

  Future<void> saveEnabledStrict(bool enabled) async {
    final customWrite = _write;
    if (customWrite == null) {
      await saveSettingsChange(
        (current) => current.copyWith(
          enabled: enabled,
          isLocked: enabled ? current.isLocked : false,
        ),
      );
    } else {
      final next = state.copyWith(
        enabled: enabled,
        isLocked: enabled ? state.isLocked : false,
      );
      await customWrite(next);
      if (mounted) {
        state = state.copyWith(
          enabled: enabled,
          isLocked: enabled ? state.isLocked : false,
        );
      }
    }
  }
}

/// 新工作区共用严格动作：原生成功后才更新开关，旧公开动作保持不变。
class IkLyricsAction extends StateNotifier<bool> {
  IkLyricsAction(this.ref) : super(false);
  final Ref ref;
  Future<void> setEnabled(bool enabled) async {
    if (state) return;
    final capability = ref.read(ikLyricsCapabilityProvider);
    if (!capability.supported) {
      ref.read(ikLyricsIssueProvider.notifier).state = capability.message;
      ref.read(ikFloatingFailureProvider.notifier).state = true;
      return;
    }
    state = true;
    final precise = ref.read(ikPlaybackClockProvider) != null;
    final service = precise
        ? _preciseServiceActions(
            ref.read(ikPreciseFloatingLyricsServiceProvider),
          )
        : _legacyServiceActions(ref.read(ikFloatingLyricsServiceProvider));
    final previous = ref.read(floatingLyricsProvider);
    var nativeChanged = false;
    var issue = enabled
        ? IkLyricsActionStrings.showFailed
        : IkLyricsActionStrings.hideFailed;
    FloatingLyricsPayload payload() {
      final player = ref.read(playerProvider);
      return FloatingLyricsPayload(
        text: VideoStrings.noLyrics,
        nextText: player.currentSong?.name ?? '',
        isPlaying: player.isPlaying,
        hasSong: player.currentSong != null,
      );
    }

    try {
      ref.read(ikLyricsIssueProvider.notifier).state = null;
      if (enabled) {
        var allowed = await service.canDrawOverlays();
        if (!allowed) {
          await service.openOverlaySettings();
          allowed = await service.canDrawOverlays();
        }
        if (!allowed) {
          issue = IkLyricsActionStrings.permission;
          throw StateError('overlay_permission');
        }
        if (!await service.show(
          payload(),
          ref.read(floatingLyricsProvider).copyWith(enabled: true),
        )) {
          throw StateError('overlay_unavailable');
        }
      } else if (!await service.hide()) {
        throw StateError('overlay_hide_failed');
      }
      nativeChanged = true;
      if (!mounted) return;
      issue = IkLyricsActionStrings.saveFailed;
      final notifier = ref.read(floatingLyricsProvider.notifier);
      if (notifier is IkStrictFloatingLyricsNotifier) {
        await notifier.saveEnabledStrict(enabled);
      } else {
        await notifier.setEnabled(enabled);
      }
      ref.read(ikFloatingFailureProvider.notifier).state = false;
      nativeChanged = false;
      if (enabled) {
        issue = IkLyricsActionStrings.syncFailed;
        if (precise) {
          await ref.read(ikPreciseFloatingSyncProvider).sync();
        } else {
          await ref.read(ikFloatingSyncProvider).sync();
        }
        if (ref.read(ikFloatingFailureProvider)) {
          ref.read(ikLyricsIssueProvider.notifier).state = issue;
        }
      }
    } catch (_) {
      if (nativeChanged) {
        try {
          if (previous.enabled) {
            await service.show(payload(), previous);
          } else {
            await service.hide();
          }
        } catch (_) {
          /* 保留失败状态，用户可以再次重试原生操作。 */
        }
      }
      if (mounted) {
        ref.read(ikFloatingFailureProvider.notifier).state = true;
        ref.read(ikLyricsIssueProvider.notifier).state = issue;
      }
    } finally {
      if (mounted) state = false;
    }
  }
}

typedef _LyricsServiceActions = ({
  Future<bool> Function() canDrawOverlays,
  Future<bool> Function() openOverlaySettings,
  Future<bool> Function(FloatingLyricsPayload, FloatingLyricsSettings) show,
  Future<bool> Function() hide,
});

_LyricsServiceActions _preciseServiceActions(
  IkPreciseFloatingLyricsService service,
) => (
  canDrawOverlays: service.canDrawOverlays,
  openOverlaySettings: service.openOverlaySettings,
  show: service.show,
  hide: service.hide,
);

_LyricsServiceActions _legacyServiceActions(FloatingLyricsService service) => (
  canDrawOverlays: service.canDrawOverlays,
  openOverlaySettings: service.openOverlaySettings,
  show: service.show,
  hide: service.hide,
);
