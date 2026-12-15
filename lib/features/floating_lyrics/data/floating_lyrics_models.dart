import 'package:flutter/material.dart';

@immutable
class FloatingLyricsSettings {
  final bool enabled;
  final Color textColor;
  final Color highlightColor;
  final Color backgroundColor;
  final double? backgroundOpacity;
  final bool showLockIcon;
  final double fontSize;
  final double strokeWidth;
  final double shadowOpacity;
  final double width;
  final double height;
  final bool isLocked;
  final bool singleLine;
  final String? fontFamily;
  final String? nativeFontFile;

  /// Vertical overlay offset in physical pixels. The Android overlay owns the
  /// live value while it is on screen and only seeds it when the window is
  /// created, so this never fights an in-progress drag.
  final double positionY;

  const FloatingLyricsSettings({
    this.enabled = false,
    this.textColor = const Color(0xFFFFFFFF),
    this.highlightColor = const Color(0xFFFFD44A),
    this.backgroundColor = Colors.transparent,
    this.backgroundOpacity,
    this.showLockIcon = true,
    this.fontSize = 23,
    this.strokeWidth = 0.7,
    this.shadowOpacity = 0.78,
    this.width = 320,
    this.height = 92,
    this.isLocked = false,
    this.singleLine = true,
    this.fontFamily,
    this.nativeFontFile,
    this.positionY = 160,
  });

  FloatingLyricsSettings copyWith({
    bool? enabled,
    Color? textColor,
    Color? highlightColor,
    Color? backgroundColor,
    double? backgroundOpacity,
    bool? showLockIcon,
    double? fontSize,
    double? strokeWidth,
    double? shadowOpacity,
    double? width,
    double? height,
    bool? isLocked,
    bool? singleLine,
    String? fontFamily,
    String? nativeFontFile,
    bool resetFont = false,
    double? positionY,
  }) {
    return FloatingLyricsSettings(
      enabled: enabled ?? this.enabled,
      textColor: textColor ?? this.textColor,
      highlightColor: highlightColor ?? this.highlightColor,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
      showLockIcon: showLockIcon ?? this.showLockIcon,
      fontSize: fontSize ?? this.fontSize,
      strokeWidth: strokeWidth ?? this.strokeWidth,
      shadowOpacity: shadowOpacity ?? this.shadowOpacity,
      width: width ?? this.width,
      height: height ?? this.height,
      isLocked: isLocked ?? this.isLocked,
      singleLine: singleLine ?? this.singleLine,
      fontFamily: resetFont ? null : fontFamily ?? this.fontFamily,
      nativeFontFile: resetFont ? null : nativeFontFile ?? this.nativeFontFile,
      positionY: positionY ?? this.positionY,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'enabled': enabled,
      'textColor': textColor.toARGB32(),
      'highlightColor': highlightColor.toARGB32(),
      'backgroundColor': backgroundColor.toARGB32(),
      if (backgroundOpacity != null) 'backgroundOpacity': backgroundOpacity,
      'showLockIcon': showLockIcon,
      'fontSize': fontSize,
      'strokeWidth': strokeWidth,
      'shadowOpacity': shadowOpacity,
      'width': width,
      'height': height,
      'isLocked': isLocked,
      'singleLine': singleLine,
      if (fontFamily != null) 'fontFamily': fontFamily,
      if (nativeFontFile != null) 'nativeFontFile': nativeFontFile,
      'positionY': positionY,
    };
  }

