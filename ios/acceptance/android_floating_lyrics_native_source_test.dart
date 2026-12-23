import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final activity = File(
    'android/app/src/main/kotlin/com/mconnect/mconnect/MainActivity.kt',
  ).readAsStringSync();
  final controller = File(
    'android/app/src/main/kotlin/com/mconnect/mconnect/FloatingLyricsController.kt',
  ).readAsStringSync();
  final lockWindows = _method(
    controller,
    'private fun updateLockedControlWindow',
  );
  final unlockMenu = _method(controller, 'private fun showUnlockMenu');
  final lockFlags = _method(controller, 'private fun windowFlags');
  final updateWindowFlags = _method(controller, 'private fun applyWindowFlags');
  final moveLockWindow = _method(
    controller,
    'private fun updateLockedControlPosition',
  );
  final applyTextSize = _method(controller, 'private fun applyTextSize');
  final applyTexts = _method(controller, 'private fun applyTexts');
  final configurationChange = _method(controller, 'fun onConfigurationChanged');
  final removeWindows = _method(controller, 'private fun removeOverlay');

  test('进入播放器同时隐藏歌词和解锁窗，退出恢复，保留原生窗口和用户开关', () {
    expect(
      _method(activity, 'override fun onStart()'),
      contains('setPlayerVisible(true)'),
    );
    expect(
      _method(activity, 'override fun onStop()'),
      contains('setPlayerVisible(false)'),
    );
    final transition = _method(controller, 'fun setPlayerVisible');
    expect(transition, contains('overlayView?.visibility ='));
    expect(transition, contains('lockedControlView?.visibility ='));
    expect(transition, contains('View.GONE'));
    expect(transition, contains('View.VISIBLE'));
    expect(transition, isNot(contains('removeOverlay(')));
    expect(transition, isNot(contains('hiddenByUser =')));
    expect(transition, contains('updateFrameLoop()'));
    for (final method in [
      _method(controller, 'private fun createOverlay'),
      lockWindows,
    ]) {
      expect(method, contains('root.visibility ='));
      expect(
        method.indexOf('root.visibility ='),
        lessThan(method.indexOf('windowManager.addView(')),
      );
    }
  });

  test('锁定歌词窗点击穿透，独立锁控窗可以接收点击', () {
    expect(controller, contains('import android.hardware.input.InputManager'));
    expect(lockFlags, contains('FLAG_NOT_TOUCHABLE'));
    expect(
      lockWindows,
      contains('WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE'),
    );
    expect(
      lockWindows,
      isNot(contains('WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE')),
    );
    expect(updateWindowFlags, contains('maximumObscuringOpacityForTouch'));
    expect(
      updateWindowFlags,
      contains('Build.VERSION.SDK_INT >= Build.VERSION_CODES.S'),
    );
    expect(updateWindowFlags, contains('Context.INPUT_SERVICE'));
    expect(updateWindowFlags, contains('} else {'));
    expect(
      updateWindowFlags.substring(updateWindowFlags.indexOf('} else {')),
      contains('1f'),
    );
  });

  test('锁定控制窗按图标偏好重建并提供解锁入口', () {
    expect(lockWindows, contains('existing.tag == showLockIcon'));
    expect(lockWindows, contains('R.drawable.fl_ic_lock'));
    expect(lockWindows, contains('showUnlockMenu(root)'));
    expect(unlockMenu, contains('menu.add("解锁桌面歌词")'));
    expect(lockWindows, contains('toggleLock()'));
  });

  test('锁定控件跟随主歌词窗，关闭时移除两个原生窗口', () {
    expect(moveLockWindow, contains('textLayout.getLineLeft(0)'));
    expect(moveLockWindow, contains('textLayout.getLineRight(0)'));
    expect(moveLockWindow, contains('leftCandidate >= 0'));
    expect(
      moveLockWindow,
      contains('rightCandidate + controlSize <= screenWidth'),
    );
    expect(moveLockWindow, contains('val nextY = ('));
    expect(
      moveLockWindow,
      contains('if (params.x == nextX && params.y == nextY) return'),
    );
    expect(applyTextSize, contains('updateLockedControlPosition()'));
    expect(applyTexts, contains('val geometryChanged ='));
    expect(applyTexts, contains('if (geometryChanged)'));
    expect(applyTexts, contains('updateLockedControlPosition()'));
    expect(configurationChange, contains('updateLockedControlPosition()'));
    expect(removeWindows, contains('windowManager.removeView(it)'));
    expect(removeWindows, contains('lockedControlView = null'));
    expect(removeWindows, contains('overlayView = null'));
  });
}

String _method(String source, String declaration) {
  final start = source.indexOf(declaration);
  if (start < 0) throw StateError('原生验收找不到方法：$declaration');
  final open = source.indexOf('{', start);
  var depth = 0;
  for (var index = open; index < source.length; index++) {
    if (source[index] == '{') depth++;
    if (source[index] == '}' && --depth == 0) {
      return source.substring(start, index + 1);
    }
  }
  throw StateError('原生验收无法解析方法：$declaration');
}
