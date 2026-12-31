import 'package:flutter/material.dart';

import 'ik_glass.dart';
import '../../l10n/ik_workspace_strings.dart';
import 'mobile/ik_mobile_scope.dart';

class IkSelect<T> extends StatefulWidget {
  const IkSelect({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.enabled = true,
    this.alignToDesign = false,
    this.dismissOnSystemBack = false,
    this.consumeOutsideTap = false,
  });
  final String label;
  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;
  final bool enabled;
  final bool alignToDesign;
  final bool dismissOnSystemBack;
  final bool consumeOutsideTap;
  @override
  State<IkSelect<T>> createState() => _IkSelectState<T>();
}

class _IkSelectState<T> extends State<IkSelect<T>> {
  final _focus = FocusNode();
  late final _backMenuController = MenuController();

  void _refreshMenuBack() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final refined =
        IkMobileScope.of(context)?.refinedPages == true &&
        context.findAncestorWidgetOfExactType<IkSettingRow>() != null;
    final backMenu = widget.dismissOnSystemBack || refined
        ? _backMenuController
        : null;
    final menu = MenuAnchor(
      controller: backMenu,
      consumeOutsideTap: widget.consumeOutsideTap,
      onOpen: backMenu == null ? null : _refreshMenuBack,
      onClose: backMenu == null ? null : _refreshMenuBack,
      childFocusNode: _focus,
      style: const MenuStyle(
        elevation: WidgetStatePropertyAll(0),
        backgroundColor: WidgetStatePropertyAll(Colors.transparent),
        surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        padding: WidgetStatePropertyAll(EdgeInsets.zero),
      ),
      menuChildren: [
        IkGlassSurface(
          padding: const EdgeInsets.all(6),
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in widget.items.entries)
                  MenuItemButton(
                    onPressed: () {
                      widget.onChanged(item.key);
                      _focus.requestFocus();
                    },
                    trailingIcon: item.key == widget.value
                        ? Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: theme.colorScheme.primary,
                          )
                        : const SizedBox(width: 18),
                    style: ButtonStyle(
                      minimumSize: WidgetStatePropertyAll(
                        Size(180, refined ? 48 : 42),
                      ),
                      backgroundColor: item.key == widget.value
                          ? WidgetStatePropertyAll(
                              theme.colorScheme.primary.withValues(alpha: .09),
                            )
                          : null,
                      foregroundColor: item.key == widget.value
                          ? WidgetStatePropertyAll(theme.colorScheme.primary)
                          : null,
                      shape: WidgetStatePropertyAll(
                        RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(7),
                        ),
                      ),
                    ),
                    child: Text(
                      item.value,
                      style: widget.alignToDesign
                          ? theme.textTheme.labelLarge?.copyWith(
                              fontSize: 13,
                              inherit: true,
                            )
                          : const TextStyle(fontSize: 13),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
      builder: (context, controller, _) => Semantics(
        label: widget.label,
        child: OutlinedButton(
          focusNode: _focus,
          onPressed: !widget.enabled
              ? null
              : () =>
                    controller.isOpen ? controller.close() : controller.open(),
          style: OutlinedButton.styleFrom(
            minimumSize: refined ? const Size(64, 36) : const Size(140, 40),
            maximumSize: const Size(280, double.infinity),
            padding: EdgeInsets.symmetric(
              horizontal: 12,
              vertical: refined ? 6 : 10,
            ),
            foregroundColor: theme.colorScheme.onSurface,
            side: BorderSide(
              color: controller.isOpen
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outlineVariant,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: widget.alignToDesign
                ? theme.textTheme.labelLarge?.copyWith(
                    fontSize: 13,
                    inherit: true,
                  )
                : const TextStyle(fontSize: 13),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  widget.items[widget.value] ?? widget.value.toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              SizedBox(width: refined ? 8 : 16),
              Icon(
                controller.isOpen
                    ? Icons.keyboard_arrow_up
                    : Icons.keyboard_arrow_down,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
    if (backMenu == null) return menu;
    return PopScope<Object?>(
      canPop: !backMenu.isOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && backMenu.isOpen) backMenu.close();
      },
      child: menu,
    );
  }
}

class IkSettingRow extends StatelessWidget {
  const IkSettingRow({
    super.key,
    required this.title,
    required this.control,
    this.description,
    this.status,
    this.alignToDesign = false,
  }) : _mobile = false,
       _fullWidthControl = false,
       _trailingValue = null,
       _leading = null;

  const IkSettingRow.mobile({
    super.key,
    required this.title,
    required this.control,
    this.description,
    this.status,
    this._fullWidthControl = false,
    this._trailingValue,
    this._leading,
  }) : _mobile = true,
       alignToDesign = false;

  final String title;
  final String? description, status;
  final Widget control;
  final bool alignToDesign;
  final bool _mobile, _fullWidthControl;
  final String? _trailingValue;
  final Widget? _leading;

  Widget _mobileLayout(
    BuildContext context,
    double width,
    Widget titleText,
    List<Widget> details,
  ) {
    const horizontalPadding = 12.0;
    final available = width - horizontalPadding * 2;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final leading = _leading;
    if (IkMobileScope.of(context)?.refinedPages == true) {
      final value = _trailingValue;
      if (value != null ||
          (leading == null &&
              !_fullWidthControl &&
              (control is Switch ||
                  control is IkToggle ||
                  control is IkSelect))) {
        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: 3,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                overflowAlignment: OverflowBarAlignment.start,
                spacing: 8,
                children: [
                  titleText,
                  if (value == null)
                    control
                  else
                    Text(value, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
              if (value != null) control,
              ...details,
            ],
          ),
        );
      }
      final label = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [titleText, ...details],
      );
      final heading = leading == null
          ? label
          : Row(
              children: [
                leading,
                const SizedBox(width: 8),
                Expanded(child: label),
              ],
            );
      final inline =
          !_fullWidthControl &&
          (control is Switch ||
              control is IkToggle ||
              available >= 220 * scale);
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: horizontalPadding,
          vertical: 3,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: inline
              ? Row(
                  children: [
                    Expanded(child: heading),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: available * .53),
                      child: control,
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [heading, control],
                ),
        ),
      );
    }
    final inline =
        !_fullWidthControl &&
        (control is Switch || control is IkToggle || available >= 250 * scale);
    final heading = leading == null
        ? titleText
        : Row(
            children: [
              leading,
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [titleText, ...details],
                ),
              ),
            ],
          );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: horizontalPadding,
        vertical: 6,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (inline)
            Row(
              children: [
                Expanded(child: heading),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: available * .58),
                  child: control,
                ),
              ],
            )
          else
            heading,
          if (leading == null) ...details,
          if (!inline) ...[const SizedBox(height: 2), control],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final compact =
          size.maxWidth < (alignToDesign ? 460 : 560) ||
          MediaQuery.textScalerOf(context).scale(14) > 19;
      final titleText = Text(
        title,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      );
      final details = <Widget>[
        if (description != null)
          Padding(
            padding: EdgeInsets.only(top: _mobile ? 2 : 5),
            child: Text(
              description!,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (status != null)
          Padding(
            padding: EdgeInsets.only(top: _mobile ? 2 : 5),
            child: Text(
              status!,
              style: TextStyle(
                fontSize: 12,
                color: status == IkWorkspaceStrings.failed
                    ? Theme.of(context).colorScheme.error
                    : Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
      ];
      if (_mobile) {
        return _mobileLayout(context, size.maxWidth, titleText, details);
      }
      final label = Column(
        mainAxisSize: alignToDesign ? MainAxisSize.min : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [titleText, ...details],
      );
      return Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 20,
          vertical: alignToDesign ? 15 : 17,
        ),
        child: compact
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label,
                  const SizedBox(height: 12),
                  Align(alignment: Alignment.centerRight, child: control),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: label),
                  const SizedBox(width: 22),
                  if (alignToDesign)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: (size.maxWidth - 40) * .52,
                      ),
                      child: control,
                    )
                  else
                    control,
                ],
              ),
      );
    },
  );
}

