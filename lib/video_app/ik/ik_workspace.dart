import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/ik_strings.dart';
import '../../l10n/ik_workspace_strings.dart';
import '../../l10n/video_strings.dart';
import 'ik_theme.dart';
import 'ik_version.dart';
import 'ik_glass.dart';

class IkDesktopWorkspace extends StatelessWidget {
  const IkDesktopWorkspace({
    super.key,
    required this.index,
    required this.onSelect,
    required this.pages,
    required this.playbackBar,
    required this.onAccount,
    this.alignToDesign = false,
    this.mobileKeyboardLayout = false,
    this.onSearch,
    this.routeBody,
    this.showRouteBody = false,
    this.fullPage = false,
    this.suspendHiddenPlaybackBar = false,
    this.onToggleTheme,
    this.onBack,
    this.sourceCount = 0,
    this.quality,
    this.query = '',
    this.songPageMaxWidth,
    this.routeContentMaxWidth,
  });
  final int index;
  final ValueChanged<int> onSelect;
  final List<Widget> pages;
  final Widget playbackBar;
  final VoidCallback onAccount;
  final bool alignToDesign;
  final bool mobileKeyboardLayout;
  final ValueChanged<String>? onSearch;
  final Widget? routeBody;
  final bool showRouteBody;
  final bool fullPage;
  final bool suspendHiddenPlaybackBar;
  final VoidCallback? onToggleTheme, onBack;
  final int sourceCount;
  final Widget? quality;
  final String query;
  final double? songPageMaxWidth, routeContentMaxWidth;
  static const labels = [
    IkWorkspaceStrings.discovery,
    VideoStrings.search,
    IkWorkspaceStrings.library,
    IkStrings.history,
    IkWorkspaceStrings.settings,
  ];
  static const icons = [
    Icons.home_outlined,
    Icons.search_rounded,
    Icons.library_music_outlined,
    Icons.history_rounded,
    Icons.settings_outlined,
  ];

  List<Widget> _pageChildren() => alignToDesign
      ? [
          for (final page in pages.indexed)
            Overlay.wrap(
              key: ValueKey('ik-workspace-page-overlay-${page.$1}'),
              clipBehavior: Clip.none,
              child: _constrainContent(
                page.$2,
                page.$1 >= 1 && page.$1 <= 3 ? songPageMaxWidth : null,
              ),
            ),
        ]
      : pages;

  Widget _constrainContent(Widget child, double? maxWidth) =>
      songPageMaxWidth == null && routeContentMaxWidth == null
      ? child
      : Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth ?? double.infinity),
            child: SizedBox.expand(child: child),
          ),
        );

  Widget _content() {
    final primary = IndexedStack(index: index, children: _pageChildren());
    if (routeBody == null) return primary;
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: showRouteBody,
          child: TickerMode(enabled: !showRouteBody, child: primary),
        ),
        Offstage(
          offstage: !showRouteBody,
          // Navigator仍需完成退场动画，才能销毁页面并注销草稿保护。
          child: _constrainContent(routeBody!, routeContentMaxWidth),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) =>
      _WorkspaceFrame(workspace: this, child: _content());
}

class _WorkspaceFrame extends StatefulWidget {
  const _WorkspaceFrame({required this.workspace, required this.child});
  final IkDesktopWorkspace workspace;
  final Widget child;
  @override
  State<_WorkspaceFrame> createState() => _WorkspaceFrameState();
}

class _WorkspaceFrameState extends State<_WorkspaceFrame> {
  IkDesktopWorkspace get page => widget.workspace;
  final _history = <int>[];
  int _cursor = 0;
  int? _destination;
  bool _collapsed = false;
  final _focus = FocusNode();
  late final _query = TextEditingController(text: page.query);

  @override
  void initState() {
    super.initState();
    _history.add(page.index);
  }

  @override
  void didUpdateWidget(_WorkspaceFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.workspace;
    if (previous.index != page.index) {
      final target = _destination;
      if (target != null && _history[target] == page.index) {
        _cursor = target;
      } else {
        _history.removeRange(_cursor + 1, _history.length);
        _history.add(page.index);
        _cursor++;
      }
      _destination = null;
    }
    if (previous.query != page.query && _query.text != page.query) {
      _query.value = TextEditingValue(
        text: page.query,
        selection: TextSelection.collapsed(offset: page.query.length),
      );
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _query.dispose();
    super.dispose();
  }

  void _go(int target) {
    _destination = target;
    page.onSelect(_history[target]);
  }

  Widget _themeButton(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      onPressed: page.onToggleTheme,
      tooltip: dark ? '切换到浅色' : '切换到深色',
      icon: Icon(
        dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
        size: 19,
      ),
    );
  }

