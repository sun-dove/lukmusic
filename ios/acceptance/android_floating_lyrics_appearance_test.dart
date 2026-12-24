// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mconnect/features/player/presentation/providers/lyrics_provider.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/lyrics/models/lyrics_line.dart';
import 'package:mconnect/features/floating_lyrics/data/floating_lyrics_models.dart';
import 'package:mconnect/features/floating_lyrics/presentation/providers/floating_lyrics_provider.dart';
import 'package:mconnect/l10n/ik_lyrics_style_strings.dart';
import 'package:mconnect/video_app/ik/ik_lyrics_action.dart';
import 'package:mconnect/video_app/ik/ik_desktop_lyrics_style.dart';
import 'package:mconnect/video_app/ik/mobile/ik_android_floating_lyrics_appearance.dart';
import 'package:mconnect/core/widgets/music_color_picker.dart';
import 'package:path/path.dart' as p;

const _channel = MethodChannel('com.mconnect.mconnect/floating_lyrics');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Box settingsBox;

  setUp(() async {
    root = await Directory.systemTemp.createTemp(
      'lukmusic-android-floating-lyrics-',
    );
    Hive.init(root.path);
    settingsBox = await Hive.openBox('settings');
  });

  tearDown(() async {
    await settingsBox.close();
    final temporaryRoot = await Directory.systemTemp.resolveSymbolicLinks();
    final target = await root.resolveSymbolicLinks();
    if (!p.isWithin(temporaryRoot, target) ||
        !p.basename(target).startsWith('lukmusic-android-floating-lyrics-')) {
      throw StateError('拒绝清理验收目录之外的路径');
    }
    await Directory(target).delete(recursive: true);
  });

  test('旧设置未包含新增字段时保持原有透明背景且继续显示锁图标', () {
    final old = FloatingLyricsSettings.fromJson({
      'backgroundColor': const Color(0x00123456).toARGB32(),
      'isLocked': true,
    });

    expect(old.backgroundOpacity, isNull);
    expect(old.backgroundColor.a, 0);
    expect(old.showLockIcon, isTrue);
    expect(old.isLocked, isTrue);
  });

  test('背景透明度、阴影和锁图标设置能保存并在重新加载后读回', () async {
    final notifier = FloatingLyricsNotifier();
    await notifier.updateAppearance(
      backgroundColor: const Color(0xff263238),
      backgroundOpacity: 0.11,
      shadowOpacity: 0.34,
      showLockIcon: false,
    );
    notifier.dispose();

    final reopened = FloatingLyricsNotifier();
    expect(reopened.state.backgroundOpacity, 0.11);
    expect(reopened.state.backgroundColor, const Color(0xff263238));
    expect(reopened.state.shadowOpacity, 0.34);
    expect(reopened.state.showLockIcon, isFalse);
    reopened.dispose();
  });

  test('显示锁图标为默认值时仍写入可覆盖原生旧状态的字段', () {
    expect(
      const FloatingLyricsSettings(showLockIcon: true).toJson()['showLockIcon'],
      isTrue,
    );
    expect(
      const FloatingLyricsSettings(showLockIcon: false)
          .toJson()['showLockIcon'],
      isFalse,
    );
  });

  test('背景透明度与阴影强度保留零值并限制到百分比范围', () async {
    final notifier = FloatingLyricsNotifier();
    await notifier.updateAppearance(backgroundOpacity: -0.4, shadowOpacity: 0);
    expect(notifier.state.backgroundOpacity, 0);
    expect(notifier.state.shadowOpacity, 0);

    await notifier.updateAppearance(backgroundOpacity: 1.4, shadowOpacity: 1);
    expect(notifier.state.backgroundOpacity, 1);
    expect(notifier.state.shadowOpacity, 1);
    notifier.dispose();
  });

  test('外观、锁定、字号和启用并发保存时保留所有最新字段', () async {
    final notifier = FloatingLyricsNotifier();
    final writes = <Future<void>>[
      notifier.setLocked(true),
      notifier.updateAppearance(
        backgroundColor: const Color(0xff172a32),
        backgroundOpacity: 0.11,
      ),
      notifier.setFontSize(31),
      notifier.updateAppearance(showLockIcon: false, shadowOpacity: 0.34),
      notifier.setEnabled(true),
    ];

    await Future.wait(writes);

    expect(notifier.state.enabled, isTrue);
    expect(notifier.state.isLocked, isTrue);
    expect(notifier.state.backgroundColor, const Color(0xff172a32));
    expect(notifier.state.backgroundOpacity, 0.11);
    expect(notifier.state.fontSize, 31);
    expect(notifier.state.shadowOpacity, 0.34);
    expect(notifier.state.showLockIcon, isFalse);
    final persisted = FloatingLyricsSettings.fromJson(
      settingsBox.get('floating_lyrics_settings') as Map,
    );
    expect(persisted.enabled, isTrue);
    expect(persisted.isLocked, isTrue);
    expect(persisted.backgroundOpacity, 0.11);
    expect(persisted.fontSize, 31);
    expect(persisted.shadowOpacity, 0.34);
    expect(persisted.showLockIcon, isFalse);
    notifier.dispose();
  });

  test('外观保存进行中发生锁定更新后界面状态与持久值一致', () async {
    final notifier = FloatingLyricsNotifier();
    final lockWrite = Completer<void>();
    final subscription = settingsBox
        .watch(key: 'floating_lyrics_settings')
        .listen((_) {
          if (!lockWrite.isCompleted) {
            lockWrite.complete(notifier.setLocked(true));
          }
        });

    await notifier.updateAppearance(backgroundOpacity: 0.42);
    await lockWrite.future.timeout(const Duration(seconds: 3));
    await subscription.cancel();

    final persisted = FloatingLyricsSettings.fromJson(
      settingsBox.get('floating_lyrics_settings') as Map,
    );
    expect(notifier.state.backgroundOpacity, 0.42);
    expect(notifier.state.isLocked, isTrue);
    expect(persisted.backgroundOpacity, notifier.state.backgroundOpacity);
    expect(persisted.isLocked, notifier.state.isLocked);
    notifier.dispose();
  });

  test('严格启用先入队时后续外观保存仍保留启用状态', () async {
    final notifier = IkStrictFloatingLyricsNotifier();
    final enabling = notifier.saveEnabledStrict(true);
    final appearance = notifier.updateAppearance(
      backgroundOpacity: 0.42,
      showLockIcon: false,
    );
    await Future.wait([enabling, appearance]);

    expect(notifier.state.enabled, isTrue);
    expect(notifier.state.backgroundOpacity, 0.42);
    expect(notifier.state.showLockIcon, isFalse);
    notifier.dispose();

    final reopened = FloatingLyricsNotifier();
    expect(reopened.state.enabled, isTrue);
    expect(reopened.state.backgroundOpacity, 0.42);
    expect(reopened.state.showLockIcon, isFalse);
    reopened.dispose();
  });

  testWidgets('移动端桌面歌词文字和底色一起收起，字号外观仍可操作', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          floatingLyricsProvider.overrideWith((ref) => _AppearanceNotifier()),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: IkAndroidFloatingLyricsAppearance(
                colorControls: [Text('普通色'), Text('高亮色')],
              ),
            ),
          ),
        ),
      ),
    );
    final header = find.text('歌词颜色');
    for (final expanded in [false, true, false]) {
      final expected = expanded ? findsOneWidget : findsNothing;
      expect(find.text('普通色'), expected);
      expect(find.text('高亮色'), expected);
      expect(find.byType(MusicColorPalette), expected);
      expect(
        find.byKey(const ValueKey('android-floating-lyrics-底色不透明度')),
        findsOneWidget,
      );
      await tester.tap(header);
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('外观设置即时更新预览并保留隐藏锁图标的唤回提示', (tester) async {
    final notifier = _AppearanceNotifier();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [floatingLyricsProvider.overrideWith((ref) => notifier)],
        child: const MaterialApp(
          home: Scaffold(body: IkAndroidFloatingLyricsAppearance()),
        ),
      ),
    );

    final palette = tester.widget<MusicColorPalette>(
      find.byType(MusicColorPalette),
    );
    palette.onChanged!(const Color(0xff172a32));
    tester
        .widget<Slider>(
          find.byKey(const ValueKey('android-floating-lyrics-底色不透明度')),
        )
        .onChanged!(0.11);
    tester
        .widget<Slider>(
          find.byKey(const ValueKey('android-floating-lyrics-阴影强度')),
        )
        .onChanged!(0.34);
    await tester.tap(
      find.byKey(const ValueKey('android-floating-lyrics-lock-icon')),
    );
    await tester.pumpAndSettle();

    final preview = tester.widget<Container>(
      find.byKey(const ValueKey('android-floating-lyrics-preview')),
    );
    expect(
      (preview.decoration! as BoxDecoration).color!.toARGB32(),
      const Color(0x1c172a32).toARGB32(),
    );
    final previewTexts = tester.widgetList<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('android-floating-lyrics-preview')),
        matching: find.byType(Text),
      ),
    );
    expect(previewTexts.first.style!.shadows, hasLength(1));
    expect(
      previewTexts.first.style!.shadows!.single.color.a,
      closeTo(0.34, .01),
    );
    expect(notifier.state.showLockIcon, isFalse);
    expect(find.text('锁定后点浮层旁的三点菜单可解锁'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('底色预设可恢复透明并保留其他歌词样式', (tester) async {
    final notifier = _AppearanceNotifier();
    await notifier.updateAppearance(
      textColor: const Color(0xff123456),
      highlightColor: const Color(0xfff2cc75),
      backgroundColor: const Color(0xff263238),
      backgroundOpacity: 0.42,
      fontSize: 28,
      shadowOpacity: 0.34,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [floatingLyricsProvider.overrideWith((ref) => notifier)],
        child: const MaterialApp(
          home: Scaffold(body: IkAndroidFloatingLyricsAppearance()),
        ),
      ),
    );

    tester.widget<MusicColorPalette>(find.byType(MusicColorPalette)).onChanged!(
      const Color(0xff172a32),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(ValueKey('${IkLyricsStyleStrings.background}-default-color')),
    );
    await tester.pumpAndSettle();

    expect(notifier.state.backgroundColor, Colors.transparent);
    expect(notifier.state.backgroundOpacity, 0.42);
    expect(notifier.state.textColor, const Color(0xff123456));
    expect(notifier.state.highlightColor, const Color(0xfff2cc75));
    expect(notifier.state.fontSize, 28);
    expect(notifier.state.shadowOpacity, 0.34);
    final preview = tester.widget<Container>(
      find.byKey(const ValueKey('android-floating-lyrics-preview')),
    );
    expect((preview.decoration! as BoxDecoration).color, Colors.transparent);
    tester.widget<MusicColorPalette>(find.byType(MusicColorPalette)).onChanged!(
      const Color(0xff172a32),
    );
    await tester.pumpAndSettle();
    expect(notifier.state.backgroundOpacity, 0.42);
    final coloredPreview = tester.widget<Container>(
      find.byKey(const ValueKey('android-floating-lyrics-preview')),
    );
    expect(
      (coloredPreview.decoration! as BoxDecoration).color!.a,
      closeTo(0.42, 0.01),
    );
    expect(tester.takeException(), isNull);
  });

  test('Windows presentation keeps default background transparent and other color opacity', () {
    const settings = FloatingLyricsSettings(backgroundColor: Color(0xff263238));
    final transparent = const IkDesktopLyricsStyle(
      backgroundColor: Colors.transparent,
      backgroundOpacity: 0.42,
    ).presentation(settings);
    final restoredColor = const IkDesktopLyricsStyle(
      backgroundColor: Color(0xff263238),
      backgroundOpacity: 0.42,
    ).presentation(settings);

    expect(Color((transparent['backgroundColor']! as num).toInt()).a, 0);
    expect(
      Color((restoredColor['backgroundColor']! as num).toInt()).a,
      closeTo(0.42, 0.01),
    );
    expect(
      const IkDesktopLyricsStyle(
        backgroundColor: Colors.transparent,
        backgroundOpacity: 0.42,
      ).resolve(settings).effectiveBackgroundColor,
      Colors.transparent,
    );
    expect(
      const IkDesktopLyricsStyle(
        backgroundColor: Color(0xff263238),
        backgroundOpacity: 0.42,
      ).resolve(settings).effectiveBackgroundColor.a,
      closeTo(0.42, 0.01),
    );
  });

  testWidgets('外观保存失败时显示重试提示且保留上次设置', (tester) async {
    final notifier = _AppearanceNotifier();
    notifier.failSaves = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [floatingLyricsProvider.overrideWith((ref) => notifier)],
        child: const MaterialApp(
          home: Scaffold(body: IkAndroidFloatingLyricsAppearance()),
        ),
      ),
    );

    await tester.tap(
      find.byKey(const ValueKey('android-floating-lyrics-lock-icon')),
    );
    await tester.pumpAndSettle();

    expect(notifier.state.showLockIcon, isTrue);
    expect(find.text('保存失败，请重新调整后重试'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('透明度与隐藏锁图标变化会发到 Android 原生浮层', () async {
    final updates = <Map<dynamic, dynamic>>[];
    final updateWaiters = <Completer<void>>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'canDrawOverlays') return true;
      if (call.method == 'update') {
        updates.add(call.arguments! as Map<dynamic, dynamic>);
        if (updates.length <= updateWaiters.length) {
          updateWaiters[updates.length - 1].complete();
        }
        return true;
      }
      return null;
    });

    final notifier = FloatingLyricsNotifier();
    await notifier.setEnabled(true);
    late FloatingLyricsSyncController controller;
    final syncProvider = Provider((ref) {
      controller = FloatingLyricsSyncController(
        ref,
        sampledPayload: () => const FloatingLyricsPayload(text: '歌词样本'),
      );
      ref.onDispose(controller.dispose);
      return controller;
    });
    final container = ProviderContainer(
      overrides: [
        floatingLyricsProvider.overrideWith((ref) => notifier),
        playerProvider.overrideWith((ref) => _Player()),
        lyricsProvider.overrideWith(
          (ref) async => const LyricsDocument(
            lines: [LyricsLine(timestamp: Duration.zero, text: '歌词样本')],
          ),
        ),
      ],
    );
    try {
      container.read(syncProvider);
      final firstUpdate = Completer<void>();
      updateWaiters.add(firstUpdate);
      await controller.sync();
      await firstUpdate.future.timeout(const Duration(seconds: 3));
      expect(updates, hasLength(1));

      final secondUpdate = Completer<void>();
      updateWaiters.add(secondUpdate);
      await notifier.updateAppearance(
        backgroundOpacity: 0.42,
        showLockIcon: false,
      );
      await secondUpdate.future.timeout(const Duration(seconds: 3));
      expect(updates, hasLength(2));
      expect(updates.last['backgroundOpacity'], 0.42);
      expect(updates.last['showLockIcon'], isFalse);

      final thirdUpdate = Completer<void>();
      updateWaiters.add(thirdUpdate);
      await notifier.updateAppearance(showLockIcon: true);
      await thirdUpdate.future.timeout(const Duration(seconds: 3));
      expect(updates, hasLength(3));
      expect(updates.last['showLockIcon'], isTrue);
    } finally {
      container.dispose();
      messenger.setMockMethodCallHandler(_channel, null);
    }
  });
}

class _AppearanceNotifier extends FloatingLyricsNotifier {
  bool failSaves = false;

  @override
  Future<void> updateAppearance({
    Color? textColor,
    Color? highlightColor,
    Color? backgroundColor,
    double? backgroundOpacity,
    double? fontSize,
    double? shadowOpacity,
    bool? showLockIcon,
  }) async {
    if (failSaves) throw StateError('设置写入失败');
    state = state.copyWith(
      textColor: textColor,
      highlightColor: highlightColor,
      backgroundColor: backgroundColor,
      backgroundOpacity: backgroundOpacity,
      fontSize: fontSize,
      shadowOpacity: shadowOpacity,
      showLockIcon: showLockIcon,
    );
  }
}

class _Player extends StateNotifier<PlayerState> implements PlayerNotifier {
  _Player() : super(const PlayerState());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
