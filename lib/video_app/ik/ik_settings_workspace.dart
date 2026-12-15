import '../../l10n/ik_impulse_strings.dart';

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/platform_utils.dart';
import '../../core/widgets/music_color_picker.dart';
import '../../features/audio_effects/presentation/providers/audio_effects_provider.dart';
import '../../features/audio_effects/presentation/providers/sleep_timer_provider.dart';
import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/backup/data/backup_service.dart';
import '../../features/floating_lyrics/presentation/providers/floating_lyrics_provider.dart';
import '../../features/library/presentation/providers/history_provider.dart';
import '../../features/library/presentation/providers/likes_provider.dart';
import '../../features/library/presentation/providers/my_playlists_provider.dart';
import '../../features/offline_cache/presentation/providers/offline_cache_provider.dart';
import '../../features/player/data/playback_keep_alive_service.dart';
import '../../features/player/data/playback_notification_service.dart';
import '../../features/player/presentation/providers/player_provider.dart';
import '../../features/smart_playlists/presentation/providers/smart_playlists_provider.dart';
import '../../features/stats/presentation/providers/listening_stats_provider.dart';
import '../../l10n/ik_alignment_settings_strings.dart';
import '../../l10n/ik_lyrics_style_strings.dart';
import '../../l10n/ik_quick_workspace_strings.dart';
import '../../l10n/ik_runtime_strings.dart';
import '../../l10n/ik_strings.dart';
import '../../l10n/ik_workspace_strings.dart';
import '../../l10n/video_strings.dart';
import '../../l10n/windows_music_strings.dart';
import '../built_in/managed_settings.dart';
import '../../models/audio_quality.dart';
import '../../models/platform_type.dart';
import '../built_in/catalog_panel.dart';
import '../ios/ios_ui_capabilities.dart';
import '../ios/ios_playback_mix.dart';
import '../ios/ios_system_lyrics.dart';
import '../ui/catalog_pages.dart';
import '../video_preferences.dart';
import '../windows/windows_appearance.dart';
import '../windows/windows_music_preferences.dart';
import '../windows/windows_platform_icon.dart';
import 'ik_audio_runtime.dart';
import 'ik_backup_page.dart';
import 'ik_controls.dart';
import 'ik_floating_lyrics.dart';
import 'ik_lyrics_action.dart';
import 'ik_desktop_lyrics_style.dart';
import 'ik_estimated_word_preview.dart';
import 'ik_desktop.dart';
import 'ik_lyrics_style_panel.dart';
import 'ik_spatial_runtime.dart';
import 'ik_impulse_runtime.dart';
import 'ik_impulse_preset_picker.dart';
import 'ik_version.dart';
import 'ik_windows_preview.dart';
import 'ik_single_font_preview.dart';
import 'ik_workspace_navigation.dart';
import 'mobile/ik_mobile_preview.dart';
import 'mobile/ik_mobile_lyric_fonts.dart';
import 'mobile/ik_android_floating_lyrics_appearance.dart';
import 'mobile/ik_mobile_scope.dart';

const _androidGalleryPicker = MethodChannel(
  'com.mconnect.mconnect/image_picker',
);

class IkSettingsWorkspace extends ConsumerStatefulWidget {
  const IkSettingsWorkspace({
    super.key,
    required this.preferences,
    required this.onThemeChanged,
    required this.onAccount,
    required this.onSync,
    required this.onSources,
    required this.onDirectory,
    required this.onDownloads,
    required this.onCache,
    this.onOpenPlayer,
    this.appearance,
    this.unified,
    this.initialSection = 'audio',
    this.sectionRequest = 0,
    this.alignToDesign = false,
    this.refinedLyrics = false,
    this.fixedNavigation = false,
    this.active = true,
    this.sourceBuilder,
    this.sourceWithQualityBuilder,
    this.syncStatus,
    this.syncingPlatforms = const {},
  }) : mobileSection = false;

  const IkSettingsWorkspace.mobile({
    super.key,
    required this.preferences,
    required this.onThemeChanged,
    required this.onAccount,
    required this.onSync,
    required this.onSources,
    required this.onDirectory,
    required this.onDownloads,
    required this.onCache,
    this.onOpenPlayer,
    this.appearance,
    this.unified,
    this.initialSection = 'audio',
    this.sectionRequest = 0,
    this.refinedLyrics = false,
  }) : mobileSection = true,
       alignToDesign = false,
       fixedNavigation = false,
       active = true,
       syncStatus = null,
       syncingPlatforms = const {},
       sourceBuilder = null,
       sourceWithQualityBuilder = null;
  final VideoPreferences preferences;
  final WindowsAppearance? appearance;
  final WindowsMusicPreferences? unified;
  final VoidCallback onThemeChanged,
      onSources,
      onDirectory,
      onDownloads,
      onCache;
  final ValueChanged<PlatformType> onAccount, onSync;
  final VoidCallback? onOpenPlayer;
  final String? Function(PlatformType)? syncStatus;
  final Set<PlatformType> syncingPlatforms;
  final String initialSection;
  final int sectionRequest;
  final bool alignToDesign;
  final bool refinedLyrics;
  final bool fixedNavigation, active;
  final bool mobileSection;
  final WidgetBuilder? sourceBuilder;
  final Widget Function(BuildContext context, Widget qualityControl)?
  sourceWithQualityBuilder;
  @override
  ConsumerState<IkSettingsWorkspace> createState() =>
      _IkSettingsWorkspaceState();
}