  Widget _sidebar(BuildContext context, bool compact, bool narrow) {
    final scheme = Theme.of(context).colorScheme;
    final glass = IkGlassTheme.of(context);
    final duration = ikReduceEffects(context)
        ? Duration.zero
        : const Duration(milliseconds: 460);
    final count = page.sourceCount;
    final status = '$count 个已启用音源';
    final toggle = IconButton(
      key: const ValueKey('ik-workspace-collapse'),
      tooltip: compact ? '展开侧边栏' : '折叠侧边栏',
      onPressed: () => setState(() => _collapsed = !_collapsed),
      icon: Icon(
        compact
            ? Icons.keyboard_double_arrow_right_rounded
            : Icons.keyboard_double_arrow_left_rounded,
        size: 19,
      ),
    );
    final logo = Image.asset(
      IkTheme.icon,
      width: 32,
      height: 32,
      semanticLabel: IkVersion.name,
    );
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: SizedBox(
        width: compact ? 72 : 228,
        child: IkGlassSurface(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
          child: CustomScrollView(
            primary: false,
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Column(
                  children: [
                    if (compact) ...[
                      logo,
                      if (!narrow) toggle,
                    ] else
                      Row(
                        children: [
                          const SizedBox(width: 6),
                          logo,
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              IkVersion.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -.5,
                              ),
                            ),
                          ),
                          toggle,
                        ],
                      ),
                    const SizedBox(height: 24),
                    Stack(
                      children: [
                        AnimatedPositioned(
                          left: 0,
                          right: 0,
                          top: page.index * 52.0 + 3,
                          height: 46,
                          duration: duration,
                          curve: const IkSpringCurve(AppMotion.pillSlideSpring),
                          child: IkGlassCapsule(
                            blur: false,
                            noise: false,
                            color: scheme.primary.withValues(alpha: .14),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                margin: const EdgeInsets.only(left: 3),
                                width: 3,
                                height: 18,
                                decoration: BoxDecoration(
                                  color: scheme.primary,
                                  borderRadius: BorderRadius.circular(3),
                                  boxShadow: [
                                    BoxShadow(
                                      color: scheme.primary.withValues(
                                        alpha: .5,
                                      ),
                                      blurRadius: 7,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Column(
                          children: [
                            for (
                              var i = 0;
                              i < IkDesktopWorkspace.labels.length;
                              i++
                            )
                              SizedBox(
                                height: 52,
                                child: Semantics(
                                  selected: i == page.index,
                                  button: true,
                                  child: Tooltip(
                                    message: IkDesktopWorkspace.labels[i],
                                    preferBelow: false,
                                    decoration: BoxDecoration(
                                      color: glass.thickGlass,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: glass.specularEdge,
                                      ),
                                    ),
                                    textStyle: TextStyle(
                                      color: scheme.onSurface,
                                    ),
                                    child: InkWell(
                                      key: ValueKey('ik-workspace-nav-$i'),
                                      borderRadius: BorderRadius.circular(24),
                                      onTap: () => page.onSelect(i),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          if (!compact)
                                            const SizedBox(width: 16),
                                          Icon(
                                            IkDesktopWorkspace.icons[i],
                                            size: 21,
                                            color: i == page.index
                                                ? scheme.primary
                                                : scheme.onSurfaceVariant,
                                          ),
                                          if (!compact) ...[
                                            const SizedBox(width: 14),
                                            Expanded(
                                              child: Text(
                                                IkDesktopWorkspace.labels[i],
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: i == page.index
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                  color: i == page.index
                                                      ? scheme.primary
                                                      : scheme.onSurface,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                    const Spacer(),
                    const SizedBox(height: 20),
                    Flex(
                      direction: compact ? Axis.vertical : Axis.horizontal,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: compact ? 48 : 156,
                          child: Tooltip(
                            message: '账号与音源 · $status',
                            child: IkGlassCapsule(
                              blur: false,
                              noise: false,
                              child: InkWell(
                                key: const ValueKey('ik-workspace-account'),
                                onTap: page.onAccount,
                                child: SizedBox(
                                  height: 48,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Stack(
                                        children: [
                                          const Icon(
                                            Icons.person_outline_rounded,
                                            size: 22,
                                          ),
                                          Positioned(
                                            right: 0,
                                            bottom: 0,
                                            child: _SourceIndicator(
                                              active: count > 0,
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (!compact) ...[
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: Text(
                                            status,
                                            style: ikFigures.copyWith(
                                              fontSize: 12,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        _themeButton(context),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toolbar(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    child: LayoutBuilder(
      builder: (context, box) {
        final roomy = box.maxWidth >= 600;
        return Row(
          children: [
            IkSpecularButton(
              tooltip: '后退',
              onPressed: page.showRouteBody
                  ? page.onBack
                  : _cursor > 0
                  ? () => _go(_cursor - 1)
                  : null,
              child: const Icon(Icons.chevron_left_rounded),
            ),
            if (box.maxWidth > 360)
              IkSpecularButton(
                tooltip: '前进',
                onPressed: !page.showRouteBody && _cursor + 1 < _history.length
                    ? () => _go(_cursor + 1)
                    : null,
                child: const Icon(Icons.chevron_right_rounded),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 500),
                  child: IkSearchCapsule(
                    fieldKey: const ValueKey('ik-workspace-search'),
                    controller: _query,
                    focusNode: _focus,
                    onSubmitted: page.onSearch!,
                    hint: IkStrings.searchHint,
                    shortcut: roomy
                        ? (Theme.of(context).platform == TargetPlatform.macOS
                              ? '⌘K'
                              : 'Ctrl+K')
                        : null,
                  ),
                ),
              ),
            ),
            if (roomy) SizedBox(width: 72, child: Center(child: page.quality)),
            if (box.maxWidth > 360) _themeButton(context),
          ],
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 1100;
    final keyboard =
        page.mobileKeyboardLayout &&
        width < 720 &&
        MediaQuery.viewInsetsOf(context).bottom > 0;
    final hidden = page.fullPage || keyboard;
    final glass = IkGlassTheme.of(context);
    final wallpaper = IkGlassTheme.wallpaper(Theme.of(context));
    void focusSearch() {
      _focus.requestFocus();
      _query.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _query.text.length,
      );
    }

    return CallbackShortcuts(
      bindings: {
        if (!hidden && page.onSearch != null) ...{
          const SingleActivator(LogicalKeyboardKey.keyK, control: true):
              focusSearch,
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
              focusSearch,
        },
      },
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        child: IkMenuBackdrop(
          child: Scaffold(
            backgroundColor: wallpaper ? Colors.transparent : glass.canvasBase,
            body: SafeArea(
              child: Padding(
                padding: EdgeInsets.all(page.fullPage ? 0 : 12),
                child: Column(
                  children: [
                    Expanded(
                      key: const ValueKey('ik-workspace-persistent-body'),
                      child: Row(
                        children: [
                          Offstage(
                            offstage: hidden,
                            child: Overlay.wrap(
                              clipBehavior: Clip.none,
                              child: _sidebar(
                                context,
                                narrow || _collapsed,
                                narrow,
                              ),
                            ),
                          ),
                          Expanded(
                            child: IkGlassSurface(
                              radius: page.fullPage ? 0 : 20,
                              blur: !page.fullPage,
                              noise: !page.fullPage,
                              color: page.fullPage
                                  ? Colors.transparent
                                  : glass.thickGlass.withValues(alpha: .54),
                              child: Column(
                                children: [
                                  if (page.alignToDesign &&
                                      page.onSearch != null)
                                    Offstage(
                                      offstage: hidden,
                                      child: _toolbar(context),
                                    ),
                                  Expanded(child: widget.child),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Visibility(
                      visible: !hidden,
                      maintainState: true,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: TickerMode(
                          enabled:
                              !(page.suspendHiddenPlaybackBar && page.fullPage),
                          child: Overlay.wrap(
                            clipBehavior: Clip.none,
                            child: page.playbackBar,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SourceIndicator extends StatefulWidget {
  const _SourceIndicator({required this.active});
  final bool active;
  @override
  State<_SourceIndicator> createState() => _SourceIndicatorState();
}

class _SourceIndicatorState extends State<_SourceIndicator>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
    lowerBound: .55,
    value: 1,
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_SourceIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _sync();
  }

  void _sync() {
    if (widget.active && !ikReduceEffects(context)) {
      _pulse.repeat(reverse: true);
    } else {
      _pulse.value = 1;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _pulse,
    child: Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: widget.active
            ? const Color(0xff30d158)
            : const Color(0xffffd60a),
      ),
    ),
  );
}