  factory FloatingLyricsSettings.fromJson(Map<dynamic, dynamic> json) {
    return FloatingLyricsSettings(
      enabled: json['enabled'] as bool? ?? false,
      textColor: Color(
        json['textColor'] as int? ?? const Color(0xFFFFFFFF).toARGB32(),
      ),
      highlightColor: Color(
        json['highlightColor'] as int? ?? const Color(0xFFFFD44A).toARGB32(),
      ),
      backgroundColor: Color(
        json['backgroundColor'] as int? ?? Colors.transparent.toARGB32(),
      ),
      backgroundOpacity: (json['backgroundOpacity'] as num?)?.toDouble().clamp(
        0.0,
        1.0,
      ),
      showLockIcon: json['showLockIcon'] as bool? ?? true,
      fontSize: (json['fontSize'] as num?)?.toDouble() ?? 23,
      strokeWidth: (json['strokeWidth'] as num?)?.toDouble() ?? 0.7,
      shadowOpacity: (json['shadowOpacity'] as num?)?.toDouble() ?? 0.78,
      width: (json['width'] as num?)?.toDouble() ?? 320,
      height: (json['height'] as num?)?.toDouble() ?? 92,
      isLocked: json['isLocked'] as bool? ?? false,
      singleLine: json['singleLine'] as bool? ?? true,
      fontFamily: json['fontFamily'] as String?,
      nativeFontFile: json['nativeFontFile'] as String?,
      positionY: (json['positionY'] as num?)?.toDouble() ?? 160,
    );
  }
}

@immutable
class FloatingLyricsPayload {
  final String text;
  final String? translation;
  final double progress;

  /// The upcoming lyric line, drawn under [text] so the overlay shows two
  /// lines at once. Empty when [text] is the last visible line.
  final String nextText;

  /// Stable identity for the active lyric line, including its media session.
  /// Older callers can omit it and retain text-change behavior.
  final String? lineKey;
  final String? sessionKey;
  final bool? motionEnabled;

  /// Continuous progress (0..1) of the already-sung part of [text]. The native
  /// overlay paints a left-to-right gradient at this position, so the sweep is
  /// smooth instead of jumping one character at a time.
  final double highlightProgress;

  /// Smoothed progress-per-millisecond, used by the native overlay to keep
  /// sweeping between two anchors. Zero while paused or during a vocal gap.
  final double highlightRate;

  final List<double>? highlightTimeline;

  /// Whether the player is currently playing, used by the overlay's
  /// play/pause button glyph.
  final bool isPlaying;

  /// Whether a song is loaded, used to hide the transport buttons when the
  /// overlay has nothing to control.
  final bool hasSong;

  const FloatingLyricsPayload({
    required this.text,
    this.translation,
    this.progress = 0,
    this.nextText = '',
    this.lineKey,
    this.sessionKey,
    this.motionEnabled,
    this.highlightProgress = 0,
    this.highlightRate = 0,
    this.highlightTimeline,
    this.isPlaying = false,
    this.hasSong = false,
  });

  FloatingLyricsPayload copyWith({
    String? text,
    String? translation,
    double? progress,
    String? nextText,
    String? lineKey,
    String? sessionKey,
    bool? motionEnabled,
    double? highlightProgress,
    double? highlightRate,
    List<double>? highlightTimeline,
    bool? isPlaying,
    bool? hasSong,
  }) {
    return FloatingLyricsPayload(
      text: text ?? this.text,
      translation: translation ?? this.translation,
      progress: progress ?? this.progress,
      nextText: nextText ?? this.nextText,
      lineKey: lineKey ?? this.lineKey,
      sessionKey: sessionKey ?? this.sessionKey,
      motionEnabled: motionEnabled ?? this.motionEnabled,
      highlightProgress: highlightProgress ?? this.highlightProgress,
      highlightRate: highlightRate ?? this.highlightRate,
      highlightTimeline: highlightTimeline ?? this.highlightTimeline,
      isPlaying: isPlaying ?? this.isPlaying,
      hasSong: hasSong ?? this.hasSong,
    );
  }

  Map<String, Object?> toJson(FloatingLyricsSettings settings) {
    return {
      ...settings.toJson(),
      'text': text,
      'translation': translation,
      'progress': progress.clamp(0, 1),
      'nextText': nextText,
      if (lineKey != null) 'lineKey': lineKey,
      if (sessionKey != null) 'sessionKey': sessionKey,
      if (motionEnabled != null) 'motionEnabled': motionEnabled,
      'highlightProgress': highlightProgress.clamp(0.0, 1.0),
      'highlightRate': highlightRate < 0 ? 0.0 : highlightRate,
      if (highlightTimeline != null) 'highlightTimeline': highlightTimeline,
      'isPlaying': isPlaying,
      'hasSong': hasSong,
    };
  }
}
