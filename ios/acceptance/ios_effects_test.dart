import 'dart:io';

import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mconnect/core/platform/platform_utils.dart';
import 'package:mconnect/features/audio_effects/presentation/providers/audio_effects_provider.dart';
import 'package:mconnect/features/audio_effects/presentation/providers/sleep_timer_provider.dart';
import 'package:mconnect/features/floating_lyrics/data/floating_lyrics_models.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/l10n/ik_impulse_strings.dart';
import 'package:mconnect/l10n/ik_lyrics_style_strings.dart';
import 'package:mconnect/l10n/ik_runtime_strings.dart';
import 'package:mconnect/l10n/ik_strings.dart';
import 'package:mconnect/l10n/ik_workspace_strings.dart';
import 'package:mconnect/l10n/windows_music_strings.dart';
import 'package:mconnect/models/audio_quality.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/video_app/ik/ik_audio_runtime.dart';
import 'package:mconnect/video_app/ik/ik_controls.dart';
import 'package:mconnect/video_app/ik/ik_impulse_library.dart';
import 'package:mconnect/video_app/ik/ik_impulse_preset_picker.dart';
import 'package:mconnect/video_app/ik/ik_impulse_runtime.dart';
import 'package:mconnect/video_app/ik/ik_quick_effects_button.dart';
import 'package:mconnect/video_app/ik/ik_settings_workspace.dart';
import 'package:mconnect/video_app/ios/ios_playback_mix.dart';
import 'package:mconnect/video_app/ios/ios_system_lyrics.dart';
import 'package:mconnect/video_app/ik/ik_spatial_runtime.dart';
import 'package:mconnect/video_app/ik/ik_strict_settings.dart';
import 'package:mconnect/video_app/ik/mobile/ik_mobile_scope.dart';
import 'package:mconnect/video_app/video_preferences.dart';
import 'package:mconnect/video_app/windows/windows_music_preferences.dart';
import 'package:path/path.dart' as p;

