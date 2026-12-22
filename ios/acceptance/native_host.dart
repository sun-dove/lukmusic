import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// XCTest 的宿主保持空闲，让原生沙箱边界由各个验收场景独立控制。
void main() {
  runApp(const MaterialApp(home: Scaffold(body: Text('LukMusic 沙箱验收'))));
  if (!Platform.isIOS) return;
  final request = File(
    '${Directory.systemTemp.path}/lukmusic-lyrics-probe-request',
  );
  if (!request.existsSync()) return;
  request.deleteSync();
  unawaited(_probeLyrics());
}

Future<void> _probeLyrics() async {
  const channel = MethodChannel('ik.music/ios.systemLyrics');
  final report = File(
    '${Directory.systemTemp.path}/lukmusic-lyrics-probe.json',
  );
  final result = <String, Object>{};
  try {
    final binding = WidgetsBinding.instance;
    await binding.endOfFrame.timeout(const Duration(seconds: 10));
    if (binding.lifecycleState != AppLifecycleState.resumed) {
      final active = Completer<void>();
      final listener = AppLifecycleListener(onResume: active.complete);
      try {
        await active.future.timeout(const Duration(seconds: 10));
      } finally {
        listener.dispose();
      }
    }

    // 前十二秒连续采样，随后停止投递，分别观察整行平移和系统独立换句。
    channel.setMethodCallHandler((call) async => call.method == 'state');
    final owner = 'lyrics-probe-${DateTime.now().microsecondsSinceEpoch}';
    final initial = await channel.invokeMapMethod<String, dynamic>('ready', {
      'owner': owner,
      'keepLyricsOnLock': true,
    });
    if (initial?['lockActive'] == true) {
      await channel.invokeMethod<void>('stopLock');
    }
    result['anchorMs'] = DateTime.now().millisecondsSinceEpoch;
    final elapsed = Stopwatch()..start();
    final playback = {
      'owner': owner,
      'key': 'local:lyrics-probe',
      'title': '模拟器歌词验收',
      'speed': 1.0,
      'duration': 244.0,
      'playing': true,
      'measuredLyrics': true,
      'cardLyrics': true,
    };
    final accepted = await channel.invokeMethod<bool>('sync', {
      ...playback,
      'revision': 1,
      'position': 0.0,
      'lines': [
        {'time': 2.0, 'text': '一二三四五六七八九十'},
        {'time': 6.0, 'text': '春风吹过远方的山和海'},
        {'time': 10.0, 'text': '春风吹过远方的山和海'},
        {'time': 14.0, 'text': '山海'},
        {'time': 22.0, 'text': '一二三四五六七八九十'},
        {'time': 32.0, 'text': '归途'},
        {'time': 38.0, 'text': '春风吹过远方的山和海'},
        {'time': 48.0, 'text': '星辰'},
        {'time': 52.0, 'text': '风吹过山川和海洋我们再相见'},
        {'time': 64.0, 'text': '远航'},
        {'time': 70.0, 'text': '终章'},
        // 歌词行数超过一轮显示容量，验证整批视图归档后的表现。
        for (var i = 0; i < 55; i++) {'time': 78.0 + i * 3, 'text': '第$i句后续歌词'},
      ],
    });
    if (accepted != true) throw StateError('歌词时间表未被接收');
    final state = await channel.invokeMapMethod<String, dynamic>('startLock');
    if (state?['lockActive'] != true) throw StateError('歌词实时活动未启动');
    var revision = 1;
    Timer.periodic(const Duration(milliseconds: 200), (timer) async {
      final position = elapsed.elapsedMicroseconds / 1000000;
      if (position >= 12) {
        timer.cancel();
        return;
      }
      await channel.invokeMethod<bool>('sync', {
        ...playback,
        'revision': ++revision,
        'position': position,
      });
    });
    result['status'] = 'ready';
  } catch (error) {
    result['status'] = 'error';
    result['error'] = error.toString();
  }
  final pending = File('${report.path}.tmp');
  await pending.writeAsString(jsonEncode(result), flush: true);
  await pending.rename(report.path);
}