class IkSettingCard extends StatelessWidget {
  const IkSettingCard({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      bottom: IkMobileScope.of(context)?.refinedPages == true ? 8 : 18,
    ),
    child: IkGlassSurface(
      blur: false,
      noise: false,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 16),
            children[i],
          ],
        ],
      ),
    ),
  );
}

class IkToggle extends StatefulWidget {
  const IkToggle({
    super.key,
    this.switchKey,
    required this.value,
    required this.onChanged,
  });
  final Key? switchKey;
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  State<IkToggle> createState() => _IkToggleState();
}

class _IkToggleState extends State<IkToggle> {
  bool _pressed = false;
  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final reduce = ikReduceEffects(context);
    final duration = reduce ? Duration.zero : AppMotion.pressScale;
    final colors = Theme.of(context).colorScheme;
    // Switch owns focus, keyboard, drag, accessibility and the full hit area.
    // Only the elastic thumb is drawn over its track.
    return Listener(
      onPointerDown: enabled ? (_) => setState(() => _pressed = true) : null,
      onPointerUp: (_) => setState(() => _pressed = false),
      onPointerCancel: (_) => setState(() => _pressed = false),
      child: Opacity(
        opacity: enabled ? 1 : .5,
        child: SizedBox(
          width: 51,
          height: 48,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: Switch(
                  key: widget.switchKey,
                  value: widget.value,
                  onChanged: widget.onChanged,
                  trackOutlineColor: const WidgetStatePropertyAll(
                    Colors.transparent,
                  ),
                  activeTrackColor: const Color(0xff34c759),
                  inactiveTrackColor: colors.onSurface.withValues(alpha: .24),
                  thumbColor: const WidgetStatePropertyAll(Colors.transparent),
                ),
              ),
              IgnorePointer(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: AnimatedAlign(
                    alignment: widget.value
                        ? AlignmentDirectional.centerEnd
                        : AlignmentDirectional.centerStart,
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    child: AnimatedContainer(
                      duration: duration,
                      width: _pressed && !reduce ? 33 : 27,
                      height: 27,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(99),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black26,
                            blurRadius: 4,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
