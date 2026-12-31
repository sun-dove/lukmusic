part of 'ik_mobile_playback.dart';

class _MobileVinylBody extends StatelessWidget {
  const _MobileVinylBody({
    required this.bounds,
    required this.artwork,
    this.artworkAspectRatio = 1 / 1.2,
    required this.metadata,
    required this.lyrics,
    required this.position,
    this.trackDuration = Duration.zero,
    this.estimatedWordPreview = false,
    this.renderMode,
    this.activeIndex,
    this.playbackClock,
    this.playbackSongKey,
    this.playbackSessionKey,
    this.lyricsOffset = Duration.zero,
    this.playing = false,
    this.speed = 1,
    this.lyricStyle = const IkPlayerLyricsStyle(),
    required this.showTranslation,
    required this.onLyrics,
    required this.onRetry,
    required this.likeIssue,
    required this.playbackNotice,
    required this.onDetails,
  });

  final BoxConstraints bounds;
  final Widget Function(double diameter) artwork;
  final double artworkAspectRatio;
  final Widget metadata;
  final AsyncValue<LyricsDocument?> lyrics;
  final Duration position;
  final Duration trackDuration;
  final bool estimatedWordPreview;
  final IkLyricsRenderMode? renderMode;
  final int? activeIndex;
  final IkPlaybackClockSource? playbackClock;
  final String? playbackSongKey;
  final Object? playbackSessionKey;
  final Duration lyricsOffset;
  final bool playing;
  final double speed;
  final IkPlayerLyricsStyle lyricStyle;
  final bool showTranslation;
  final VoidCallback onLyrics, onRetry, onDetails;
  final String? likeIssue, playbackNotice;

  @override
  Widget build(BuildContext context) {
    final height = bounds.maxHeight;
    final width = bounds.maxWidth;
    final refined = IkMobileScope.of(context)?.refinedPages == true;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final textRoom = height / textScale;
    final landscape = width >= 480 && width > height;
    final count = textRoom >= 645
        ? 5
        : textRoom >= 405
        ? 3
        : 1;
    final availableForArt = (height - textScale * 57 - 116) / 1.2;
    final diameter = refined
        ? landscape
              ? math.min(width * .30, (height * .69).clamp(68.0, 176.0))
              : math.min(width * .66, availableForArt.clamp(82.0, 268.0))
        : landscape
        ? math.min(
            width * .34,
            (height / (refined ? 1.55 : 1.2)).clamp(
              refined ? 76.0 : 96.0,
              refined ? 180.0 : 240.0,
            ),
          )
        : math.min(
            width * (refined ? .64 : .79),
            (textRoom * (count == 1 ? .43 : .56)).clamp(
              104.0,
              refined ? 260.0 : 360.0,
            ),
          );
    Widget preview(int visibleLines) => _VinylLyricsPreview(
      lyrics: lyrics,
      position: position,
      trackDuration: trackDuration,
      estimatedWordPreview: estimatedWordPreview,
      renderMode: renderMode,
      activeIndex: activeIndex,
      playbackClock: playbackClock,
      playbackSongKey: playbackSongKey,
      playbackSessionKey: playbackSessionKey,
      lyricsOffset: lyricsOffset,
      playing: playing,
      speed: speed,
      lyricStyle: lyricStyle,
      count: visibleLines,
      showTranslation: showTranslation,
      onOpen: onLyrics,
      onRetry: onRetry,
    );
    final notice = playbackNotice == null
        ? null
        : Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('ik-mobile-player-details'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: onDetails,
              icon: const Icon(Icons.info_outline_rounded),
              label: Text(playbackNotice!),
            ),
          );
    if (refined) {
      final artWidth = landscape
          ? math
                .min(width * .34, (height - 24) * artworkAspectRatio)
                .clamp(76.0, 252.0)
          : math
                .min(
                  width * .78,
                  math.max(76, height - textScale * 96 - 96) *
                      artworkAspectRatio,
                )
                .clamp(76.0, 310.0);
      final cover = Semantics(
        button: true,
        label: IkMobilePlaybackStrings.showLyrics,
        child: GestureDetector(
          key: const ValueKey('ik-mobile-player-artwork-lyrics'),
          behavior: HitTestBehavior.opaque,
          onTap: onLyrics,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: artwork(artWidth),
          ),
        ),
      );
      final details = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          metadata,
          if (likeIssue != null) Text(likeIssue!),
          const SizedBox(height: 12),
          preview(1),
          ?notice,
        ],
      );
      return SingleChildScrollView(
        key: const ValueKey('ik-mobile-vinyl-body'),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: math.max(0, height - 20)),
          child: landscape
              ? Row(
                  children: [
                    cover,
                    const SizedBox(width: 20),
                    Expanded(child: details),
                  ],
                )
              : IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: Center(child: cover)),
                      const SizedBox(height: 12),
                      details,
                    ],
                  ),
                ),
        ),
      );
    }
    final info = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        metadata,
        if (likeIssue != null) Text(likeIssue!),
        if (refined) const SizedBox(height: 6) else const SizedBox(height: 8),
        preview(refined ? 1 : count),
        ?notice,
      ],
    );
    return SingleChildScrollView(
      key: const ValueKey('ik-mobile-vinyl-body'),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: math.max(0, height - 12)),
        child: landscape
            ? Row(
                children: [
                  artwork(diameter),
                  const SizedBox(width: 24),
                  Expanded(child: info),
                ],
              )
            : Column(
                mainAxisAlignment: refined
                    ? MainAxisAlignment.spaceAround
                    : MainAxisAlignment.spaceEvenly,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: artwork(diameter)),
                  Padding(padding: const EdgeInsets.only(top: 10), child: info),
                ],
              ),
      ),
    );
  }
}