class _IkSettingsWorkspaceState extends ConsumerState<IkSettingsWorkspace> {
  static const sections = {
    'audio': IkWorkspaceStrings.audio,
    'appearance': IkWorkspaceStrings.appearance,
    'lyrics': IkStrings.floating,
    'sources': IkWorkspaceStrings.sources,
    'downloads': IkWorkspaceStrings.downloads,
    'accounts': IkWorkspaceStrings.accounts,
    'backup': IkStrings.backup,
  };
  late String _section = sections.containsKey(widget.initialSection)
      ? widget.initialSection
      : 'audio';
  final _busy = <String>{};
  final _errors = <String, String>{};
  BackgroundDraft? _background;
  double? _draftBackgroundOpacity;
  FontDraft? _font;
  String? _systemFont;
  String? _backupRaw, _backupStatus;
  BackupFileSummary? _backupSummary;
  final _sourceLeaveChecks = <Object, Future<bool> Function()>{};
  IkWorkspaceNavigation? _outerNavigation;
  bool _changingSection = false;
  String? _requestedSection;
  void _preferencesChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.appearance?.addListener(_preferencesChanged);
    widget.unified?.addListener(_preferencesChanged);
    unawaited(_restoreFloatingFont());
  }

  Future<void> _restoreFloatingFont() async {
    final family = ref.read(floatingLyricsProvider).fontFamily;
    final fonts = IkMobileLyricFonts(widget.preferences.box);
    if (family == null || !fonts.manages(family)) return;
    try {
      await fonts.ensure(family);
    } catch (_) {
      if (mounted) _errors['lyric-style'] = IkLyricsStyleStrings.fontReselect;
    }
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final navigation = IkWorkspaceNavigation.maybeOf(context);
    if (identical(navigation, _outerNavigation)) return;
    for (final owner in _sourceLeaveChecks.keys) {
      _outerNavigation?.unregister(owner);
    }
    _outerNavigation = navigation;
    for (final entry in _sourceLeaveChecks.entries) {
      navigation?.register(entry.key, entry.value);
    }
  }

  void _registerSourceLeave(Object owner, Future<bool> Function() check) {
    _sourceLeaveChecks[owner] = check;
    _outerNavigation?.register(owner, check);
  }

  void _unregisterSourceLeave(Object owner) {
    _sourceLeaveChecks.remove(owner);
    _outerNavigation?.unregister(owner);
  }

  Future<void> _selectSection(String next) async {
    if (!sections.containsKey(next)) return;
    _requestedSection = next;
    if (_changingSection || next == _section) return;
    _changingSection = true;
    try {
      for (final check in List.of(_sourceLeaveChecks.values).reversed) {
        if (!await check() || !mounted) return;
      }
      if (mounted && _requestedSection != null) {
        setState(() => _section = _requestedSection!);
      }
    } finally {
      _changingSection = false;
      _requestedSection = null;
    }
  }

  @override
  void didUpdateWidget(covariant IkSettingsWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appearance != widget.appearance) {
      oldWidget.appearance?.removeListener(_preferencesChanged);
      widget.appearance?.addListener(_preferencesChanged);
    }
    if (oldWidget.unified != widget.unified) {
      oldWidget.unified?.removeListener(_preferencesChanged);
      widget.unified?.addListener(_preferencesChanged);
    }
    if ((oldWidget.initialSection != widget.initialSection ||
            oldWidget.sectionRequest != widget.sectionRequest) &&
        sections.containsKey(widget.initialSection)) {
      if (widget.fixedNavigation) {
        final target = widget.initialSection;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_selectSection(target));
        });
      } else {
        _section = widget.initialSection;
      }
    }
  }

  @override
  void dispose() {
    widget.appearance?.removeListener(_preferencesChanged);
    widget.unified?.removeListener(_preferencesChanged);
    for (final owner in _sourceLeaveChecks.keys.toList()) {
      _outerNavigation?.unregister(owner);
    }
    _sourceLeaveChecks.clear();
    super.dispose();
  }

  Future<void> _run(String key, Future<void> Function() action) async {
    if (_busy.contains(key)) return;
    setState(() {
      _busy.add(key);
      _errors.remove(key);
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        _errors[key] = switch (error) {
          DesktopConfigurationException() => error.toString(),
          FormatException(:final message)
              when (ikAndroidFontImport || ikIosUiEnabled) &&
                  (key == 'app-font' || key == 'lyric-style') =>
            message,
          _ => IkWorkspaceStrings.failed,
        };
      }
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
  }

  String? _status(String key) =>
      _busy.contains(key) ? IkWorkspaceStrings.busy : _errors[key];
  bool get _refinedMobile =>
      widget.mobileSection && IkMobileScope.of(context)?.refinedPages == true;
  bool get _compactMobile =>
      _refinedMobile ||
      (widget.mobileSection &&
          IkMobileScope.of(context)?.compactDetails == true);
  Widget _alignedSliderSemantics(Widget slider) =>
      widget.alignToDesign ? Semantics(container: true, child: slider) : slider;
  Widget _row(
    String title,
    Widget control, {
    String? description,
    String? key,
    bool mobileFullWidth = false,
    bool sliderValue = false,
    Widget? mobileLeading,
  }) {
    final status = key == null ? null : _status(key);
    if (_compactMobile) {
      final trailingValue = _refinedMobile && sliderValue ? description : null;
      return IkSettingRow.mobile(
        title: title,
        control: control,
        description: trailingValue == null ? description : null,
        trailingValue: trailingValue,
        status: status,
        fullWidthControl: mobileFullWidth || sliderValue,
        leading: mobileLeading,
      );
    }
    return IkSettingRow(
      alignToDesign: widget.alignToDesign,
      title: title,
      control: control,
      description: description,
      status: status,
    );
  }

  Widget _button(String text, VoidCallback? action, {ButtonStyle? style}) =>
      OutlinedButton(style: style, onPressed: action, child: Text(text));

  Widget _navigationRow(String label, VoidCallback action) => _refinedMobile
      ? Material(
          type: MaterialType.transparency,
          child: ListTile(
            title: Text(label, style: Theme.of(context).textTheme.bodyMedium),
            minTileHeight: 48,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            trailing: const Icon(Icons.chevron_right_rounded, size: 20),
            onTap: action,
          ),
        )
      : _row(label, _button(label, action));

  @override
  Widget build(BuildContext context) {
    if (widget.mobileSection) {
      return SingleChildScrollView(
        key: PageStorageKey('ik-mobile-settings-scroll-$_section'),
        padding: _refinedMobile
            ? const EdgeInsets.fromLTRB(12, 4, 12, 8)
            : _compactMobile
            ? const EdgeInsets.fromLTRB(16, 10, 16, 16)
            : const EdgeInsets.all(16),
        child: _content(),
      );
    }
    if (widget.fixedNavigation) return _fixedWorkspace();
    final child = LayoutBuilder(
      builder: (context, size) {
        final wide = size.maxWidth >= 850;
        final navigation = [
          for (final item in sections.entries)
            TextButton(
              key: ValueKey('ik-settings-${item.key}'),
              style: TextButton.styleFrom(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 13,
                ),
                backgroundColor: _section == item.key
                    ? Theme.of(context).colorScheme.primary
                          .withValues(alpha: .08)
                    : null,
                foregroundColor: _section == item.key
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              onPressed: () => setState(() => _section = item.key),
              child: Text(item.value, style: const TextStyle(fontSize: 13)),
            ),
        ];
        return SingleChildScrollView(
          padding: EdgeInsets.all(
            widget.alignToDesign
                ? 24
                : size.maxWidth < 580
                ? 16
                : 30,
          ),
          child: Align(
            alignment: widget.alignToDesign
                ? Alignment.topLeft
                : Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    IkWorkspaceStrings.settings,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    IkWorkspaceStrings.settingsHint,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 26),
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 145,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: navigation,
                          ),
                        ),
                        const SizedBox(width: 28),
                        Expanded(child: _content()),
                      ],
                    )
                  else ...[
                    Wrap(spacing: 3, runSpacing: 3, children: navigation),
                    const SizedBox(height: 20),
                    _content(),
                  ],
                  const SizedBox(height: 18),
                  Text(
                    '${IkWorkspaceStrings.currentVersion} · ${IkVersion.label}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    return child;
  }

  Widget _fixedWorkspace() => IkWorkspaceNavigation(
    register: _registerSourceLeave,
    unregister: _unregisterSourceLeave,
    child: LayoutBuilder(
      builder: (context, size) {
        final wide = size.maxWidth >= 850;
        final theme = Theme.of(context);
        final compactSources =
            PlatformUtils.isWindows &&
            _section == 'sources' &&
            widget.sourceWithQualityBuilder != null &&
            size.maxHeight < 600;
        final navigation = [
          for (final item in sections.entries)
            TextButton(
              key: ValueKey('ik-settings-${item.key}'),
              onPressed: () => unawaited(_selectSection(item.key)),
              style: TextButton.styleFrom(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 13,
                ),
                foregroundColor: _section == item.key
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
                backgroundColor: _section == item.key
                    ? theme.colorScheme.primary.withValues(alpha: .08)
                    : Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              child: Text(item.value, style: const TextStyle(fontSize: 13)),
            ),
        ];
        final content =
            _section == 'sources' && widget.sourceWithQualityBuilder != null
            ? widget.active
                  ? Builder(
                      builder: (context) => widget.sourceWithQualityBuilder!(
                        context,
                        _quality(false, compact: true),
                      ),
                    )
                  : const SizedBox.shrink()
            : _section == 'sources' && widget.sourceBuilder != null
            ? widget.active
                  ? Builder(builder: widget.sourceBuilder!)
                  : const SizedBox.shrink()
            : SingleChildScrollView(
                key: ValueKey('ik-settings-scroll-$_section'),
                child: SizedBox(width: double.infinity, child: _content()),
              );
        final body = Overlay.wrap(
          key: ValueKey('ik-settings-overlay-$_section-${widget.active}'),
          clipBehavior: Clip.none,
          child: content,
        );
        return Padding(
          padding: compactSources
              ? EdgeInsets.symmetric(
                  horizontal: size.maxWidth < 580 ? 16 : 24,
                  vertical: 8,
                )
              : EdgeInsets.all(size.maxWidth < 580 ? 16 : 24),
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1260),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!compactSources) ...[
                    Text(
                      IkWorkspaceStrings.settings,
                      style: theme.textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      IkWorkspaceStrings.settingsHint,
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 22),
                  ],
                  Expanded(
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                width: 145,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(
                                      child: SingleChildScrollView(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: navigation,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      '${IkWorkspaceStrings.currentVersion} · ${IkVersion.label}',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 28),
                              Expanded(child: body),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(children: navigation),
                              ),
                              SizedBox(height: compactSources ? 4 : 16),
                              Expanded(child: body),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _content() => switch (_section) {
    'appearance' => _appearance(),
    'lyrics' => _lyrics(),
    'sources' => IkSettingCard(
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: IkSourceCatalogPanel(onManageSources: widget.onSources),
        ),
      ],
    ),
    'downloads' => _downloads(),
    'accounts' => _accounts(),
    'backup' => _backup(),
    _ => _audio(),
  };

  Widget _quality(bool download, {bool compact = false}) {
    final unified = widget.unified;
    final current =
        unified?.qualityLabel(download: download) ??
        widget.preferences
            .quality(PlatformType.qq, download: download)
            .displayName;
    final values = <String, String>{
      current: current,
      if (!download) WindowsMusicStrings.highest: WindowsMusicStrings.highest,
      if (!download &&
          unified is IkManagedMusicPreferences &&
          unified.supportsSmartBalanced)
        WindowsMusicStrings.balanced: WindowsMusicStrings.balanced,
      for (final level in [
        AudioLevel.low,
        AudioLevel.high,
        AudioLevel.lossless,
        AudioLevel.hires,
        AudioLevel.master,
      ])
        WindowsMusicPreferences.qualityName(level):
            WindowsMusicPreferences.qualityName(level),
    };
    final key = download ? 'download-quality' : 'play-quality';
    final label = download
        ? WindowsMusicStrings.downloadQuality
        : WindowsMusicStrings.playQuality;
    final control = IkSelect<String>(
      alignToDesign: widget.alignToDesign,
      label: download
          ? WindowsMusicStrings.downloadQuality
          : WindowsMusicStrings.playQuality,
      value: current,
      items: values,
      enabled: !_busy.contains(key),
      onChanged: (value) => _run(key, () async {
        if (value == current) return;
        if (!download &&
            value == WindowsMusicStrings.balanced &&
            unified is IkManagedMusicPreferences &&
            unified.supportsSmartBalanced) {
          await unified.setSmartBalanced(true);
          return;
        }
        final highest = value == WindowsMusicStrings.highest;
        final level = highest
            ? AudioLevel.lossless
            : AudioLevel.values.firstWhere(
                (item) => WindowsMusicPreferences.qualityName(item) == value,
              );
        if (unified != null) {
          await unified.setQuality(level, download: download, highest: highest);
        } else {
          for (final platform in PlatformType.musicServices) {
            await widget.preferences.setQuality(
              platform,
              level,
              download: download,
            );
          }
        }
        if (!download && mounted) {
          final song = ref.read(playerProvider).currentSong;
          if (song != null && song.platform != PlatformType.local) {
            await ref
                .read(playerProvider.notifier)
                .switchQuality(
                  unified?.quality(song.platform) ??
                      widget.preferences.quality(song.platform),
                );
          }
        }
      }),
    );
    final hint = current == WindowsMusicStrings.balanced
        ? WindowsMusicStrings.balancedHint
        : IkWorkspaceStrings.playQualityHint;
    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Tooltip(message: hint, child: control),
          if (_status(key) case final String status) Text(status),
        ],
      );
    }
    return _row(label, control, key: key, description: download ? null : hint);
  }

  Future<void> _openSystemAudioEffects() => _run('systemEffects', () async {
    try {
      final opened = await MethodChannelPlaybackKeepAliveController.instance
          .openSystemAudioEffects(
            sessionId: AudioServicePlayerController
                .instance
                .activeAndroidAudioSessionId,
          );
      if (!opened && mounted) {
        _errors['systemEffects'] = IkImpulseStrings.systemEffectsUnavailable;
      }
    } catch (_) {
      if (mounted) {
        _errors['systemEffects'] = IkImpulseStrings.systemEffectsFailed;
      }
    }
  });

  Widget _iosCapabilityNotice(String title, String message) => IkSettingCard(
    children: [
      Material(
        type: MaterialType.transparency,
        child: ListTile(
          contentPadding: const EdgeInsets.all(16),
          title: Text(title),
          subtitle: Text(message),
          trailing: const Icon(Icons.info_outline_rounded),
          onTap: () =>
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(message))),
        ),
      ),
    ],
  );

  Widget _audio() {
    final effects = ref.watch(audioEffectsSettingsProvider),
        timer = ref.watch(sleepTimerProvider);
    final notifier = ref.read(audioEffectsSettingsProvider.notifier);
    final audio = ref.watch(ikAudioRuntimeProvider),
        spatial = ref.watch(ikSpatialRuntimeProvider);
    final spatialActions = ref.read(ikSpatialRuntimeProvider.notifier);
    final impulse = ikClearImpulsePreviewEnabled
        ? ref.watch(ikImpulseRuntimeProvider)
        : null;
    final eqAvailable = audio.status != IkAudioStatus.unsupported;
    final iosEqUnavailable = PlatformUtils.isIos && !eqAvailable;
    final iosSpatialUnavailable =
        PlatformUtils.isIos && spatial.status == IkSpatialStatus.unsupported;
    final strength = _row(
      IkWorkspaceStrings.strength,
      SizedBox(
        width: 220,
        child: Semantics(
          container: true,
          child: Slider(
            value: spatial.desired.strength,
            label: '${(spatial.desired.strength * 100).round()}%',
            onChanged: spatial.canEnable && spatial.desired.enabled
                ? spatialActions.setStrength
                : null,
          ),
        ),
      ),
      description:
          '${IkAlignmentSettingsStrings.strengthHint} · '
          '${(spatial.desired.strength * 100).round()}%',
    );
    final effectsCards = <Widget>[
      if (iosSpatialUnavailable)
        _iosCapabilityNotice('耳机 3D · 尚未接通', '此版本尚未接通 iPhone 耳机 3D，当前按原声播放。')
      else if (widget.alignToDesign)
        _spatialEmphasis(spatial, spatialActions)
      else
        IkSettingCard(
          children: [
            _row(
              IkWorkspaceStrings.spatial,
              Switch(
                value: spatial.desired.enabled,
                onChanged:
                    spatial.canEnable &&
                        spatial.status != IkSpatialStatus.applying
                    ? spatialActions.setEnabled
                    : null,
              ),
              description: spatial.message.isEmpty
                  ? IkWorkspaceStrings.spatialHint
                  : spatial.message,
            ),
            if (spatial.status == IkSpatialStatus.failed ||
                spatial.status == IkSpatialStatus.unsupported)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: spatialActions.retry,
                  child: const Text(IkWorkspaceStrings.retry),
                ),
              ),
            _row(
              IkWorkspaceStrings.strength,
              SizedBox(
                width: 220,
                child: Slider(
                  value: spatial.desired.strength,
                  onChanged: spatial.canEnable && spatial.desired.enabled
                      ? spatialActions.setStrength
                      : null,
                ),
              ),
              description: '${(spatial.desired.strength * 100).round()}%',
              sliderValue: true,
            ),
          ],
        ),
      if (impulse != null)
        const IkSettingCard(
          key: ValueKey('ik-impulse-settings'),
          children: [IkImpulsePresetPicker(showControls: true)],
        ),
    ];
    final iosMix = widget.mobileSection && PlatformUtils.isIos
        ? ref.watch(iosPlaybackMixProvider)
        : null;
    final playback = IkSettingCard(
      children: [
        if (iosMix != null)
          _row(
            IkWorkspaceStrings.allowConcurrentPlayback,
            iosMix.enabled == null
                ? _button('重试', iosMix.busy ? null : iosMix.restore)
                : Switch(
                    key: const ValueKey('ios-concurrent-playback'),
                    value: iosMix.enabled!,
                    onChanged: iosMix.busy ? null : iosMix.setEnabled,
                  ),
            description:
                iosMix.issue ??
                (iosMix.enabled == true ? '关闭后可在锁屏显示系统播放器和歌词' : null),
          ),
        if (widget.mobileSection && PlatformUtils.isAndroid)
          _row(
            IkWorkspaceStrings.allowConcurrentPlayback,
            Switch(
              value: widget.preferences.allowConcurrentPlayback,
              onChanged: _busy.contains('mixPlayback')
                  ? null
                  : (value) => _run('mixPlayback', () async {
                      final audioService =
                          AudioServicePlayerController.instance;
                      await audioService.setAllowConcurrentPlayback(value);
                      try {
                        await widget.preferences.setAllowConcurrentPlayback(
                          value,
                        );
                      } catch (_) {
                        await audioService.setAllowConcurrentPlayback(!value);
                        rethrow;
                      }
                    }),
            ),
            key: 'mixPlayback',
          ),
        if (_refinedMobile && PlatformUtils.isAndroid)
          _row(
            IkImpulseStrings.systemEffects,
            _button(
              IkWorkspaceStrings.open,
              _busy.contains('systemEffects') ? null : _openSystemAudioEffects,
            ),
            key: 'systemEffects',
          ),
        _quality(false),
        if (widget.alignToDesign && !iosSpatialUnavailable) strength,
        _row(
          IkStrings.fade,
          Switch(
            value: effects.fadeEnabled,
            onChanged: _busy.contains('effects')
                ? null
                : (value) =>
                      _run('effects', () => notifier.setFadeEnabled(value)),
          ),
          key: 'effects',
        ),
        _row(
          IkStrings.fadeDuration,
          SizedBox(
            width: 220,
            child: _alignedSliderSemantics(
              Slider(
                value: effects.fadeDuration.inMilliseconds.toDouble(),
                min: 200,
                max: 3000,
                divisions: 14,
                onChanged: _busy.contains('effects')
                    ? null
                    : (value) => _run(
                        'effects',
                        () => notifier.setFadeDuration(
                          Duration(milliseconds: value.round()),
                        ),
                      ),
              ),
            ),
          ),
          description: '${effects.fadeDuration.inMilliseconds} ms',
          sliderValue: true,
        ),
      ],
    );
    final equalizer = iosEqUnavailable
        ? _iosCapabilityNotice('均衡器 · 尚未接通', '此版本尚未接通 iPhone 均衡器，当前按原声播放。')
        : IkSettingCard(
            children: [
              _row(
                IkStrings.equalizer,
                widget.alignToDesign
                    ? Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _equalizerPreset(effects, notifier, eqAvailable),
                          _equalizerToggle(effects, notifier, eqAvailable),
                        ],
                      )
                    : _equalizerToggle(effects, notifier, eqAvailable),
                description: audio.message,
                key: 'effects',
              ),
              if (!widget.alignToDesign)
                _row(
                  IkWorkspaceStrings.eqPreset,
                  _equalizerPreset(effects, notifier, eqAvailable),
                ),
              if (widget.alignToDesign)
                _equalizerBands(effects, notifier, eqAvailable)
              else
                for (final frequency in [60, 230, 910, 3600, 14000].indexed)
                  _row(
                    IkStrings.band(frequency.$2),
                    SizedBox(
                      width: 220,
                      child: Slider(
                        value:
                            effects.effectiveEqualizerBandGains[frequency.$1],
                        min: -12,
                        max: 12,
                        divisions: 24,
                        onChanged:
                            eqAvailable &&
                                effects.equalizerEnabled &&
                                !_busy.contains('effects')
                            ? (value) => _run(
                                'effects',
                                () => notifier.setEqualizerBandGain(
                                  frequency.$1,
                                  value,
                                ),
                              )
                            : null,
                      ),
                    ),
                    description:
                        '${effects.effectiveEqualizerBandGains[frequency.$1].toStringAsFixed(0)} dB',
                    sliderValue: true,
                  ),
              if (audio.status == IkAudioStatus.failed)
                TextButton(
                  onPressed: ref.read(ikAudioRuntimeProvider.notifier).retry,
                  child: const Text(IkWorkspaceStrings.retry),
                ),
            ],
          );
    final sleep = IkSettingCard(
      children: [
        _row(
          IkStrings.sleep,
          Switch(
            value: timer.enabled,
            onChanged: _busy.contains('timer')
                ? null
                : (value) => _run('timer', () async {
                    await notifier.setSleepTimerState(
                      enabled: value,
                      remaining: value ? timer.duration : Duration.zero,
                    );
                    if (mounted) {
                      ref.read(sleepTimerProvider.notifier).setEnabled(value);
                    }
                  }),
          ),
          key: 'timer',
          description: timer.enabled
              ? IkStrings.remaining(
                  timer.remaining.inMinutes,
                  timer.remaining.inSeconds % 60,
                )
              : null,
        ),
        _row(
          IkStrings.timerDuration,
          IkSelect<int>(
            alignToDesign: widget.alignToDesign,
            label: IkStrings.timerDuration,
            value: effects.sleepTimerDuration.inMinutes,
            items: {
              for (final value in {
                effects.sleepTimerDuration.inMinutes,
                15,
                30,
                45,
                60,
                90,
                120,
              })
                value: IkWorkspaceStrings.minutes(value),
            },
            enabled: !_busy.contains('timer'),
            onChanged: (value) => _run(
              'timer',
              () => notifier.setSleepTimerDuration(Duration(minutes: value)),
            ),
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [...effectsCards, playback, equalizer, sleep],
    );
  }

  Widget _spatialEmphasis(
    IkSpatialState spatial,
    IkSpatialCoordinator actions,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final foreground = dark ? const Color(0xffd6eee8) : const Color(0xff244c43);
    final status = spatial.message.isNotEmpty
        ? spatial.message
        : spatial.status == IkSpatialStatus.applying
        ? IkWorkspaceStrings.busy
        : IkAlignmentSettingsStrings.spatialOff;
    return Container(
      key: const ValueKey('ik-spatial-emphasis'),
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: dark ? const Color(0xff213b34) : const Color(0xffeaf4ee),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: scheme.primary.withValues(alpha: dark ? .24 : .12),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, size) {
              final text = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    IkAlignmentSettingsStrings.immersion,
                    style: TextStyle(fontSize: 12, color: foreground),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    IkWorkspaceStrings.spatial,
                    style: TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.w600,
                      color: foreground,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    IkAlignmentSettingsStrings.spatialDescription,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.6,
                      color: foreground,
                    ),
                  ),
                  const SizedBox(height: 15),
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Semantics(
                        label: IkWorkspaceStrings.spatial,
                        child: Switch(
                          value: spatial.desired.enabled,
                          onChanged:
                              spatial.canEnable &&
                                  spatial.status != IkSpatialStatus.applying
                              ? actions.setEnabled
                              : null,
                        ),
                      ),
                      Text(
                        status,
                        style: TextStyle(
                          fontSize: 12,
                          color: spatial.status == IkSpatialStatus.failed
                              ? scheme.error
                              : foreground,
                        ),
                      ),
                      if (spatial.status == IkSpatialStatus.failed ||
                          spatial.status == IkSpatialStatus.unsupported)
                        TextButton(
                          onPressed: actions.retry,
                          child: const Text(IkWorkspaceStrings.retry),
                        ),
                    ],
                  ),
                ],
              );
              if (size.maxWidth < 440 ||
                  MediaQuery.textScalerOf(context).scale(14) > 19) {
                return text;
              }
              return Row(
                children: [
                  Expanded(child: text),
                  const SizedBox(width: 24),
                  ExcludeSemantics(
                    child: Container(
                      width: 124,
                      height: 124,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: .18),
                        ),
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: scheme.primary.withValues(alpha: .08),
                          border: Border.all(
                            color: scheme.primary.withValues(alpha: .18),
                          ),
                        ),
                        child: Icon(
                          Icons.headphones_rounded,
                          color: foreground,
                          size: 40,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _equalizerToggle(
    AudioEffectsSettings effects,
    AudioEffectsSettingsNotifier notifier,
    bool available,
  ) => Switch(
    value: effects.equalizerEnabled,
    onChanged: available && !_busy.contains('effects')
        ? (value) => _run('effects', () => notifier.setEqualizerEnabled(value))
        : null,
  );

  Widget _equalizerPreset(
    AudioEffectsSettings effects,
    AudioEffectsSettingsNotifier notifier,
    bool available,
  ) {
    if (widget.mobileSection &&
        (ikAndroidPagePreviewEnabled || ikIosUiEnabled)) {
      return IkSelect<Object>(
        label: IkWorkspaceStrings.eqPreset,
        value: effects.selectedQuickPreset ?? effects.equalizerPreset,
        items: {
          for (final preset in EqualizerPreset.values)
            preset: preset.displayName,
          for (final preset in QuickEqualizerPreset.values)
            preset: preset.label,
          if (effects.beforeQuickPreset != null)
            'restore': IkImpulseStrings.restoreTuning,
        },
        enabled: available && !_busy.contains('effects'),
        dismissOnSystemBack: true,
        onChanged: (choice) => _run('effects', () async {
          if (choice is EqualizerPreset) {
            await notifier.setEqualizerPreset(choice);
            if (!effects.equalizerEnabled) {
              await notifier.setEqualizerEnabled(true);
            }
          } else {
            await notifier.setQuickEqualizerPreset(
              choice is QuickEqualizerPreset ? choice : null,
            );
          }
        }),
      );
    }
    return IkSelect<EqualizerPreset>(
      alignToDesign: widget.alignToDesign,
      label: IkWorkspaceStrings.eqPreset,
      value: effects.equalizerPreset,
      items: {
        for (final preset in EqualizerPreset.values) preset: preset.displayName,
      },
      enabled:
          available && effects.equalizerEnabled && !_busy.contains('effects'),
      onChanged: (value) =>
          _run('effects', () => notifier.setEqualizerPreset(value)),
    );
  }

  Widget _equalizerBands(
    AudioEffectsSettings effects,
    AudioEffectsSettingsNotifier notifier,
    bool available,
  ) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
    child: LayoutBuilder(
      builder: (context, size) {
        final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
        final columns = (size.maxWidth / (72 * scale)).floor().clamp(1, 5);
        return Wrap(
          alignment: WrapAlignment.center,
          runSpacing: 18,
          children: [
            for (final frequency in [60, 230, 910, 3600, 14000].indexed)
              SizedBox(
                width: size.maxWidth / columns,
                child: Column(
                  children: [
                    Text(
                      IkAlignmentSettingsStrings.gain(
                        effects.effectiveEqualizerBandGains[frequency.$1],
                      ),
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      key: ValueKey('ik-eq-slider-${frequency.$2}'),
                      width: 48,
                      height: 148,
                      child: Semantics(
                        label: IkStrings.band(frequency.$2),
                        child: RotatedBox(
                          quarterTurns: 3,
                          child: Slider(
                            value: effects
                                .effectiveEqualizerBandGains[frequency.$1],
                            min: -12,
                            max: 12,
                            divisions: 24,
                            semanticFormatterCallback:
                                IkAlignmentSettingsStrings.gain,
                            onChanged:
                                available &&
                                    effects.equalizerEnabled &&
                                    !_busy.contains('effects')
                                ? (value) => _run(
                                    'effects',
                                    () => notifier.setEqualizerBandGain(
                                      frequency.$1,
                                      value,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      IkAlignmentSettingsStrings.frequency(frequency.$2),
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );

  Widget _themePreviews() => IkSettingCard(
    children: [
      Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              IkWorkspaceStrings.appearance,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 5),
            Text(
              IkAlignmentSettingsStrings.themeHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (context, size) {
                final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
                final columns = ((size.maxWidth + 12) / (132 * scale + 12))
                    .floor()
                    .clamp(1, 3);
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final theme in {
                      'light': VideoStrings.lightTheme,
                      'dark': VideoStrings.darkTheme,
                      'system': VideoStrings.systemTheme,
                    }.entries)
                      SizedBox(
                        width: (size.maxWidth - 12 * (columns - 1)) / columns,
                        child: _themePreview(theme.key, theme.value),
                      ),
                  ],
                );
              },
            ),
            if (_status('theme') != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _status('theme')!,
                  style: TextStyle(
                    fontSize: 12,
                    color: _errors.containsKey('theme')
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _themePreview(String mode, String label) {
    final scheme = Theme.of(context).colorScheme;
    final selected = widget.preferences.theme == mode;
    return Semantics(
      key: ValueKey('ik-theme-preview-$mode'),
      selected: selected,
      child: Material(
        color: selected
            ? scheme.primary.withValues(alpha: .06)
            : scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _busy.contains('theme')
              ? null
              : () => _run('theme', () async {
                  await widget.preferences.setTheme(mode);
                  widget.onThemeChanged();
                }),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                ExcludeSemantics(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      height: 76,
                      child: mode == 'system'
                          ? Row(
                              children: [
                                Expanded(child: _themeMiniature(false)),
                                Expanded(child: _themeMiniature(true)),
                              ],
                            )
                          : _themeMiniature(mode == 'dark'),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(label, style: const TextStyle(fontSize: 13)),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.circle_outlined,
                      size: 17,
                      color: selected ? scheme.primary : scheme.outlineVariant,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _themeMiniature(bool dark) {
    final background = dark ? const Color(0xff202723) : const Color(0xfff7f9f6);
    final line = dark ? const Color(0xff4a5650) : const Color(0xffdce5df);
    return ColoredBox(
      color: background,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 22,
            padding: const EdgeInsets.fromLTRB(5, 12, 5, 7),
            color: line.withValues(alpha: .45),
            child: Column(
              children: [
                Container(height: 8, color: const Color(0xff429887)),
                const SizedBox(height: 8),
                Container(height: 3, color: line),
                const SizedBox(height: 6),
                Container(height: 3, color: line),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(height: 5, color: line),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xff429887).withValues(alpha: .22),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(height: 4, color: line),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _appearance() {
    final appearance = widget.appearance;
    final mobileFontPicker =
        widget.mobileSection && (PlatformUtils.isAndroid || ikIosUiEnabled);
    final mobileFontImport = ikAndroidFontImport || ikIosUiEnabled;
    final mobileFonts = IkMobileLyricFonts(widget.preferences.box);
    final selected = mobileFontPicker && mobileFontImport
        ? _systemFont ?? mobileFonts.appFamily
        : _font?.selection.family ?? _systemFont ?? appearance?.fontFamily;
    Widget? backgroundPreview;
    if (_background != null && appearance != null) {
      backgroundPreview = WindowsBackground(
        appearance: appearance,
        preview: _background,
        previewOpacity: _draftBackgroundOpacity,
        mobile: widget.mobileSection,
        child: const Center(
          child: Text(
            IkWorkspaceStrings.fontSample,
            style: TextStyle(fontSize: 20),
          ),
        ),
      );
      if (widget.mobileSection) {
        backgroundPreview = FittedBox(
          child: SizedBox.fromSize(
            size: MediaQuery.sizeOf(context),
            child: backgroundPreview,
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.alignToDesign)
          _themePreviews()
        else
          IkSettingCard(
            children: [
              _row(
                IkWorkspaceStrings.appearance,
                Wrap(
                  spacing: 8,
                  children: [
                    for (final theme in {
                      'light': VideoStrings.lightTheme,
                      'dark': VideoStrings.darkTheme,
                      'system': VideoStrings.systemTheme,
                    }.entries)
                      ChoiceChip(
                        label: Text(theme.value),
                        selected: widget.preferences.theme == theme.key,
                        onSelected: _busy.contains('theme')
                            ? null
                            : (_) => _run('theme', () async {
                                await widget.preferences.setTheme(theme.key);
                                widget.onThemeChanged();
                              }),
                      ),
                  ],
                ),
                key: 'theme',
                mobileFullWidth: true,
              ),
            ],
          ),
        if (!ikFixedFont)
          IkSettingCard(
            children: [
              if (mobileFontPicker && mobileFontImport)
                _row(
                  WindowsMusicStrings.font,
                  Row(
                    children: [
                      Flexible(
                        child: IkSelect<String>(
                          key: const ValueKey('ik-mobile-app-font'),
                          label: WindowsMusicStrings.font,
                          value: selected ?? '',
                          items: {
                            '': IkLyricsStyleStrings.systemFont,
                            ...mobileFonts.labels,
                          },
                          enabled: !_busy.contains('app-font'),
                          dismissOnSystemBack: true,
                          onChanged: (family) => _run('app-font', () async {
                            if (family.isNotEmpty) {
                              await mobileFonts.ensure(family);
                            }
                            if (mounted) setState(() => _systemFont = family);
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _button(
                        IkLyricsStyleStrings.importFont,
                        _busy.contains('app-font')
                            ? null
                            : () => _run('app-font', () async {
                                final family = await mobileFonts.pick();
                                if (family == null || !mounted) return;
                                setState(() => _systemFont = family);
                              }),
                      ),
                    ],
                  ),
                  key: 'app-font',
                  mobileFullWidth: true,
                )
              else if (mobileFontPicker) ...[
                _row(
                  WindowsMusicStrings.font,
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Builder(
                        builder: (context) {
                          final saved = mobileFonts.appFamily ?? '';
                          final items = <String, String>{
                            '': IkLyricsStyleStrings.systemFont,
                            ...mobileFonts.labels,
                          };
                          final value = items.containsKey(saved) ? saved : '';
                          return IkSelect<String>(
                            key: const ValueKey('ik-mobile-app-font'),
                            alignToDesign: widget.alignToDesign,
                            label: WindowsMusicStrings.font,
                            value: value,
                            items: items,
                            enabled: !_busy.contains('app-font'),
                            onChanged: (family) => _run('app-font', () async {
                              if (family.isNotEmpty) {
                                await mobileFonts.ensure(family);
                              }
                              await widget.preferences.box.put(
                                ikMobileAppFontPreference,
                                family,
                              );
                              widget.onThemeChanged();
                            }),
                          );
                        },
                      ),
                      _button(
                        ikAndroidFontImport
                            ? IkLyricsStyleStrings.importFont
                            : WindowsMusicStrings.importFont,
                        _busy.contains('app-font')
                            ? null
                            : () => _run('app-font', () async {
                                final family = await mobileFonts.pick();
                                if (family == null) return;
                                await widget.preferences.box.put(
                                  ikMobileAppFontPreference,
                                  family,
                                );
                                widget.onThemeChanged();
                              }),
                      ),
                    ],
                  ),
                  description: ikAndroidFontImport
                      ? IkLyricsStyleStrings.selectFontFile
                      : IkWorkspaceStrings.fontHint,
                  key: 'app-font',
                  mobileFullWidth: true,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Text(
                    IkWorkspaceStrings.fontSample,
                    style: TextStyle(
                      fontFamily: mobileFonts.appFamily,
                      fontSize: 18,
                    ),
                  ),
                ),
              ],
              if (!mobileFontPicker)
                _row(
                  WindowsMusicStrings.font,
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (appearance != null && appearance.fonts.isNotEmpty)
                        IkSelect<String>(
                          alignToDesign: widget.alignToDesign,
                          label: WindowsMusicStrings.font,
                          value: _systemFont ?? appearance.fontFamily,
                          items: {
                            for (final font in {
                              appearance.fontFamily,
                              ...appearance.fonts,
                            })
                              font: appearance.fontDisplayName(font),
                          },
                          onChanged: (value) => setState(() {
                            _systemFont = value;
                            _font = null;
                          }),
                        ),
                      _button(
                        WindowsMusicStrings.importFont,
                        appearance == null
                            ? null
                            : () => _run('font', () async {
                                final selection = await FilePicker.pickFiles(
                                  type: FileType.custom,
                                  allowedExtensions: ['ttf', 'otf'],
                                );
                                if (selection?.files.single.path == null) {
                                  return;
                                }
                                final draft = await appearance.prepareFont(
                                  File(selection!.files.single.path!),
                                );
                                if (mounted) {
                                  setState(() {
                                    _font = draft;
                                    _systemFont = null;
                                  });
                                }
                              }),
                      ),
                    ],
                  ),
                  key: 'font',
                  mobileFullWidth: true,
                  description: appearance == null
                      ? IkWorkspaceStrings.fontUnavailable
                      : IkWorkspaceStrings.fontHint,
                ),
              if (!mobileFontPicker || mobileFontImport)
                Padding(
                  padding: EdgeInsets.all(mobileFontPicker ? 12 : 22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        IkWorkspaceStrings.fontSample,
                        style: TextStyle(
                          fontFamily: selected,
                          fontSize: mobileFontPicker ? 18 : 22,
                          height: 1.6,
                        ),
                      ),
                      Text(
                        'LukMusic · 1234567890 · ABCDEFG',
                        style: mobileFontPicker
                            ? TextStyle(fontFamily: selected, fontSize: 13)
                            : null,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (_font != null || _systemFont != null) ...[
                            _button(
                              WindowsMusicStrings.apply,
                              _busy.contains(
                                    mobileFontPicker ? 'app-font' : 'font',
                                  )
                                  ? null
                                  : () => _run(
                                      mobileFontPicker ? 'app-font' : 'font',
                                      () async {
                                        if (mobileFontPicker) {
                                          await widget.preferences.box.put(
                                            ikMobileAppFontPreference,
                                            _systemFont,
                                          );
                                          widget.onThemeChanged();
                                        } else if (_font != null) {
                                          await appearance!.applyFont(_font!);
                                        } else {
                                          await appearance!.selectSystemFont(
                                            _systemFont!,
                                          );
                                        }
                                        _font = null;
                                        _systemFont = null;
                                      },
                                    ),
                            ),
                            TextButton(
                              onPressed:
                                  _busy.contains(
                                    mobileFontPicker ? 'app-font' : 'font',
                                  )
                                  ? null
                                  : () => setState(() {
                                      _font = null;
                                      _systemFont = null;
                                    }),
                              child: const Text(WindowsMusicStrings.cancel),
                            ),
                          ],
                          TextButton(
                            onPressed: mobileFontPicker
                                ? _busy.contains('app-font')
                                      ? null
                                      : () => _run('app-font', () async {
                                          await mobileFonts.ensure(
                                            IkMobileLyricFonts.pingFangFamily,
                                          );
                                          await widget.preferences.box.put(
                                            ikMobileAppFontPreference,
                                            IkMobileLyricFonts.pingFangFamily,
                                          );
                                          _systemFont = null;
                                          widget.onThemeChanged();
                                        })
                                : appearance == null
                                ? null
                                : () => _run('font', appearance.resetFont),
                            child: const Text(
                              WindowsMusicStrings.restoreDefault,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        IkSettingCard(
          children: [
            _row(
              WindowsMusicStrings.background,
              _button(
                WindowsMusicStrings.chooseImage,
                appearance == null || _busy.contains('background')
                    ? null
                    : () => _run('background', () async {
                        final useImagePicker =
                            widget.mobileSection && PlatformUtils.isAndroid;
                        final String? imagePath;
                        if (useImagePicker) {
                          imagePath = await _androidGalleryPicker
                              .invokeMethod<String>('pickImage');
                        } else {
                          final selection = await FilePicker.pickFiles(
                            type: FileType.custom,
                            allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
                          );
                          imagePath = selection?.files.single.path;
                        }
                        if (imagePath == null) return;
                        final imageFile = File(imagePath);
                        late final BackgroundDraft draft;
                        try {
                          draft = await appearance.prepareBackground(imageFile);
                        } finally {
                          if (useImagePicker) {
                            try {
                              await imageFile.delete();
                            } on FileSystemException {
                              // The image draft has already been read.
                            }
                          }
                        }
                        if (mounted) {
                          setState(() {
                            _background = draft;
                            _draftBackgroundOpacity = null;
                          });
                        }
                      }),
              ),
              description: IkWorkspaceStrings.backgroundHint,
              key: 'background',
            ),
            if (appearance != null &&
                (_background != null || appearance.backgroundFile != null))
              BackgroundOpacitySlider(
                appearance: appearance,
                mobile: widget.mobileSection,
                enabled: !_busy.contains('background'),
                draftValue: _draftBackgroundOpacity,
                onDraftChanged: _background == null
                    ? null
                    : (v) => setState(() => _draftBackgroundOpacity = v),
                onChangeEnd: (v) => _run(
                  'background',
                  () => appearance.setBackgroundOpacity(v),
                ),
              ),
            if (_background != null)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: SizedBox(
                        height: widget.mobileSection ? 240 : 200,
                        width: widget.mobileSection
                            ? 240 * MediaQuery.sizeOf(context).aspectRatio
                            : double.infinity,
                        child: backgroundPreview,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        _button(
                          WindowsMusicStrings.apply,
                          _busy.contains('background')
                              ? null
                              : () => _run('background', () async {
                                  await appearance!.applyBackground(
                                    _background!,
                                    opacity: _draftBackgroundOpacity,
                                  );
                                  _background = null;
                                }),
                        ),
                        TextButton(
                          onPressed: _busy.contains('background')
                              ? null
                              : () => setState(() => _background = null),
                          child: const Text(WindowsMusicStrings.cancel),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            if (appearance?.backgroundFile != null)
              TextButton(
                onPressed: _busy.contains('background')
                    ? null
                    : () => _run('background', appearance!.resetBackground),
                child: const Text(WindowsMusicStrings.restoreDefault),
              ),
          ],
        ),
        if (appearance != null && !widget.mobileSection)
          IkSettingCard(
            children: [
              _row(
                WindowsMusicStrings.closeWindow,
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final item in {
                      WindowsCloseAction.minimize: WindowsMusicStrings.minimize,
                      WindowsCloseAction.exit: WindowsMusicStrings.exit,
                    }.entries)
                      ChoiceChip(
                        label: Text(item.value),
                        selected:
                            appearance.preferences.closeAction == item.key,
                        onSelected:
                            !appearance.nativeAvailable ||
                                _busy.contains('close')
                            ? null
                            : (_) => _run(
                                'close',
                                () => appearance.setCloseAction(item.key),
                              ),
                      ),
                  ],
                ),
                description: appearance.nativeAvailable
                    ? IkWorkspaceStrings.closeHint
                    : WindowsMusicStrings.failure(
                        DesktopFailure.nativeUnavailable,
                      ),
                key: 'close',
                mobileFullWidth: true,
              ),
              if (ref.watch(ikDesktopProvider)?.backgroundTrayRequested == true)
                ListenableBuilder(
                  listenable: ref.watch(ikDesktopProvider)!,
                  builder: (context, _) {
                    final desktop = ref.read(ikDesktopProvider)!;
                    final ready = desktop.keepsTaskbarOnMinimize
                        ? IkRuntimeStrings.closeToTrayReady
                        : IkRuntimeStrings.backgroundTrayReady;
                    return Text(
                      desktop.connecting
                          ? IkRuntimeStrings.backgroundTrayConnecting
                          : desktop.backgroundTrayAvailable
                          ? ready
                          : IkRuntimeStrings.backgroundTrayUnavailable,
                      key: const ValueKey('ik-background-tray-status'),
                      style: Theme.of(context).textTheme.bodySmall,
                    );
                  },
                ),
            ],
          ),
      ],
    );
  }

  Widget _lyrics() {
    final capability = ref.watch(ikLyricsCapabilityProvider);
    if (PlatformUtils.isIos && !capability.supported) {
      return IkSettingCard(
        children: [IosSystemLyricsControls(onOpenPlayer: widget.onOpenPlayer)],
      );
    }
    if (widget.refinedLyrics && ref.watch(ikCompactLyricsEnabledProvider)) {
      return _refinedDesktopLyrics();
    }
    final state = ref.watch(floatingLyricsProvider),
        notifier = ref.read(floatingLyricsProvider.notifier);
    final busy = ref.watch(ikLyricsActionProvider),
        failed = ref.watch(ikFloatingFailureProvider);
    final issue = ref.watch(ikLyricsIssueProvider);
    Widget colors(Color selected, Future<void> Function(Color) change) =>
        SizedBox(
          width: 320,
          child: MusicColorPalette(
            label: IkWorkspaceStrings.lyricsColor,
            value: selected,
            touchTargets: PlatformUtils.isAndroid || ikIosUiEnabled,
            compactTouchTargets: _compactMobile,
            onChanged: _busy.contains('lyric-style')
                ? null
                : (color) => _run('lyric-style', () => change(color)),
          ),
        );
    final visibility = <Widget>[
      _row(
        IkStrings.floating,
        Switch(
          key: const ValueKey('ik-workspace-lyrics'),
          value: state.enabled,
          onChanged: busy || !capability.supported
              ? null
              : ref.read(ikLyricsActionProvider.notifier).setEnabled,
        ),
        description: !capability.supported
            ? capability.message
            : failed
            ? issue ?? IkRuntimeStrings.floatingFailed
            : IkWorkspaceStrings.lyricsHint,
      ),
      _floatingLineCount(state.singleLine),
      if (ikWordLyricsPreview)
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          child: IkLyricsRenderModeControl(),
        ),
    ];
    final font = _row(
      IkLyricsStyleStrings.font,
      _floatingFontControl(),
      key: 'lyric-style',
      mobileFullWidth: true,
    );
    final preview = Container(
      margin: const EdgeInsets.all(20),
      padding: const EdgeInsets.all(22),
      width: double.infinity,
      decoration: BoxDecoration(
        color: PlatformUtils.isAndroid
            ? state.backgroundColor.withValues(
                alpha: state.backgroundOpacity ?? state.backgroundColor.a,
              )
            : const Color(0xff203b39),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Text(
            IkWorkspaceStrings.lyricsLine,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: ikFixedFont ? ikSingleFontFamily : state.fontFamily,
              color: state.highlightColor,
              fontSize: state.fontSize.clamp(14, 48),
              height: 1.5,
            ),
          ),
          if (!state.singleLine)
            Text(
              IkLyricsStyleStrings.previewNext,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: ikFixedFont ? ikSingleFontFamily : state.fontFamily,
                color: state.textColor,
                fontSize: state.fontSize.clamp(14, 48) * .75,
                height: 1.5,
              ),
            ),
        ],
      ),
    );
    final style = <Widget>[
      _row(
        IkWorkspaceStrings.lyricsFontSize,
        SizedBox(
          width: 220,
          child: Slider(
            value: state.fontSize.clamp(14, 48),
            min: 14,
            max: 48,
            divisions: 34,
            onChanged: capability.supported && !_busy.contains('lyric-style')
                ? (value) =>
                      _run('lyric-style', () => notifier.setFontSize(value))
                : null,
          ),
        ),
        description: '${state.fontSize.round()} px',
        key: 'lyric-style',
        mobileFullWidth: true,
      ),
      _row(
        IkWorkspaceStrings.lyricsColor,
        capability.supported
            ? colors(state.textColor, notifier.setTextColor)
            : const SizedBox.shrink(),
        mobileFullWidth: true,
      ),
      _row(
        IkWorkspaceStrings.lyricsHighlight,
        capability.supported
            ? colors(state.highlightColor, notifier.setHighlightColor)
            : const SizedBox.shrink(),
        mobileFullWidth: true,
      ),
    ];
    final lock = _row(
      IkWorkspaceStrings.lyricsLock,
      Switch(
        value: state.isLocked,
        onChanged:
            capability.supported &&
                state.enabled &&
                !_busy.contains('lyric-style')
            ? (value) => _run('lyric-style', () => notifier.setLocked(value))
            : null,
      ),
      description: PlatformUtils.isAndroid
          ? null
          : IkWorkspaceStrings.lyricsLockHint,
    );
    return IkSettingCard(
      children: [
        ...visibility,
        if (!ikFixedFont) font,
        if (!PlatformUtils.isAndroid) preview,
        ...style,
        lock,
        if (PlatformUtils.isAndroid)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: IkAndroidFloatingLyricsAppearance(
              preview: true,
              showLockIconControl: true,
            ),
          ),
      ],
    );
  }

  Widget _floatingLineCount(bool singleLine) => _row(
    IkLyricsStyleStrings.displayLines,
    IkSelect<bool>(
      key: const ValueKey('ik-floating-line-count'),
      label: IkLyricsStyleStrings.displayLines,
      value: singleLine,
      items: const {
        true: IkLyricsStyleStrings.singleLine,
        false: IkLyricsStyleStrings.doubleLine,
      },
      enabled: !_busy.contains('lyric-style'),
      onChanged: (value) => _run(
        'lyric-style',
        () => ref.read(floatingLyricsProvider.notifier).setSingleLine(value),
      ),
    ),
  );

  Future<void> _setFloatingFont(String? family) async {
    final fonts = IkMobileLyricFonts(widget.preferences.box);
    family = fonts.resolveFamily(family);
    var file = family != null && fonts.manages(family)
        ? await fonts.nativeFile(family)
        : null;
    final appearance = widget.appearance;
    final appFont = appearance?.preferences.value.font;
    if (!ikSingleFontPreview &&
        family == appearance?.fontFamily &&
        appFont?.file != null) {
      file = File('${appearance!.directory.path}/${appFont!.file}');
    }
    await ref
        .read(floatingLyricsProvider.notifier)
        .setFont(family: family, nativeFontFile: file?.path);
  }

  Future<void> _importFloatingFont() async {
    final fonts = IkMobileLyricFonts(widget.preferences.box);
    final family = await fonts.pick();
    if (family != null) await _setFloatingFont(family);
  }

  Widget _floatingFontControl() {
    final settings = ref.watch(floatingLyricsProvider);
    final fonts = IkMobileLyricFonts(widget.preferences.box);
    final labels = {
      for (final entry in fonts.labels.entries)
        if (!PlatformUtils.isWindows ||
            entry.key == IkMobileLyricFonts.pingFangFamily ||
            !IkMobileLyricFonts.bundled.containsKey(entry.key))
          entry.key: entry.value,
    };
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        IkSelect<String>(
          key: const ValueKey('ik-floating-font'),
          label: IkLyricsStyleStrings.font,
          value: settings.fontFamily ?? 'sans-serif',
          items: {
            'sans-serif': IkLyricsStyleStrings.systemFont,
            if (settings.fontFamily != null &&
                settings.fontFamily != 'sans-serif')
              settings.fontFamily!:
                  fonts.labels[settings.fontFamily] ?? settings.fontFamily!,
            ...labels,
          },
          enabled: !_busy.contains('lyric-style'),
          onChanged: (font) =>
              _run('lyric-style', () => _setFloatingFont(font)),
        ),
        TextButton.icon(
          key: const ValueKey('ik-floating-import-font'),
          onPressed: _busy.contains('lyric-style')
              ? null
              : () => _run('lyric-style', _importFloatingFont),
          icon: const Icon(Icons.file_open_outlined, size: 18),
          label: const Text(IkLyricsStyleStrings.importFont),
        ),
      ],
    );
  }

  Widget _refinedDesktopLyrics() {
    final settings = ref.watch(floatingLyricsProvider);
    final style = ref.watch(ikDesktopLyricsStyleProvider);
    final value = style.resolve(settings);
    final actions = ref.read(ikDesktopLyricsStyleProvider.notifier);
    final capability = ref.watch(ikLyricsCapabilityProvider);
    final busy = ref.watch(ikLyricsActionProvider);
    final failed = ref.watch(ikFloatingFailureProvider);
    final issue = ref.watch(ikLyricsIssueProvider);
    final importedFonts = {
      for (final entry in IkMobileLyricFonts(
        widget.preferences.box,
      ).labels.entries)
        if (entry.key == IkMobileLyricFonts.pingFangFamily ||
            !IkMobileLyricFonts.bundled.containsKey(entry.key))
          entry.key: entry.value,
    };
    final shadow = value.shadowOpacity == 0
        ? const <Shadow>[]
        : [
            Shadow(
              color: Colors.black.withValues(alpha: value.shadowOpacity),
              blurRadius: 2 + value.shadowOpacity * 8,
              offset: const Offset(0, 2),
            ),
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IkSettingCard(
          children: [
            _row(
              IkStrings.floating,
              Switch(
                key: const ValueKey('ik-workspace-lyrics'),
                value: settings.enabled,
                onChanged: busy || !capability.supported
                    ? null
                    : ref.read(ikLyricsActionProvider.notifier).setEnabled,
              ),
              description: !capability.supported
                  ? capability.message
                  : failed
                  ? issue ?? IkRuntimeStrings.floatingFailed
                  : IkWorkspaceStrings.lyricsHint,
            ),
            _floatingLineCount(settings.singleLine),
            Container(
              margin: const EdgeInsets.fromLTRB(20, 6, 20, 20),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: settings.isLocked
                      ? Colors.transparent
                      : value.backgroundColor.withValues(
                          alpha: value.backgroundOpacity.clamp(0, 1),
                        ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    Text(
                      IkLyricsStyleStrings.staticPreview,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      IkLyricsStyleStrings.previewMain,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: value.fontFamily,
                        fontSize: value.fontSize.clamp(14, 48),
                        fontWeight: FontWeight.w600,
                        height: 1.5,
                        color: value.currentLineColor,
                        shadows: shadow,
                      ),
                    ),
                    if (!settings.singleLine) ...[
                      const SizedBox(height: 4),
                      Text(
                        IkLyricsStyleStrings.previewNext,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: value.fontFamily,
                          fontSize: value.fontSize.clamp(14, 48) * .75,
                          height: 1.5,
                          color: value.otherLineColor,
                          shadows: shadow,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            _row(
              IkWorkspaceStrings.lyricsLock,
              Switch(
                value: settings.isLocked,
                onChanged:
                    capability.supported &&
                        settings.enabled &&
                        !_busy.contains('lyric-style')
                    ? (locked) => _run(
                        'lyric-style',
                        () => ref
                            .read(floatingLyricsProvider.notifier)
                            .setLocked(locked),
                      )
                    : null,
              ),
              description: IkLyricsStyleStrings.unlockHint,
              key: 'lyric-style',
            ),
          ],
        ),
        const SizedBox(height: 16),
        IkLyricsStylePanel(
          title: IkLyricsStyleStrings.desktop,
          wordPreviewControl: ikWordLyricsPreview
              ? const IkLyricsRenderModeControl()
              : null,
          singleRowPalette: ikWindowsPagePreviewEnabled,
          systemFonts: [
            ...?widget.appearance?.fonts,
            if (widget.appearance != null) widget.appearance!.fontFamily,
            ...importedFonts.keys,
          ],
          fontLabels: {
            ...importedFonts,
            if (widget.appearance != null)
              widget.appearance!.fontFamily: widget.appearance!.activeFontName,
          },
          onImportFont: () => _run('lyric-style', _importFloatingFont),
          fontFamily: value.fontFamily,
          fontSize: value.fontSize,
          backgroundColor: value.backgroundColor,
          currentLineColor: value.currentLineColor,
          otherLineColor: value.otherLineColor,
          shadowOpacity: value.shadowOpacity,
          backgroundOpacity: value.backgroundOpacity,
          busy: !capability.supported || _busy.contains('lyric-style'),
          issue: _errors['lyric-style'],
          onFontFamily: (font) => _run('lyric-style', () async {
            final family =
                font ?? widget.appearance?.fontFamily ?? 'Microsoft YaHei UI';
            await _setFloatingFont(family);
            await actions.setFontFamily(family);
          }),
          onFontSize: (size) =>
              _run('lyric-style', () => actions.setFontSize(size)),
          onBackgroundColor: (color) =>
              _run('lyric-style', () => actions.setBackgroundColor(color)),
          onCurrentLineColor: (color) =>
              _run('lyric-style', () => actions.setCurrentLineColor(color)),
          onOtherLineColor: (color) =>
              _run('lyric-style', () => actions.setOtherLineColor(color)),
          onShadowOpacity: (opacity) =>
              _run('lyric-style', () => actions.setShadowOpacity(opacity)),
          onBackgroundOpacity: (opacity) =>
              _run('lyric-style', () => actions.setBackgroundOpacity(opacity)),
          onReset: () => _run('lyric-style', () async {
            await _setFloatingFont(
              ikWindowsPagePreviewEnabled
                  ? IkMobileLyricFonts.pingFangFamily
                  : null,
            );
            await actions.reset();
          }),
        ),
      ],
    );
  }

  Widget _downloads() {
    final cache = ref.watch(offlineCacheSettingsProvider),
        notifier = ref.read(offlineCacheSettingsProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IkSettingCard(
          children: [
            _quality(true),
            _navigationRow(VideoStrings.storageLocation, widget.onDirectory),
            _navigationRow(VideoStrings.downloadManagement, widget.onDownloads),
          ],
        ),
        IkSettingCard(
          children: [
            _row(
              IkWorkspaceStrings.cacheSize,
              IkSelect<int>(
                alignToDesign: widget.alignToDesign,
                label: IkWorkspaceStrings.cacheSize,
                value: cache.sizeLimitMb,
                items: {
                  for (final size in {
                    cache.sizeLimitMb,
                    512,
                    1024,
                    2048,
                    5120,
                    10240,
                  })
                    size: '$size MB',
                },
                enabled: !_busy.contains('cache'),
                onChanged: (value) =>
                    _run('cache', () => notifier.setSizeLimitMb(value)),
              ),
              key: 'cache',
            ),
            _row(
              IkWorkspaceStrings.cacheOffline,
              Switch(
                value: cache.offlineMode,
                onChanged: _busy.contains('cache')
                    ? null
                    : (value) =>
                          _run('cache', () => notifier.setOfflineMode(value)),
              ),
            ),
            _row(
              IkWorkspaceStrings.cacheWifi,
              Switch(
                value: cache.wifiOnly,
                onChanged: _busy.contains('cache')
                    ? null
                    : (value) =>
                          _run('cache', () => notifier.setWifiOnly(value)),
              ),
            ),
            _row(
              IkWorkspaceStrings.cacheRetry,
              Switch(
                value: cache.autoRetry,
                onChanged: _busy.contains('cache')
                    ? null
                    : (value) =>
                          _run('cache', () => notifier.setAutoRetry(value)),
              ),
            ),
            _row(
              IkWorkspaceStrings.cacheCleanup,
              Switch(
                value: cache.autoCleanup,
                onChanged: _busy.contains('cache')
                    ? null
                    : (value) =>
                          _run('cache', () => notifier.setAutoCleanup(value)),
              ),
            ),
            _navigationRow(VideoStrings.cacheManagement, widget.onCache),
          ],
        ),
      ],
    );
  }

  Future<bool?> _confirmLogout(PlatformType platform) {
    const cancelLabel = Text(WindowsMusicStrings.cancel);
    const confirmLabel = Text(IkWorkspaceStrings.logout);
    if (!_refinedMobile) {
      return showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text(IkWorkspaceStrings.logoutTitle),
          content: const Text(IkWorkspaceStrings.logoutHint),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: cancelLabel,
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: confirmLabel,
            ),
          ],
        ),
      );
    }
    return showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${videoPlatformLabel(platform)} · ${IkWorkspaceStrings.logoutTitle}',
                style: Theme.of(sheet).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              const Text(IkWorkspaceStrings.logoutHint),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(64, 36),
                    ),
                    onPressed: () => Navigator.pop(sheet, false),
                    child: cancelLabel,
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(64, 36),
                    ),
                    onPressed: () => Navigator.pop(sheet, true),
                    child: confirmLabel,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _accounts() {
    final auth = ref.watch(authProvider);
    final compact = _compactMobile;
    final actionStyle = compact
        ? const ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size(48, 36)),
            padding: WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 8),
            ),
          )
        : null;
    final rows = <Widget>[
      for (final platform in PlatformType.musicServices)
        _row(
          videoPlatformLabel(platform),
          Wrap(
            spacing: compact ? 4 : 8,
            runSpacing: compact ? 2 : 8,
            children: [
              if (auth.isLoggedIn(platform)) ...[
                _button(
                  widget.syncingPlatforms.contains(platform)
                      ? IkQuickWorkspaceStrings.syncing
                      : IkWorkspaceStrings.sync,
                  widget.syncingPlatforms.contains(platform)
                      ? null
                      : () => widget.onSync(platform),
                  style: actionStyle,
                ),
                TextButton(
                  style: actionStyle,
                  onPressed: _busy.contains('logout-${platform.name}')
                      ? null
                      : () async {
                          if (await _confirmLogout(platform) != true ||
                              !mounted) {
                            return;
                          }
                          Future<void> logout() =>
                              ref.read(authProvider.notifier).logout(platform);
                          if (_refinedMobile) {
                            await _run('logout-${platform.name}', logout);
                          } else {
                            await logout();
                          }
                        },
                  child: const Text(IkWorkspaceStrings.logout),
                ),
              ] else
                _button(
                  IkWorkspaceStrings.connect,
                  () => widget.onAccount(platform),
                  style: actionStyle,
                ),
              if (!compact) WindowsPlatformIcon(platform: platform, size: 28),
            ],
          ),
          description: [
            auth.userFor(platform)?.nickname ??
                IkWorkspaceStrings.accountDisconnected,
            if (widget.syncStatus?.call(platform) case final String reason
                when !widget.syncingPlatforms.contains(platform))
              '${IkQuickWorkspaceStrings.syncIssue} · $reason',
          ].join('\n'),
          key: _refinedMobile ? 'logout-${platform.name}' : null,
          mobileLeading: compact
              ? WindowsPlatformIcon(platform: platform, size: 28)
              : null,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          IkWorkspaceStrings.accountHint,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        SizedBox(height: compact ? 10 : 18),
        if (widget.fixedNavigation)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final row in rows) IkSettingCard(children: [row]),
            ],
          )
        else
          IkSettingCard(children: rows),
      ],
    );
  }

  Widget _backup() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      IkSettingCard(
        children: [
          _row(
            IkWorkspaceStrings.exportBackup,
            _button(
              IkWorkspaceStrings.exportBackup,
              _busy.contains('backup')
                  ? null
                  : () => _run('backup', () async {
                      final file = await ref
                          .read(ikBackupServiceProvider)
                          .exportToFile();
                      _backupStatus = file.path;
                    }),
            ),
            description: IkWorkspaceStrings.backupExportHint,
          ),
          _row(
            IkWorkspaceStrings.selectBackup,
            _button(
              IkWorkspaceStrings.selectBackup,
              _busy.contains('backup')
                  ? null
                  : () => _run('backup', () async {
                      final selection = await FilePicker.pickFiles(
                        type: FileType.custom,
                        allowedExtensions: ['json'],
                        withData: true,
                      );
                      if (selection == null || selection.files.isEmpty) return;
                      final file = selection.files.single;
                      final raw = file.bytes != null
                          ? BackupService.decodeFileBytes(file.bytes!)
                          : await File(file.path!).readAsString();
                      final summary = ref
                          .read(ikBackupServiceProvider)
                          .inspect(raw);
                      _backupRaw = raw;
                      _backupSummary = summary;
                    }),
            ),
            description: IkWorkspaceStrings.backupImportHint,
            key: 'backup',
          ),
          if (_backupSummary != null)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(IkWorkspaceStrings.backupPreview),
                  const SizedBox(height: 12),
                  Text(_backupSummary.toString()),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton(
                        onPressed: _busy.contains('backup')
                            ? null
                            : () => _run('backup', () async {
                                final report = await ref
                                    .read(ikBackupServiceProvider)
                                    .importFromJson(_backupRaw!);
                                await Future.wait([
                                  ref
                                      .read(likesProvider.notifier)
                                      .loadAllLikes(),
                                  ref
                                      .read(historyProvider.notifier)
                                      .loadAllHistory(),
                                  ref.read(myPlaylistsProvider.notifier).load(),
                                  ref
                                      .read(smartPlaylistsProvider.notifier)
                                      .load(),
                                  ref
                                      .read(listeningStatsProvider.notifier)
                                      .load(),
                                ]);
                                _backupRaw = null;
                                _backupSummary = null;
                                _backupStatus =
                                    '${IkWorkspaceStrings.importComplete}\n$report\n${IkRuntimeStrings.restoreRestart}';
                              }),
                        child: const Text(IkWorkspaceStrings.confirmMerge),
                      ),
                      TextButton(
                        onPressed: _busy.contains('backup')
                            ? null
                            : () => setState(() {
                                _backupRaw = null;
                                _backupSummary = null;
                              }),
                        child: const Text(WindowsMusicStrings.cancel),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
      if (_backupStatus != null) SelectableText(_backupStatus!),
      const SizedBox(height: 10),
      Text(
        IkWorkspaceStrings.backupExclude,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );
}