// 正式体验门：打开实际菜单与手机弹层，验证不可用提示和交互状态。
// 系统音效的 Android 回调只检查可达性，不调用原生插件。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Box box;
  const floatingChannel = MethodChannel(
    'com.mconnect.mconnect/floating_lyrics',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var floatingCalls = 0;
  const oldLyrics = FloatingLyricsSettings(
    enabled: true,
    fontSize: 31,
    singleLine: false,
    isLocked: true,
  );
  setUp(() async {
    root = await Directory.systemTemp.createTemp('lukmusic-ios-effects-');
    Hive.init(root.path);
    box = await Hive.openBox('settings');
    await box.put('floating_lyrics_settings', oldLyrics.toJson());
    floatingCalls = 0;
    messenger.setMockMethodCallHandler(floatingChannel, (call) async {
      floatingCalls++;
      return false;
    });
    messenger.setMockMethodCallHandler(IosSystemLyrics.channel, (_) async {
      throw MissingPluginException();
    });
  });
  // 正式验收目录不是 test/；平台覆盖仅用于测试，并在每个场景后还原。
  tearDown(() async {
    messenger.setMockMethodCallHandler(floatingChannel, null);
    messenger.setMockMethodCallHandler(IosSystemLyrics.channel, null);
    await box.close();
    // ignore: invalid_use_of_visible_for_testing_member
    PlatformUtils.setDebugOverride(null);
    final temporaryRoot = await Directory.systemTemp.resolveSymbolicLinks();
    final target = await root.resolveSymbolicLinks();
    if (!p.isWithin(temporaryRoot, target) ||
        !p.basename(target).startsWith('lukmusic-ios-effects-')) {
      throw StateError('拒绝清理验收目录之外的路径');
    }
    await Directory(target).delete(recursive: true);
  });

  for (final platform in [
    AppPlatform.ios,
    AppPlatform.android,
    AppPlatform.windows,
  ]) {
    for (final scene in [
      (name: '普通屏', size: const Size(393, 852), scale: 1.0),
      (name: '窄屏大字', size: const Size(320, 568), scale: 1.8),
    ]) {
      testWidgets('${platform.name} ${scene.name} 音效设置移除纯说明并保留数值和控件', (
        tester,
      ) async {
        await _openSettings(
          tester,
          box,
          platform: platform,
          size: scene.size,
          textScale: scene.scale,
          spatialBackend: _SpatialBackend(failing: false),
        );
        expect(find.text(IkWorkspaceStrings.spatialHint), findsNothing);
        expect(find.text(IkWorkspaceStrings.playQualityHint), findsNothing);
        expect(find.text(WindowsMusicStrings.balancedHint), findsNothing);
        expect(find.text(IkWorkspaceStrings.spatial), findsOneWidget);
        expect(_control(IkWorkspaceStrings.spatial, Switch), findsOneWidget);
        expect(_control(IkWorkspaceStrings.strength, Slider), findsOneWidget);
        expect(
          _control(WindowsMusicStrings.playQuality, IkSelect<String>),
          findsOneWidget,
        );
        expect(find.text('65%'), findsOneWidget);
        expect(find.text('800 ms'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('${platform.name} 预设常规状态单行，失败时显示原因并可重试', (tester) async {
      // ignore: invalid_use_of_visible_for_testing_member
      PlatformUtils.setDebugOverride(platform);
      final backend = _ImpulseBackend();
      final coordinator = IkImpulseCoordinator(
        capability: () => backend,
        initial: const ImpulseSettings(enabled: true, presetId: 35),
        save: (_) async {},
        pollAutomatically: false,
      );
      await coordinator.initialize();
      final container = ProviderContainer(
        overrides: [
          ikImpulseRuntimeProvider.overrideWith((ref) => coordinator),
          ikImpulseLibraryProvider.overrideWith(
            (ref) => IkImpulseLibrary(
              save: (_) async {},
              supportDirectory: () async => root,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 360,
                  child: const SingleChildScrollView(
                    child: IkImpulsePresetPicker(showControls: true),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final picker = find.byType(IkImpulsePresetPicker);
      final toggle = find.byKey(const ValueKey('ik-impulse-switch'));
      expect(
        container.read(ikImpulseRuntimeProvider).status,
        IkImpulseStatus.waiting,
      );
      expect(find.text(IkImpulseStrings.waiting), findsNothing);
      final waitingHeight = tester.getSize(picker).height;
      backend.frames = 4096;
      await coordinator.refresh();
      await tester.pumpAndSettle();
      expect(
        container.read(ikImpulseRuntimeProvider).status,
        IkImpulseStatus.active,
      );
      expect(
        find.text(IkImpulseStrings.presetActive(IkImpulseStrings.srsName)),
        findsNothing,
      );
      expect(tester.getSize(picker).height, waitingHeight);
      expect(tester.widget<Switch>(toggle).value, isTrue);
      expect(find.text(IkImpulseStrings.srsName), findsOneWidget);
      backend.error = '处理失败';
      await coordinator.refresh();
      await tester.pumpAndSettle();
      final failed = container.read(ikImpulseRuntimeProvider);
      expect(failed.status, IkImpulseStatus.failed);
      expect(find.text(failed.message), findsOneWidget);
      expect(
        find.widgetWithText(TextButton, IkWorkspaceStrings.retry),
        findsOneWidget,
      );
      backend.error = null;
      await _tap(
        tester,
        find.widgetWithText(TextButton, IkWorkspaceStrings.retry),
      );
      expect(
        container.read(ikImpulseRuntimeProvider).status,
        IkImpulseStatus.waiting,
      );
      expect(find.text(IkImpulseStrings.waiting), findsNothing);
      expect(tester.getSize(picker).height, waitingHeight);
      expect(
        find.widgetWithText(TextButton, IkWorkspaceStrings.retry),
        findsNothing,
      );
      await _tap(tester, toggle);
      expect(tester.widget<Switch>(toggle).value, isFalse);
      expect(find.text(IkImpulseStrings.waiting), findsNothing);
      expect(tester.getSize(picker).height, waitingHeight);
      await coordinator.refresh();
      await tester.pumpAndSettle();
      expect(
        container.read(ikImpulseRuntimeProvider).status,
        IkImpulseStatus.off,
      );
      expect(find.text(IkStrings.close), findsNothing);
      expect(tester.getSize(picker).height, waitingHeight);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  if (ikClearImpulsePreviewEnabled) {
    Future<void> pressBack(WidgetTester tester) async {
      const channel = SystemChannels.navigation;
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('popRoute')),
        null,
      );
      await tester.pumpAndSettle();
    }

    for (final platform in [AppPlatform.android, AppPlatform.ios]) {
      testWidgets('${platform.name} 预设列表外首次点按只收起，第二次才能切换均衡器', (tester) async {
        final runtime = await _openEffects(
          tester,
          platform: platform,
          mobile: true,
          equalizerSupported: true,
          onAudioSettings: () {},
        );
        final picker = find.byKey(const ValueKey('ik-impulse-preset-picker'));
        final item = find.widgetWithText(
          MenuItemButton,
          IkImpulseStrings.srsName,
        );
        final preset = QuickEqualizerPreset.clearVocal;
        final row = find.widgetWithText(ListTile, preset.label);
        final tap = tester.getRect(row).centerRight - const Offset(18, 0);
        final calls = runtime.equalizerCalls;
        await tester.tap(picker);
        await tester.pumpAndSettle();
        expect(item, findsOneWidget);
        expect(tap.dx, greaterThan(tester.getRect(item).right));
        await tester.tapAt(tap);
        await tester.pumpAndSettle();
        expect(item, findsNothing);
        expect(picker, findsOneWidget);
        expect(runtime.store.writes, isEmpty);
        expect(runtime.equalizerCalls, calls);
        await tester.tapAt(tap);
        await tester.pumpAndSettle();
        expect(runtime.store.writes, hasLength(1));
        expect(
          AudioEffectsSettings.fromJson(runtime.store.value)
              .selectedQuickPreset,
          preset,
        );
        expect(runtime.equalizerCalls, calls + 1);
        await tester.tap(picker);
        await tester.pumpAndSettle();
        await tester.tap(item);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: picker,
            matching: find.text(IkImpulseStrings.srsName),
          ),
          findsOneWidget,
        );
        await tester.tap(picker);
        await tester.pumpAndSettle();
        expect(item, findsOneWidget);
        await pressBack(tester);
        expect(item, findsNothing);
        expect(picker, findsOneWidget);
        await pressBack(tester);
        expect(picker, findsNothing);
        expect(runtime.store.writes, hasLength(1));
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final platform in [AppPlatform.android, AppPlatform.ios]) {
    testWidgets('${platform.name} 等待播放时均衡器标记跟随选择，重开和播放后仍唯一', (tester) async {
      final runtime = await _openEffects(
        tester,
        platform: platform,
        mobile: true,
        equalizerSupported: true,
        onAudioSettings: () {},
      );
      var waiting = true;
      runtime.audio.waitForPlaybackWhen(() => waiting);
      final initialCalls = runtime.equalizerCalls;

      void expectSelected(String label) {
        final row = find.widgetWithText(ListTile, label);
        final check = find.byIcon(Icons.check_rounded);
        expect(find.descendant(of: row, matching: check), findsOneWidget);
        expect(check, findsOneWidget);
        expect(tester.widget<ListTile>(row).selected, isTrue);
        expect(
          tester
              .widgetList<ListTile>(find.byType(ListTile))
              .where((tile) => tile.selected),
          hasLength(1),
        );
      }

      for (final preset in QuickEqualizerPreset.values) {
        await _tap(tester, find.text(preset.label));
        expect(
          AudioEffectsSettings.fromJson(runtime.store.value)
              .selectedQuickPreset,
          preset,
        );
        expect(runtime.equalizerCalls, initialCalls);
        expect(find.text(IkRuntimeStrings.audioWaiting), findsOneWidget);
        expect(find.text(IkRuntimeStrings.audioApplied), findsNothing);
        expectSelected(preset.label);
      }
      final last = QuickEqualizerPreset.values.last.label;
      Navigator.of(tester.element(find.text(last))).pop();
      await tester.pumpAndSettle();
      await _tap(tester, find.text('打开音效弹层'));
      expect(find.text(IkRuntimeStrings.audioWaiting), findsOneWidget);
      expectSelected(last);
      waiting = false;
      await runtime.audio.applyWaitingEqualizer();
      await tester.pumpAndSettle();
      expect(runtime.equalizerCalls, initialCalls + 1);
      expect(find.text(IkRuntimeStrings.audioApplied), findsOneWidget);
      expect(find.text(IkRuntimeStrings.audioWaiting), findsNothing);
      expectSelected(last);
      await _tap(tester, find.text(IkImpulseStrings.restoreTuning));
      expectSelected(IkImpulseStrings.disableEqualizer);
      await _tap(
        tester,
        find.text(IkImpulseStrings.myTuning(EqualizerPreset.flat.displayName)),
      );
      expectSelected(
        IkImpulseStrings.myTuning(EqualizerPreset.flat.displayName),
      );
      await _tap(tester, find.text(IkImpulseStrings.disableEqualizer));
      expectSelected(IkImpulseStrings.disableEqualizer);
      expect(tester.takeException(), isNull);
    });
  }

  for (final mobile in [false, true]) {
    testWidgets(
      mobile
          ? 'iOS 手机音效弹层说明未接通能力，不显示整列灰预设或写入假设置'
          : 'iOS 快捷音效菜单说明未接通能力，不显示整列灰预设或写入假设置',
      (tester) async {
        var settingsOpened = 0;
        final runtime = await _openEffects(
          tester,
          platform: AppPlatform.ios,
          mobile: mobile,
          onAudioSettings: () => settingsOpened++,
        );

        for (final label in [
          IkImpulseStrings.disableEqualizer,
          for (final preset in QuickEqualizerPreset.values) preset.label,
          IkImpulseStrings.myTuning(EqualizerPreset.flat.displayName),
        ]) {
          expect(find.text(label), findsNothing);
        }
        expect(find.text(IkImpulseStrings.systemEffects), findsNothing);
        expect(find.text(IkImpulseStrings.windowsSoundSettings), findsNothing);
        for (final label in ['均衡器 · 尚未接通', '耳机 3D · 尚未接通', '系统音效面板说明']) {
          final text = find.text(label);
          final entry = find.ancestor(
            of: text,
            matching: find.byType(mobile ? ListTile : MenuItemButton),
          );
          expect(entry, findsOneWidget);
          expect(
            mobile
                ? tester.widget<ListTile>(entry).onTap
                : tester.widget<MenuItemButton>(entry).onPressed,
            isNotNull,
          );
        }
        expect(find.byIcon(Icons.check_rounded), findsNothing);
        for (final notice in const {
          '均衡器 · 尚未接通': '此版本尚未接通 iPhone 均衡器，当前按原声播放。',
          '耳机 3D · 尚未接通': '此版本尚未接通 iPhone 耳机 3D，当前按原声播放。',
          '系统音效面板说明': 'iPhone 未提供可供 LukMusic 打开的系统音效面板。',
        }.entries) {
          await tester.tap(find.text(notice.key));
          await tester.pumpAndSettle();
          expect(find.byType(AlertDialog), findsOneWidget);
          expect(find.text(notice.value).hitTestable(), findsOneWidget);
          await tester.tap(find.text('知道了'));
          await tester.pumpAndSettle();
          if (!mobile) {
            await tester.tap(find.byTooltip(IkImpulseStrings.quickEffects));
            await tester.pumpAndSettle();
          }
        }
        expect(runtime.store.writes, isEmpty);
        expect(runtime.equalizerCalls, 1);
        expect(runtime.spatialSaves, isEmpty);

        await tester.tap(
          find.text(
            mobile
                ? IkImpulseStrings.audioSettings
                : IkImpulseStrings.adjustEqualizer,
          ),
        );
        await tester.pumpAndSettle();
        expect(settingsOpened, 1);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final platform in [AppPlatform.android, AppPlatform.windows]) {
    final mobile = platform == AppPlatform.android;
    testWidgets('${platform.name} 原有不可用状态与系统入口保持', (tester) async {
      await _openEffects(
        tester,
        platform: platform,
        mobile: mobile,
        onAudioSettings: () {},
      );
      for (final label in [
        IkImpulseStrings.disableEqualizer,
        for (final preset in QuickEqualizerPreset.values) preset.label,
        IkRuntimeStrings.audioUnsupported,
      ]) {
        _expectDisabled(tester, label, mobile: mobile);
      }
      final entry = find.ancestor(
        of: find.text(
          mobile
              ? IkImpulseStrings.systemEffects
              : IkImpulseStrings.windowsSoundSettings,
        ),
        matching: find.byType(mobile ? ListTile : MenuItemButton),
      );
      expect(entry, findsOneWidget);
      expect(
        mobile
            ? tester.widget<ListTile>(entry).onTap
            : tester.widget<MenuItemButton>(entry).onPressed,
        isNotNull,
      );
      expect(find.text('均衡器 · 尚未接通'), findsNothing);
      expect(find.text('系统音效面板说明'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final failing in [false, true]) {
    testWidgets('iOS ${failing ? '真正失败保留重试' : '真实能力可用保留预设'}', (tester) async {
      final backend = _SpatialBackend(failing: failing);
      final runtime = await _openEffects(
        tester,
        platform: AppPlatform.ios,
        mobile: true,
        onAudioSettings: () {},
        equalizerSupported: true,
        equalizerFailed: failing,
        spatialBackend: backend,
      );
      expect(find.text('均衡器 · 尚未接通'), findsNothing);
      expect(find.text('耳机 3D · 尚未接通'), findsNothing);
      if (failing) {
        runtime.equalizerFailed = false;
        backend.failing = false;
        await _tap(tester, find.text(IkRuntimeStrings.audioApplyFailed));
        expect(runtime.equalizerCalls, 2);
        expect(find.text(IkRuntimeStrings.audioApplyFailed), findsNothing);
        await _tap(tester, find.text(IkImpulseStrings.spatialRetry));
        expect(find.text(IkImpulseStrings.spatialRetry), findsNothing);
      }
      await _tap(tester, find.text(QuickEqualizerPreset.clearVocal.label));
      final saved = AudioEffectsSettings.fromJson(runtime.store.value);
      expect(saved.equalizerEnabled, isTrue);
      expect(saved.selectedQuickPreset, QuickEqualizerPreset.clearVocal);
      expect(runtime.equalizerCalls, failing ? 3 : 2);
      final selected = find.widgetWithText(
        ListTile,
        QuickEqualizerPreset.clearVocal.label,
      );
      expect(
        find.descendant(
          of: selected,
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
      );
      await _tap(tester, find.text(IkImpulseStrings.spatialName));
      expect(runtime.spatialSaves.last.enabled, isTrue);
      expect(backend.applied.last.enabled, isTrue);
      // 后端仅报告等待，不能因保存了开关便展示已处理。
      final spatial = find.byKey(const ValueKey('ik-quick-headphones'));
      expect(
        find.descendant(
          of: spatial,
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('iPhone 同时播放按系统读回显示，保存失败状态可见', (tester) async {
    var system = false;
    var stored = false;
    var refuse = false;
    final mix = IosPlaybackMix(
      readPreference: () => stored,
      save: (value) async {
        if (refuse) throw StateError('未保存');
        stored = value;
      },
      configure: (value) async => system = value,
      readSystem: () async => system,
    );
    await mix.restore();
    await _openSettings(tester, box, mix: mix);
    final toggle = find.byKey(const ValueKey('ios-concurrent-playback'));
    final hint = find.text('关闭后可在锁屏显示系统播放器和歌词');
    expect(hint, findsNothing);
    expect(
      find.text(IkWorkspaceStrings.allowConcurrentPlayback),
      findsOneWidget,
    );
    await _tap(tester, toggle);
    expect(hint, findsNothing);
    expect(
      (tester.widget<Switch>(toggle).value, stored, system),
      (true, true, true),
    );
    refuse = true;
    await _tap(tester, toggle);
    expect(
      (tester.widget<Switch>(toggle).value, stored, system),
      (true, true, true),
    );
    expect(find.textContaining('未能保存'), findsOneWidget);
    expect(hint, findsNothing);
    refuse = false;
    await _tap(tester, toggle);
    expect(hint, findsNothing);
    expect(find.textContaining('未能保存'), findsNothing);
    expect((stored, system), (false, false));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final scene in [
    (name: '普通屏', size: const Size(393, 852), scale: 1.0),
    (name: '短屏大字', size: const Size(320, 568), scale: 1.8),
  ]) {
    testWidgets('iPhone ${scene.name} 同时播放显示实际状态，不显示解释副标题', (tester) async {
      final mix = IosPlaybackMix(
        readPreference: () => true,
        save: (_) async {},
        configure: (_) async {},
        readSystem: () async => true,
      );
      await mix.restore();
      await _openSettings(
        tester,
        box,
        mix: mix,
        size: scene.size,
        textScale: scene.scale,
      );
      final hint = find.text('关闭后可在锁屏显示系统播放器和歌词');
      expect(hint, findsNothing);
      final toggle = find.byKey(const ValueKey('ios-concurrent-playback'));
      expect(toggle, findsOneWidget);
      expect(tester.widget<Switch>(toggle).value, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('iOS ${scene.name} 音质、淡入和睡眠五项独立保存并在重开后恢复', (tester) async {
      final runtime = await _openSettings(
        tester,
        box,
        size: scene.size,
        textScale: scene.scale,
      );
      expect(find.text('均衡器 · 尚未接通'), findsOneWidget);
      expect(find.text('耳机 3D · 尚未接通'), findsOneWidget);
      expect(find.text(IkWorkspaceStrings.retry), findsNothing);
      final impulse = find.byKey(const ValueKey('ik-impulse-switch'));
      expect(
        find.byType(Switch),
        findsNWidgets(ikClearImpulsePreviewEnabled ? 3 : 2),
      );
      if (ikClearImpulsePreviewEnabled) {
        expect(tester.widget<Switch>(impulse).value, isFalse);
        expect(tester.widget<Switch>(impulse).onChanged, isNotNull);
        await _tap(tester, impulse);
        expect(runtime.impulse.applied.enabled, isTrue);
        expect(find.text(IkImpulseStrings.waiting), findsNothing);
        await _tap(tester, impulse);
        expect(runtime.impulse.applied.enabled, isFalse);
      } else {
        expect(impulse, findsNothing);
      }
      expect(find.byType(Slider), findsOneWidget);
      final quality = _control(WindowsMusicStrings.playQuality, OutlinedButton);
      await _tap(tester, quality);
      await _tap(
        tester,
        find.widgetWithText(
          MenuItemButton,
          WindowsMusicPreferences.qualityName(AudioLevel.high),
        ),
      );
      expect(runtime.preferences.value.playQuality, AudioLevel.high);
      expect(runtime.player.qualities, [AudioLevel.high]);
      final fade = _control(IkStrings.fade, Switch);
      await _tap(tester, fade);
      expect(runtime.audio.fades.last.$1, isTrue);
      final slider = _control(IkStrings.fadeDuration, Slider);
      await tester.ensureVisible(slider);
      await tester.pumpAndSettle();
      final bounds = tester.getRect(slider);
      await tester.runAsync(() async {
        await tester.tapAt(
          Offset(bounds.left + bounds.width * .8, bounds.center.dy),
        );
        await _finishWrites(tester);
      });
      await tester.pumpAndSettle();
      final changed = AudioEffectsSettings.fromJson(
        box.get('audio_effects_settings'),
      );
      expect(changed.fadeDuration.inMilliseconds, greaterThan(800));
      expect(runtime.audio.fades.last.$2, changed.fadeDuration);
      await _tap(tester, _control(IkStrings.sleep, Switch));
      expect(runtime.timerState.enabled, isTrue);
      await _tap(tester, _control(IkStrings.timerDuration, OutlinedButton));
      await _tap(
        tester,
        find.widgetWithText(MenuItemButton, IkWorkspaceStrings.minutes(15)),
      );
      expect(runtime.timerState.duration, const Duration(minutes: 15));
      expect(runtime.timerState.remaining.inMinutes, 15);
      final saved = AudioEffectsSettings.fromJson(
        box.get('audio_effects_settings'),
      );
      expect(saved.sleepTimerEnabled, isTrue);
      expect(saved.sleepTimerDuration, const Duration(minutes: 15));
      expect(saved.equalizerEnabled, isTrue);
      expect(saved.equalizerPreset, EqualizerPreset.bassBoost);
      expect(runtime.audio.equalizerCalls, 1);
      await _tap(tester, _control(IkStrings.sleep, Switch));
      expect(runtime.expirations, 0);
      expect(runtime.timerState.enabled, isFalse);
      expect(
        AudioEffectsSettings.fromJson(box.get('audio_effects_settings'))
            .sleepTimerEnabled,
        isFalse,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        await box.close();
        box = await Hive.openBox('settings');
      });
      final restored = WindowsMusicPreferences(VideoPreferences(box))..load();
      expect(restored.value.playQuality, AudioLevel.high);
      restored.dispose();
      final restoredAudio = AudioEffectsSettings.fromJson(
        box.get('audio_effects_settings'),
      );
      expect(restoredAudio.fadeEnabled, isTrue);
      expect(restoredAudio.fadeDuration, changed.fadeDuration);
      expect(restoredAudio.sleepTimerDuration, const Duration(minutes: 15));
    });

    testWidgets('iOS ${scene.name} 系统歌词按能力开放，能去正在播放且保留旧偏好', (tester) async {
      var opened = 0;
      await _openSettings(
        tester,
        box,
        section: 'lyrics',
        size: scene.size,
        textScale: scene.scale,
        onOpenPlayer: () => opened++,
      );
      expect(find.text('画中画歌词'), findsNothing);
      expect(find.text('锁屏歌词'), findsNothing);
      final control = find.widgetWithText(SwitchListTile, '灵动岛歌词');
      expect(tester.widget<SwitchListTile>(control).onChanged, isNull);
      final desktop = find.widgetWithText(SwitchListTile, '桌面歌词');
      expect(tester.widget<SwitchListTile>(desktop).onChanged, isNull);
      expect(find.text('此安装包未包含 iPhone 系统歌词组件'), findsOneWidget);
      expect(find.byType(Slider), findsNothing);
      expect(find.text(IkWorkspaceStrings.lyricsColor), findsNothing);
      expect(find.text(IkWorkspaceStrings.lyricsHighlight), findsNothing);
      await _tap(tester, find.widgetWithText(OutlinedButton, '打开正在播放'));
      expect(opened, 1);
      expect(box.get('floating_lyrics_settings'), oldLyrics.toJson());
      expect(floatingCalls, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('安卓悬浮歌词滚动后反复展开色板，字号值和标题同行', (tester) async {
    await _openSettings(
      tester,
      box,
      platform: AppPlatform.android,
      section: 'lyrics',
      refinedLyrics: true,
      size: const Size(351, 780),
    );
    final header = find.text('歌词颜色');
    final page = find.byKey(
      const PageStorageKey('ik-mobile-settings-scroll-lyrics'),
    );
    await tester.drag(page, const Offset(0, -150));
    await tester.pumpAndSettle();
    for (final expanded in [true, false, true]) {
      await tester.ensureVisible(header);
      await tester.pumpAndSettle();
      await tester.tap(header);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.text(IkWorkspaceStrings.lyricsColor),
        expanded ? findsOneWidget : findsNothing,
      );
      expect(
        find.text(IkWorkspaceStrings.lyricsHighlight),
        expanded ? findsOneWidget : findsNothing,
      );
      if (expanded) {
        final palette = find.descendant(
          of: find.byKey(const ValueKey('ik-lyrics-colors')),
          matching: find.byWidgetPredicate(
            (w) =>
                w is SingleChildScrollView &&
                w.scrollDirection == Axis.horizontal,
          ),
        );
        expect(palette, findsNWidgets(3));
        final buttons = find.descendant(
          of: find.byKey(const ValueKey('ik-lyrics-colors')),
          matching: find.byTooltip(IkLyricsStyleStrings.customColor),
        );
        expect(buttons, findsNWidgets(3));
        final labels = [
          IkWorkspaceStrings.lyricsColor,
          IkWorkspaceStrings.lyricsHighlight,
          IkLyricsStyleStrings.background,
        ];
        final first = tester.getRect(palette.first);
        for (var i = 0; i < labels.length; i++) {
          final strip = tester.getRect(palette.at(i));
          expect(tester.getRect(find.text(labels[i])).left, first.left);
          expect(strip.left, first.left);
          expect(strip.right, first.right);
          expect(
            tester.getCenter(buttons.at(i)).dx,
            tester.getCenter(buttons.first).dx,
          );
        }
        await tester.ensureVisible(palette.first);
        await tester.pumpAndSettle();
        final black = find.descendant(
          of: palette.first,
          matching: find.byTooltip('#000000'),
        );
        await _tap(tester, black);
        expect(box.get('floating_lyrics_settings')['textColor'], 0xff000000);
        await tester.drag(palette.first, const Offset(-160, 0));
        await tester.pumpAndSettle();
      }
    }
    final title = tester.getRect(find.text(IkWorkspaceStrings.lyricsFontSize));
    final value = tester.getRect(find.text('31 px'));
    expect(value.left, greaterThan(title.right));
    expect(value.center.dy, inInclusiveRange(title.top, title.bottom));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('iOS 旧构造缺省不显示无回调的播放按钮', (tester) async {
    await _openSettings(tester, box, section: 'lyrics');
    expect(find.text('画中画歌词'), findsNothing);
    expect(find.text('锁屏歌词'), findsNothing);
    expect(find.widgetWithText(SwitchListTile, '灵动岛歌词'), findsOneWidget);
    expect(find.widgetWithText(SwitchListTile, '桌面歌词'), findsOneWidget);
    expect(find.text('打开正在播放'), findsNothing);
    expect(box.get('floating_lyrics_settings'), oldLyrics.toJson());
    expect(floatingCalls, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('iOS 音质保存失败仍有可见错误，不发布设置或切换歌曲', (tester) async {
    final runtime = await _openSettings(tester, box, failQualitySave: true);
    await _tap(
      tester,
      _control(WindowsMusicStrings.playQuality, OutlinedButton),
    );
    await _tap(
      tester,
      find.widgetWithText(
        MenuItemButton,
        WindowsMusicPreferences.qualityName(AudioLevel.high),
      ),
    );
    expect(
      find.text(WindowsMusicStrings.failure(DesktopFailure.saveFailed)),
      findsOneWidget,
    );
    expect(runtime.preferences.value.playQuality, isNull);
    expect(runtime.player.qualities, isEmpty);
    expect(box.get(WindowsMusicPreferences.key), isNull);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final platform in [AppPlatform.android, AppPlatform.windows]) {
    testWidgets('${platform.name} 既有浮窗设置仍显示原控件', (tester) async {
      await _openSettings(tester, box, section: 'lyrics', platform: platform);
      expect(find.text('iPhone 悬浮歌词尚未接通'), findsNothing);
      final toggle = find.byKey(const ValueKey('ik-workspace-lyrics'));
      expect(tester.widget<Switch>(toggle).onChanged, isNotNull);
      expect(find.text(IkWorkspaceStrings.lyricsColor), findsOneWidget);
      expect(find.text(IkWorkspaceStrings.lyricsHighlight), findsOneWidget);
      expect(box.get('floating_lyrics_settings'), oldLyrics.toJson());
      expect(floatingCalls, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

Future<_EffectsRuntime> _openEffects(
  WidgetTester tester, {
  required AppPlatform platform,
  required bool mobile,
  required VoidCallback onAudioSettings,
  bool equalizerSupported = false,
  bool equalizerFailed = false,
  SpatialAudioCapable? spatialBackend,
}) async {
  // ignore: invalid_use_of_visible_for_testing_member
  PlatformUtils.setDebugOverride(platform);
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final runtime = _EffectsRuntime(
    equalizerSupported: equalizerSupported,
    equalizerFailed: equalizerFailed,
    spatialBackend: spatialBackend,
  );
  // 由正式协调器执行无后端分支，避免直接伪造界面期望的状态。
  await runtime.initialize();
  final impulse = _ImpulseBackend();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        audioEffectsSettingsStoreProvider.overrideWithValue(runtime.store),
        ikAudioRuntimeProvider.overrideWith((ref) {
          ref.listen(
            audioEffectsSettingsProvider,
            (_, next) => runtime.audio.apply(next),
          );
          return runtime.audio;
        }),
        ikSpatialRuntimeProvider.overrideWith((ref) => runtime.spatial),
        ikImpulseRuntimeProvider.overrideWith(
          (ref) => IkImpulseCoordinator(
            capability: () => impulse,
            initial: const ImpulseSettings(),
            save: (_) async {},
            pollAutomatically: false,
          ),
        ),
      ],
      child: MaterialApp(
        theme: ThemeData(
          platform: platform == AppPlatform.ios
              ? TargetPlatform.iOS
              : TargetPlatform.android,
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: mobile
                ? Builder(
                    builder: (context) => TextButton(
                      onPressed: () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => ikMobileQuickEffects(
                          onAudioSettings: onAudioSettings,
                        ),
                      ),
                      child: const Text('打开音效弹层'),
                    ),
                  )
                : IkQuickEffectsButton(onAudioSettings: onAudioSettings),
          ),
        ),
      ),
    ),
  );
  await tester.tap(
    mobile
        ? find.text('打开音效弹层')
        : find.byTooltip(IkImpulseStrings.quickEffects),
  );
  await tester.pumpAndSettle();
  return runtime;
}

class _EffectsRuntime {
  _EffectsRuntime({
    this.equalizerSupported = false,
    this.equalizerFailed = false,
    SpatialAudioCapable? spatialBackend,
  }) {
    audio = IkAudioCoordinator(
      setFade: (enabled, duration) => fades.add((enabled, duration)),
      applyEqualizer: (_) async {
        equalizerCalls++;
        if (!equalizerSupported) throw UnsupportedError('equalizer');
        if (equalizerFailed) throw StateError('后端处理失败');
      },
    );
    spatial = IkSpatialCoordinator(
      capability: () => spatialBackend,
      initial: const SpatialSettings(),
      save: (value) async => spatialSaves.add(value),
      pollAutomatically: false,
    );
  }
  final bool equalizerSupported;
  bool equalizerFailed;
  int equalizerCalls = 0;
  final fades = <(bool, Duration)>[];
  final store = MemoryAudioEffectsSettingsStore();
  final spatialSaves = <SpatialSettings>[];
  late final IkAudioCoordinator audio;
  late final IkSpatialCoordinator spatial;

  Future<void> initialize([
    AudioEffectsSettings settings = const AudioEffectsSettings(),
  ]) async {
    await audio.apply(settings);
    await spatial.initialize();
  }
}

class _SpatialBackend implements SpatialAudioCapable {
  _SpatialBackend({required this.failing});
  bool failing;
  final applied = <SpatialSettings>[];
  @override
  Future<bool> supportsSpatialAudio() async => true;
  @override
  Future<void> applySpatialAudio(
    SpatialSettings settings,
    int requestId,
  ) async {
    if (failing) throw StateError('后端处理失败');
    applied.add(settings);
  }

  @override
  Future<SpatialProcessingReport> readSpatialAudio() async =>
      const SpatialProcessingReport(requestId: -1, processedFrames: 0);
}

class _ImpulseBackend implements ImpulseAudioCapable, ImpulsePresetCapable {
  int request = -1, frames = 0;
  ImpulseSettings applied = const ImpulseSettings();
  String? error;
  @override
  Future<bool> supportsImpulseAudio() async => true;
  @override
  Future<bool> supportsImpulsePresets() async => true;
  @override
  Future<void> applyImpulseAudio(
    ImpulseSettings settings,
    int requestId,
  ) async {
    applied = settings;
    request = requestId;
  }

  @override
  Future<ImpulseProcessingReport> readImpulseAudio() async =>
      ImpulseProcessingReport(
        requestId: request,
        processedFrames: frames,
        enabled: applied.enabled,
        presetId: applied.presetId,
        error: error,
      );
}

class _SettingsRuntime {
  _SettingsRuntime(this.preferences, {SpatialAudioCapable? spatialBackend})
    : audio = _EffectsRuntime(spatialBackend: spatialBackend);
  final WindowsMusicPreferences preferences;
  final _EffectsRuntime audio;
  final player = _SettingsPlayer();
  final impulse = _ImpulseBackend();
  late SleepTimerNotifier timer;
  late ProviderContainer container;
  SleepTimerState get timerState => container.read(sleepTimerProvider);
  int expirations = 0;
}

Future<_SettingsRuntime> _openSettings(
  WidgetTester tester,
  Box box, {
  AppPlatform platform = AppPlatform.ios,
  String section = 'audio',
  Size size = const Size(393, 852),
  double textScale = 1,
  VoidCallback? onOpenPlayer,
  bool failQualitySave = false,
  bool refinedLyrics = false,
  IosPlaybackMix? mix,
  SpatialAudioCapable? spatialBackend,
}) async {
  // ignore: invalid_use_of_visible_for_testing_member
  PlatformUtils.setDebugOverride(platform);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final preferences = VideoPreferences(box);
  final unified = WindowsMusicPreferences(
    preferences,
    write: (value) async {
      if (failQualitySave) throw StateError('存储不可写');
      await box.putAll(value);
    },
  )..load();
  addTearDown(unified.dispose);
  final runtime = _SettingsRuntime(unified, spatialBackend: spatialBackend);
  const initial = AudioEffectsSettings(
    equalizerEnabled: true,
    equalizerPreset: EqualizerPreset.bassBoost,
  );
  await runtime.audio.initialize(initial);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (mix != null) iosPlaybackMixProvider.overrideWith((ref) => mix),
        playerProvider.overrideWith((ref) => runtime.player),
        audioEffectsSettingsProvider.overrideWith(
          (ref) => IkStrictAudioSettings(
            initial: initial,
            write: (value) => box.put('audio_effects_settings', value),
          ),
        ),
        ikAudioRuntimeProvider.overrideWith((ref) {
          ref.listen(
            audioEffectsSettingsProvider,
            (_, next) => runtime.audio.audio.apply(next),
          );
          return runtime.audio.audio;
        }),
        ikSpatialRuntimeProvider.overrideWith((ref) => runtime.audio.spatial),
        ikImpulseRuntimeProvider.overrideWith(
          (ref) => IkImpulseCoordinator(
            capability: () => runtime.impulse,
            initial: const ImpulseSettings(),
            save: (value) => box.put('ik.impulse.v1', value.toMap()),
            pollAutomatically: false,
          ),
        ),
        sleepTimerProvider.overrideWith((ref) {
          final settings = ref.read(audioEffectsSettingsProvider);
          runtime.timer = SleepTimerNotifier(
            pausePlayback: () async => runtime.expirations++,
            fadeOutPause: () async => runtime.expirations++,
            persist: ({required enabled, required remaining}) => ref
                .read(audioEffectsSettingsProvider.notifier)
                .setSleepTimerState(enabled: enabled, remaining: remaining),
            initialDuration: settings.sleepTimerDuration,
          );
          ref.listen(audioEffectsSettingsProvider, (previous, next) {
            if (previous?.sleepTimerDuration != next.sleepTimerDuration) {
              runtime.timer.setDuration(next.sleepTimerDuration);
            }
          });
          return runtime.timer;
        }),
      ],
      child: MaterialApp(
        theme: ThemeData(
          platform: platform == AppPlatform.ios
              ? TargetPlatform.iOS
              : TargetPlatform.android,
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: IkMobileScope.configured(
            onRecent: () {},
            compactDetails: true,
            refinedPages: true,
            child: IkSettingsWorkspace.mobile(
              preferences: preferences,
              unified: unified,
              initialSection: section,
              refinedLyrics: refinedLyrics,
              onThemeChanged: () {},
              onAccount: (_) {},
              onSync: (_) {},
              onSources: () {},
              onDirectory: () {},
              onDownloads: () {},
              onCache: () {},
              onOpenPlayer: onOpenPlayer,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  runtime.container = ProviderScope.containerOf(
    tester.element(find.byType(IkSettingsWorkspace)),
  );
  return runtime;
}

Finder _control(String title, Type type) => find.descendant(
  of: find.widgetWithText(IkSettingRow, title),
  matching: find.byType(type),
);

Future<void> _finishWrites(WidgetTester tester) async {
  await tester.pump();
  for (var attempt = 0; attempt < 200; attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await tester.pump();
    if (find.text(IkWorkspaceStrings.busy).evaluate().isEmpty) return;
  }
  throw StateError('设置保存未完成');
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    await tester.tap(finder);
    await _finishWrites(tester);
  });
  await tester.pumpAndSettle();
}

class _SettingsPlayer extends StateNotifier<PlayerState>
    implements PlayerNotifier {
  _SettingsPlayer()
    : super(
        const PlayerState(
          currentSong: Song(
            id: 'quality-gate',
            platform: PlatformType.qq,
            name: '音质验收歌曲',
            artists: [],
          ),
        ),
      );
  final qualities = <AudioLevel>[];
  @override
  Future<void> switchQuality(
    AudioLevel quality, {
    bool preferHighest = false,
  }) async => qualities.add(quality);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void _expectDisabled(
  WidgetTester tester,
  String label, {
  required bool mobile,
}) {
  final text = find.text(label);
  expect(text, findsOneWidget);
  final entry = find.ancestor(
    of: text,
    matching: find.byType(mobile ? ListTile : MenuItemButton),
  );
  expect(entry, findsOneWidget);
  if (mobile) {
    final tile = tester.widget<ListTile>(entry);
    expect(tile.enabled, isFalse, reason: label);
    expect(tile.onTap, isNull, reason: label);
  } else {
    expect(
      tester.widget<MenuItemButton>(entry).onPressed,
      isNull,
      reason: label,
    );
  }
}