class _VinylLyricsPreview extends StatelessWidget {
  const _VinylLyricsPreview({
    required this.lyrics,
    required this.position,
    this.trackDuration = Duration.zero,
    this.estimatedWordPreview = false,
    this.renderMode,
    this.activeIndex,
    this.playbackClock,
    this.playbackSongKey,
    this.playbackSessionKey,
    this.lyricsOffset = Duration.zero,
    this.playing = false,
    this.speed = 1,
    this.lyricStyle = const IkPlayerLyricsStyle(),
    required this.count,
    required this.showTranslation,
    required this.onOpen,
    required this.onRetry,
  });

  final AsyncValue<LyricsDocument?> lyrics;
  final Duration position;
  final Duration trackDuration;
  final bool estimatedWordPreview;
  final IkLyricsRenderMode? renderMode;
  final int? activeIndex;
  final IkPlaybackClockSource? playbackClock;
  final String? playbackSongKey;
  final Object? playbackSessionKey;
  final Duration lyricsOffset;
  final bool playing;
  final double speed;
  final IkPlayerLyricsStyle lyricStyle;
  final int count;
  final bool showTranslation;
  final VoidCallback onOpen, onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final artworkAccent = IkArtworkBackdrop.accentColor(context);
    final refined = IkMobileScope.of(context)?.refinedPages == true;
    final document = lyrics.asData?.value;
    final lines = document?.lines ?? const <LyricsLine>[];
    final timed = document != null && document.format != LyricsFormat.unknown;
    final active =
        activeIndex ??
        (timed ? lines.lastIndexWhere((l) => l.timestamp <= position) : -1);
    final length = math.min(count, lines.length);
    final start = (active - length ~/ 2).clamp(0, lines.length - length);
    final subtitle = lyrics.hasError
        ? VideoStrings.lyricsRetry
        : lyrics.isLoading
        ? VideoStrings.loadingLyrics
        : VideoStrings.noLyrics;
    if (refined) {
      final index = timed ? active : 0;
      final hasLine =
          !lyrics.hasError &&
          !lyrics.isLoading &&
          index >= 0 &&
          index < lines.length;
      final label = hasLine
          ? lines[index].text
          : timed && active < 0 && lines.isNotEmpty
          ? IkMobilePlaybackStrings.showLyrics
          : subtitle;
      return Semantics(
        button: true,
        hint: IkMobilePlaybackStrings.showLyrics,
        child: InkWell(
          key: const ValueKey('ik-mobile-player-show-lyrics'),
          onTap: onOpen,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                Icon(
                  Icons.lyrics_outlined,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _window(
                    context,
                    document,
                    hasLine && timed
                        ? IkTimedLyricText(
                            key: ValueKey('ik-mobile-vinyl-line-$index'),
                            line: lines[index],
                            position: position,
                            nextTimestamp: index + 1 < lines.length
                                ? lines[index + 1].timestamp
                                : null,
                            playing: playing,
                            speed: speed,
                            playbackClock: playbackClock,
                            playbackSongKey: playbackSongKey,
                            sessionKey: playbackSessionKey,
                            lyricsOffset: lyricsOffset,
                            estimateUntimedWords: estimatedWordPreview,
                            wordPreview: ikWordLyricsPreview,
                            renderMode: renderMode,
                            trackDuration: trackDuration,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.start,
                            style: TextStyle(
                              fontSize: 16,
                              fontFamily: lyricStyle.fontFamily,
                              height: 1.35,
                            ),
                            sungColor:
                                lyricStyle.currentLineColor ??
                                artworkAccent ??
                                VideoTheme.textAccent(context),
                            pendingColor:
                                lyricStyle.otherLineColor ??
                                colors.onSurfaceVariant,
                          )
                        : Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontFamily: lyricStyle.fontFamily,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                  ),
                ),
                if (lyrics.hasError)
                  _icon(
                    key: const ValueKey('ik-mobile-vinyl-lyrics-retry'),
                    label: IkMobilePlaybackStrings.retryLyrics,
                    icon: Icons.refresh_rounded,
                    onPressed: onRetry,
                  )
                else
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: colors.onSurfaceVariant,
                  ),
              ],
            ),
          ),
        ),
      );
    }
    return InkWell(
      key: const ValueKey('ik-mobile-player-show-lyrics'),
      onTap: onOpen,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Icon(
                    Icons.lyrics_outlined,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      IkMobilePlaybackStrings.showLyrics,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: refined ? FontWeight.w600 : null,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
            if (lyrics.hasError || lyrics.isLoading || lines.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  subtitle,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              )
            else
              _window(
                context,
                document,
                Column(
                  key: ValueKey((active, playbackSessionKey)),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = start; i < start + length; i++) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text(
                          lines[i].text,
                          key: ValueKey('ik-mobile-vinyl-line-$i'),
                          style: TextStyle(
                            color: i == active
                                ? (refined
                                      ? artworkAccent ??
                                            VideoTheme.textAccent(context)
                                      : colors.onSurface)
                                : colors.onSurfaceVariant,
                            fontWeight: i == active
                                ? (refined ? FontWeight.w500 : FontWeight.w700)
                                : FontWeight.w400,
                            fontSize: refined
                                ? 16
                                : i == active
                                ? 18
                                : 15,
                            height: 1.35,
                          ),
                        ),
                      ),
                      if (i == active &&
                          showTranslation &&
                          lines[i].hasTranslation)
                        Text(
                          lines[i].translation!,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.3,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            if (lyrics.hasError)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const ValueKey('ik-mobile-vinyl-lyrics-retry'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: onRetry,
                  child: const Text(IkMobilePlaybackStrings.retryLyrics),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static Widget _window(
    BuildContext context,
    LyricsDocument? document,
    Widget lines,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return lines;
    return ClipRect(
      child: AnimatedSwitcher(
        key: ObjectKey(document),
        duration: const Duration(milliseconds: 200),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: _slide,
        child: lines,
      ),
    );
  }

  static Widget _slide(Widget lines, Animation<double> animation) =>
      AnimatedBuilder(
        animation: animation,
        child: FadeTransition(opacity: animation, child: lines),
        builder: (context, child) {
          final outgoing = animation.status == AnimationStatus.reverse;
          final amount = (1 - animation.value) * (outgoing ? -.2 : .2);
          return FractionalTranslation(
            translation: Offset(0, amount),
            child: child,
          );
        },
      );
}

class _MobileVinylArtwork extends StatelessWidget {
  const _MobileVinylArtwork({
    required this.diameter,
    required this.cover,
    required this.rotation,
    required this.lowered,
    required this.animateArm,
  });

  final double diameter;
  final ImageProvider? cover;
  final Animation<double> rotation;
  final bool lowered, animateArm;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.brightnessOf(context) == Brightness.dark;
    final accent = IkArtworkBackdrop.accentColor(context);
    final base = dark ? const Color(0xff31353d) : const Color(0xff848e99);
    final vinyl = accent == null
        ? base
        : Color.lerp(base, accent, dark ? .28 : .6)!;
    return ExcludeSemantics(
      key: const ValueKey('ik-mobile-player-cover'),
      child: SizedBox(
        width: diameter,
        height: diameter * 1.2,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                width: diameter,
                height: diameter,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: vinyl.withValues(alpha: .22),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: RotationTransition(
                  key: const ValueKey('ik-mobile-vinyl-record'),
                  turns: rotation,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _TopViewRecord(vinyl),
                      child: Center(
                        child: VideoCover(
                          key: const ValueKey('ik-mobile-vinyl-cover'),
                          image: cover,
                          size: diameter * .635,
                          radius: diameter,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: AnimatedRotation(
                key: const ValueKey('ik-mobile-vinyl-arm'),
                turns: lowered ? 0 : -.09,
                alignment: const Alignment(-.04, -.94),
                duration: animateArm
                    ? const Duration(milliseconds: 280)
                    : Duration.zero,
                curve: Curves.easeOutCubic,
                child: const CustomPaint(painter: _TopViewTonearm()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopViewRecord extends CustomPainter {
  const _TopViewRecord(this.vinyl);

  final Color vinyl;

  @override
  void paint(Canvas canvas, Size size) {
    final d = size.shortestSide;
    canvas.save();
    canvas.scale(d / 264);
    const center = Offset(132, 132);
    const rim = Rect.fromLTWH(0, 0, 264, 264);
    final satin = Color.lerp(vinyl, Colors.white, .16)!;
    final light = Color.lerp(vinyl, Colors.white, .41)!;
    final finish = SweepGradient(
      transform: const GradientRotation(-.75),
      colors: [vinyl, satin, light, satin, vinyl, satin, light, satin, vinyl],
      stops: const [0, .15, .24, .33, .50, .65, .74, .83, 1],
    );
    const edge = RadialGradient(
      colors: [
        Color(0x30151b26),
        Color(0x00151b26),
        Color(0x00ffffff),
        Color(0x36ffffff),
      ],
      stops: [.63, .72, .93, 1],
    );
    canvas.drawCircle(center, 132, Paint()..shader = finish.createShader(rim));
    canvas.drawCircle(center, 132, Paint()..shader = edge.createShader(rim));
    for (var r = 86.0; r < 130; r += 2.1) {
      canvas.drawCircle(center, r, _stroke(0x2bffffff, .55));
    }
    for (final radius in [85.0, 98.0, 115.0, 129.0]) {
      canvas.drawCircle(center, radius, _stroke(0x26151b26, .8));
    }
    canvas.drawCircle(center, 131.5, _stroke(0x55ffffff, 1));
    canvas.drawArc(rim.deflate(1), -2.8, 1.5, false, _stroke(0x99ffffff, 1.5));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TopViewRecord oldDelegate) => oldDelegate.vinyl != vinyl;
}

class _TopViewTonearm extends CustomPainter {
  const _TopViewTonearm();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 264, size.height / 317);
    const pivot = Offset(126.72, 9.51);
    final arm = Path()
      ..moveTo(pivot.dx, pivot.dy)
      ..cubicTo(130, 37, 136, 65, 146, 85)
      ..quadraticBezierTo(148, 90, 153, 94)
      ..lineTo(194, 130);
    canvas.drawPath(
      arm.shift(const Offset(1.5, 2)),
      _stroke(0x66070f0b, 6)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.4),
    );
    canvas.drawPath(arm, _stroke(0xff78837e, 5));
    canvas.drawPath(
      arm.shift(const Offset(-.5, -.5)),
      _stroke(0xffd9e0da, 3.9),
    );
    canvas.drawPath(
      arm.shift(const Offset(-1.2, -.4)),
      _stroke(0xfffffff8, 1.35),
    );
    canvas.drawCircle(pivot, 7.6, _solid(0xff5b6962));
    canvas.drawCircle(
      pivot,
      6.2,
      _gradient(pivot - const Offset(4, 4), pivot + const Offset(4, 4), const [
        Color(0xfffffff9),
        Color(0xffc8d0c9),
        Color(0xff8f9c93),
      ]),
    );
    canvas.drawCircle(pivot, 2, _solid(0xff7b8980));
    canvas.translate(186, 123);
    canvas.rotate(.72);
    canvas.drawLine(
      const Offset(10, 3),
      const Offset(14, 6),
      _stroke(0xff535d56, 1.5),
    );
    final head = RRect.fromLTRBR(-1, -4.4, 14, 4.4, const Radius.circular(2));
    canvas.drawRRect(
      head,
      _gradient(const Offset(0, -4), const Offset(9, 4), const [
        Color(0xfffefef9),
        Color(0xffbdc7c0),
        Color(0xffe4e6de),
      ]),
    );
    canvas.drawLine(
      const Offset(10, -2.5),
      const Offset(10, 2.5),
      _stroke(0xff89978c, .9),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TopViewTonearm oldDelegate) => false;
}
