import '../../l10n/expanded_strings.dart';

import 'dart:convert';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/source_strings.dart';
import '../../l10n/ik_local_lx_strings.dart';
import '../../l10n/ik_source_workspace_strings.dart';
import '../../l10n/ik_mobile_source_strings.dart';
import '../../l10n/windows_music_strings.dart';
import '../ik/ik_workspace_navigation.dart';
import '../lx_source/lx_source.dart';
import '../multi_source/source_checks.dart';
import '../multi_source/source_collection.dart';
import 'video_theme.dart';

class SourceManagerPage extends StatefulWidget {
  const SourceManagerPage({
    super.key,
    required this.initial,
    required this.onImport,
    required this.onInspect,
    required this.onSave,
    required this.onHttp,
    this.warning,
    this.initialChecks = const {},
    this.onChecksChanged,
    this.runtimeId = 'lx3',
    this.modernPolicyMenu = false,
    this.embedded = false,
    this.refinedLayout = false,
    this.organizedLayout = false,
    this.modernWorkspace = false,
    this.playbackQualityControl,
    this.updatePanel,
    this.localImportPanel,
    this.builtInSourceLabels = false,
    this.showReorderHandles = false,
    this.maintenanceNotice,
    this.maintenanceNoticeIsImport = false,
    this.catalogPanel,
    this.onCheckUpdates,
    this.onUpdateAll,
    this.onUpdateEntry,
    this.updateStatus,
    this.canUpdateSource,
    this.isRetainedUnavailable,
    this.keepBackgroundDraft = false,
    this.backgroundBusy = false,
    this.backgroundDirty = false,
    this.onDraftChanged,
    this.onBackgroundCheck,
    this.onBackgroundUpdateAll,
    this.onBackgroundUpdateEntry,
    this.onCancelBackground,
  }) : mobileLayout = false;

  const SourceManagerPage.mobile({
    super.key,
    required this.initial,
    required this.onImport,
    required this.onInspect,
    required this.onSave,
    required this.onHttp,
    this.warning,
    this.initialChecks = const {},
    this.onChecksChanged,
    this.runtimeId = 'lx3',
    this.modernPolicyMenu = true,
    this.embedded = false,
    this.refinedLayout = false,
    this.organizedLayout = false,
    this.modernWorkspace = false,
    this.playbackQualityControl,
    this.updatePanel,
    this.localImportPanel,
    this.builtInSourceLabels = false,
    this.showReorderHandles = false,
    this.maintenanceNotice,
    this.maintenanceNoticeIsImport = false,
    this.catalogPanel,
    this.onCheckUpdates,
    this.onUpdateAll,
    this.onUpdateEntry,
    this.updateStatus,
    this.canUpdateSource,
    this.isRetainedUnavailable,
    this.keepBackgroundDraft = false,
    this.backgroundBusy = false,
    this.backgroundDirty = false,
    this.onDraftChanged,
    this.onBackgroundCheck,
    this.onBackgroundUpdateAll,
    this.onBackgroundUpdateEntry,
    this.onCancelBackground,
  }) : mobileLayout = true;
  final SourceCollection initial;
  final Future<LxSourceConfig> Function(String, CancelToken) onImport;
  final Future<void> Function(LxSourceConfig, CancelToken) onInspect;
  final Future<void> Function(SourceCollection) onSave;
  final VoidCallback onHttp;
  final String? warning;
  final Map<String, SourceCheckRecord> initialChecks;
  final Future<void> Function(Map<String, SourceCheckRecord>)? onChecksChanged;
  final String runtimeId;
  final bool modernPolicyMenu;
  final bool embedded, refinedLayout;
  final bool organizedLayout;
  final bool modernWorkspace;
  final bool mobileLayout;
  final bool builtInSourceLabels;
  final bool showReorderHandles;
  final Widget? playbackQualityControl, updatePanel, localImportPanel;
  final String? maintenanceNotice;
  final bool maintenanceNoticeIsImport;
  final Widget? catalogPanel;
  final Future<void> Function(SourceCollection, CancelToken)? onCheckUpdates;
  final Future<SourceCollection> Function(SourceCollection, CancelToken)?
  onUpdateAll;
  final Future<LxSourceConfig> Function(SourceEntry, CancelToken)?
  onUpdateEntry;
  final String? Function(SourceEntry)? updateStatus;
  final bool Function(SourceEntry)? canUpdateSource;
  final bool Function(SourceEntry)? isRetainedUnavailable;
  final bool keepBackgroundDraft, backgroundBusy, backgroundDirty;
  final ValueChanged<SourceCollection>? onDraftChanged;
  final Future<void> Function(SourceCollection)? onBackgroundCheck,
      onBackgroundUpdateAll;
  final Future<void> Function(SourceEntry)? onBackgroundUpdateEntry;
  final VoidCallback? onCancelBackground;
  @override
  State<SourceManagerPage> createState() => _SourceManagerPageState();
}

enum _SourceAction { prefer, inspect, update, downloads, up, down, remove }

class _SourceManagerPageState extends State<SourceManagerPage> {
  late SourceCollection _value = widget.initial;
  late String _saved = jsonEncode(widget.initial.toJson());
  late SourceCollection _savedValue = widget.initial;
  late final _checks = Map<String, SourceCheckRecord>.of(widget.initialChecks);
  final _search = TextEditingController();
  final _link = TextEditingController();
  final _modernAddScroll = ScrollController();
  final _operationChanges = ValueNotifier(false);
  final _notChecked = <String>{};
  final _policyMenu = MenuController();
  final _policyFocus = FocusNode();
  final _policyOptions = [FocusNode(), FocusNode()];
  IkWorkspaceNavigation? _workspaceNavigation;
  Future<bool>? _pendingLeave;
  CancelToken? _token;
  String _platform = 'all';
  String _organizedView = 'list';
  String? _expandedSourceId;
  bool _enabledOnly = false, _busy = false, _leaving = false;
  String? _message, _runningId;
  String? _modernImportError;
  int _modernImportReveal = 0;
  bool _modernFiltersExpanded = false;
  bool get _dirty => jsonEncode(_value.toJson()) != _saved;
  bool get _operationBusy => _busy || widget.backgroundBusy;

  @override
  void setState(VoidCallback fn) {
    final before = _value;
    super.setState(fn);
    if (widget.keepBackgroundDraft && !identical(before, _value)) {
      widget.onDraftChanged?.call(_value);
    }
  }

  bool get _filtered =>
      _search.text.trim().isNotEmpty || _platform != 'all' || _enabledOnly;
  List<SourceEntry> get _visible => _value.entries
      .where(
        (entry) =>
            (!_enabledOnly || entry.config.enabled) &&
            (_platform == 'all' ||
                entry.config.sources.containsKey(_platform)) &&
            entry.config.name.toLowerCase().contains(
              _search.text.trim().toLowerCase(),
            ),
      )
      .toList();

  bool _canUpdate(SourceEntry entry) =>
      widget.canUpdateSource?.call(entry) ?? true;

  bool _canUse(SourceEntry entry) =>
      !(widget.isRetainedUnavailable?.call(entry) ?? false);

  List<SourceEntry> _orderGroup(SourceEntry entry) {
    if (widget.canUpdateSource == null) return _value.entries;
    final updatable = _canUpdate(entry);
    return _value.entries
        .where((candidate) => _canUpdate(candidate) == updatable)
        .toList();
  }

  bool _canMove(SourceEntry entry, int delta) {
    final group = _orderGroup(entry);
    final index = group.indexWhere((candidate) => candidate.id == entry.id);
    return index >= 0 && index + delta >= 0 && index + delta < group.length;
  }

  void _moveWithinGroup(SourceEntry entry, int delta) {
    final group = _orderGroup(entry);
    final ids = group.map((item) => item.id).toSet();
    final reordered = SourceCollection(entries: group).move(entry.id, delta);
    var next = 0;
    setState(
      () => _value = _value.copyWith(
        entries: [
          for (final item in _value.entries)
            ids.contains(item.id) ? reordered.entries[next++] : item,
        ],
      ),
    );
  }

  String _displayName(SourceEntry entry) {
    if (widget.canUpdateSource == null ||
        _value.entries
                .where((item) => item.config.name == entry.config.name)
                .length <
            2) {
      return entry.config.name;
    }
    return '${entry.config.name} · ${entry.config.version}'
        '${entry.config.origin.scheme == 'file' ? ' · 内置版本' : ''}';
  }

  Widget _sourceListSliver(
    List<SourceEntry> entries,
    Widget Function(SourceEntry, int) row, {
    bool reorderable = true,
    ReorderItemProxyDecorator? proxyDecorator,
  }) {
    Widget list(List<SourceEntry> group) => reorderable
        ? SliverReorderableList(
            itemCount: group.length,
            proxyDecorator: proxyDecorator,
            onReorderItem: (from, to) {
              if (_operationBusy || _filtered || from == to) return;
              _moveWithinGroup(group[from], to - from);
            },
            itemBuilder: (_, index) => row(group[index], index),
          )
        : SliverList.builder(
            itemCount: group.length,
            itemBuilder: (_, index) => row(group[index], index),
          );
    if (widget.canUpdateSource == null) return list(entries);
    final groups = [
      (
        label: IkSourceWorkspaceStrings.updatableSources,
        entries: entries.where(_canUpdate).toList(),
      ),
      (
        label: IkLocalLxStrings.builtInTitle,
        entries: entries.where((entry) => !_canUpdate(entry)).toList(),
      ),
    ];
    return SliverMainAxisGroup(
      slivers: [
        for (final group in groups)
          if (group.entries.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                child: Text(
                  '${group.label}（${group.entries.length}）',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ),
            list(group.entries),
          ],
      ],
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindWorkspaceNavigation();
  }

  @override
  void didUpdateWidget(covariant SourceManagerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.keepBackgroundDraft && !identical(widget.initial, _value)) {
      _value = widget.initial;
    }
    if (oldWidget.modernPolicyMenu != widget.modernPolicyMenu ||
        oldWidget.embedded != widget.embedded) {
      _bindWorkspaceNavigation();
    }
  }

  void _bindWorkspaceNavigation() {
    final navigation = widget.modernPolicyMenu || widget.embedded
        ? IkWorkspaceNavigation.maybeOf(context)
        : null;
    if (identical(navigation, _workspaceNavigation)) return;
    _workspaceNavigation?.unregister(this);
    _workspaceNavigation = navigation;
    navigation?.register(this, _confirmLeave);
  }

  @override
  void dispose() {
    _workspaceNavigation?.unregister(this);
    _token?.cancel();
    _search.dispose();
    _link.dispose();
    _modernAddScroll.dispose();
    _operationChanges.dispose();
    _policyFocus.dispose();
    for (final focus in _policyOptions) {
      focus.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function(CancelToken) work) async {
    if (_operationBusy) return;
    final token = CancelToken();
    _token = token;
    setState(() {
      _busy = true;
      _message = null;
    });
    _operationChanges.value = true;
    try {
      await work(token);
    } on LxSourceException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) setState(() => _message = SourceStrings.operationFailed);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _runningId = null;
        });
        _operationChanges.value = false;
      }
    }
  }

  Future<bool> _save() async {
    if (_operationBusy) return false;
    var saved = false;
    await _run((_) async {
      try {
        await widget.onSave(_value);
      } catch (_) {
        if (mounted) setState(() => _message = ExpandedStrings.saveFailed);
        return;
      }
      if (!mounted) return;
      setState(() {
        _saved = jsonEncode(_value.toJson());
        _savedValue = _value;
        _message = ExpandedStrings.saved;
      });
      saved = true;
    });
    return saved;
  }

  Future<bool> _confirmLeave() =>
      _pendingLeave ??= _checkLeave().whenComplete(() => _pendingLeave = null);

  Future<bool> _checkLeave() async {
    if (_policyMenu.isOpen) _policyMenu.close();
    if (!mounted) return false;
    if (_busy) {
      if (widget.embedded || widget.refinedLayout) {
        setState(() => _message = IkSourceWorkspaceStrings.busyLeave);
      }
      return false;
    }
    if (widget.keepBackgroundDraft) return true;
    if (!_dirty) return true;
    final choice = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text(ExpandedStrings.dirty),
        content: const Text(ExpandedStrings.saveToApply),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, 'cancel'),
            child: const Text(ExpandedStrings.keepEditing),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, 'discard'),
            child: const Text(ExpandedStrings.discard),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, 'save'),
            child: const Text(ExpandedStrings.saveAndReturn),
          ),
        ],
      ),
    );
    if (!mounted || choice == null || choice == 'cancel') return false;
    if (choice == 'discard' && widget.embedded) {
      setState(() {
        _value = _savedValue;
        _message = null;
      });
    }
    return choice != 'save' || await _save();
  }

  Future<void> _return() async {
    if (widget.embedded) {
      await _returnFromEmbedded();
      return;
    }
    final route = widget.modernPolicyMenu ? ModalRoute.of(context) : null;
    if (widget.modernPolicyMenu && _policyMenu.isOpen) {
      _policyMenu.close();
      return;
    }
    if (_busy) {
      _token?.cancel();
      return;
    }
    if (widget.modernPolicyMenu) {
      if (!await _confirmLeave()) return;
    } else if (_dirty) {
      final choice = await showDialog<String>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text(ExpandedStrings.dirty),
          content: const Text(ExpandedStrings.saveToApply),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, 'cancel'),
              child: const Text(ExpandedStrings.keepEditing),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, 'discard'),
              child: const Text(ExpandedStrings.discard),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, 'save'),
              child: const Text(ExpandedStrings.saveAndReturn),
            ),
          ],
        ),
      );
      if (choice == null || choice == 'cancel') return;
      if (choice == 'save' && !await _save()) return;
    }
    if (!mounted) return;
    if (widget.modernPolicyMenu && route?.isCurrent != true) return;
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!widget.modernPolicyMenu || route?.isCurrent == true) {
        Navigator.pop(context);
      } else {
        setState(() => _leaving = false);
      }
    });
  }

  Future<void> _returnFromEmbedded() async {
    if (_policyMenu.isOpen) {
      _policyMenu.close();
      return;
    }
    if (_busy) {
      _token?.cancel();
      return;
    }
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    if (!await _confirmLeave() || !mounted) return;
    if (route?.isCurrent != true || !navigator.canPop()) return;
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (route?.isCurrent == true && navigator.canPop()) {
        final popped = await navigator.maybePop();
        if (!popped && mounted) setState(() => _leaving = false);
      } else {
        setState(() => _leaving = false);
      }
    });
  }

  Future<void> _record(
    SourceEntry entry,
    String outcome, {
    String? code,
    String? message,
  }) async {
    _checks[entry.id] = SourceCheckRecord(
      entryId: entry.id,
      scriptSha256: entry.config.sha256,
      runtimeId: widget.runtimeId,
      outcome: outcome,
      checkedAt: DateTime.now(),
      errorCode: code,
      message: message,
    );
    _notChecked.remove(entry.id);
    if (mounted) setState(() {});
    try {
      await widget.onChecksChanged?.call(Map.of(_checks));
    } catch (_) {
      if (mounted) setState(() => _message = ExpandedStrings.checkSaveFailed);
    }
  }

  Future<void> _import([String? origin]) => _run((token) async {
    final config = await widget.onImport(origin ?? _link.text.trim(), token);
    if (!mounted || token.isCancelled) return;
    setState(() {
      _value = _value.upsert(config);
      _message = SourceStrings.imported;
      if (widget.organizedLayout) {
        _organizedView = 'list';
        _link.clear();
      }
    });
    final entry = _value.entries.firstWhere(
      (entry) => entry.config.origin == config.origin,
    );
    await _record(entry, 'initialized');
  });

  Future<void> _modernImport() async {
    final previous = _value;
    setState(() => _modernImportError = null);
    await _import();
    if (!mounted) return;
    setState(() {
      if (!identical(previous, _value)) {
        _organizedView = 'list';
        _link.clear();
      } else if (_organizedView == 'add') {
        _modernImportError = _message;
        _message = null;
      }
    });
  }

  Future<void> _checkUpdates() => _run((token) async {
    await widget.onCheckUpdates!(_value, token);
  });

  Future<void> _updateAll() => _run((token) async {
    final value = await widget.onUpdateAll!(_value, token);
    if (!mounted) return;
    setState(() {
      _value = value;
      _message = token.isCancelled
          ? IkSourceWorkspaceStrings.cancelledDraft
          : IkSourceWorkspaceStrings.draftUpdated;
    });
  });

  Future<void> _updateEntry(SourceEntry entry) => _run((token) async {
    final config = await widget.onUpdateEntry!(entry, token);
    if (!mounted || token.isCancelled) return;
    setState(() {
      _value = _value.replace(entry.id, config);
      _message = IkSourceWorkspaceStrings.draftUpdated;
    });
    final updated = SourceEntry(entry.id, config);
    if (_canUse(updated)) await _record(updated, 'initialized');
  });

  Future<void> _inspect(List<SourceEntry> requested) => _run((token) async {
    final entries = requested.where(_canUse).toList();
    var completed = 0, failures = 0;
    setState(() {
      _notChecked.addAll(entries.map((entry) => entry.id));
    });
    for (final entry in entries) {
      if (!mounted || token.isCancelled) break;
      setState(() {
        _runningId = entry.id;
        _message = ExpandedStrings.checkProgress(completed, entries.length);
      });
      try {
        await widget.onInspect(entry.config, token);
        if (!mounted || token.isCancelled) break;
        await _record(entry, 'initialized');
      } on LxSourceException catch (error) {
        if (!mounted) return;
        if (token.isCancelled || error.code == 'cancelled') break;
        failures++;
        await _record(
          entry,
          'failed',
          code: error.code,
          message: error.message,
        );
      } catch (_) {
        if (!mounted || token.isCancelled) break;
        failures++;
        await _record(
          entry,
          'failed',
          code: 'unknown',
          message: ExpandedStrings.checkFailed,
        );
      }
      completed++;
    }
    if (mounted) {
      final summary = ExpandedStrings.checkSummary(
        token.isCancelled,
        completed,
        entries.length,
        failures,
      );
      final skipped = requested.length - entries.length;
      setState(
        () => _message = skipped == 0
            ? summary
            : '$summary\n${IkSourceWorkspaceStrings.skippedUnavailable(skipped)}',
      );
    }
  });

  String _originLabel(LxSourceConfig config) {
    if (config.origin.scheme != 'file') return config.origin.host;
    return widget.builtInSourceLabels
        ? IkLocalLxStrings.builtInTitle
        : IkLocalLxStrings.imported;
  }

  String _status(SourceEntry entry) {
    if (!_canUse(entry)) return IkSourceWorkspaceStrings.retainedUnavailable;
    if (_runningId == entry.id) return ExpandedStrings.checking;
    if (_notChecked.contains(entry.id)) return ExpandedStrings.notCheckedNow;
    final record = _checks[entry.id];
    if (record == null || !record.applies(entry, widget.runtimeId)) {
      return ExpandedStrings.notChecked;
    }
    final time = record.checkedAt.toLocal();
    final stamp =
        '${time.month}/${time.day} ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    return '${record.outcome == 'initialized' ? SourceStrings.inspectPassed : ExpandedStrings.initializedFailed(record.message ?? ExpandedStrings.retryShort)} · $stamp';
  }

  Future<void> _action(SourceEntry entry, _SourceAction action) async {
    switch (action) {
      case _SourceAction.inspect:
        await _inspect([entry]);
      case _SourceAction.update:
        if (widget.onBackgroundUpdateEntry != null) {
          unawaited(widget.onBackgroundUpdateEntry!(entry));
        } else if (widget.onUpdateEntry != null) {
          await _updateEntry(entry);
        } else {
          await _import(entry.config.origin.toString());
        }
      case _SourceAction.prefer:
        setState(() => _value = _value.prefer(entry.id));
      case _SourceAction.downloads:
        setState(
          () => _value = _value.replace(
            entry.id,
            entry.config.copyWith(
              allowForDownloads: !entry.config.allowForDownloads,
            ),
          ),
        );
      case _SourceAction.up:
        _moveWithinGroup(entry, -1);
      case _SourceAction.down:
        _moveWithinGroup(entry, 1);
      case _SourceAction.remove:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(SourceStrings.deleteNamed(entry.config.name)),
            content: const Text(SourceStrings.saveToApply),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text(ExpandedStrings.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text(ExpandedStrings.delete),
              ),
            ],
          ),
        );
        if (confirmed == true && mounted) {
          setState(() => _value = _value.remove(entry.id));
        }
    }
  }

  static const _platformNames = {
    'all': ExpandedStrings.allPlatforms,
    'tx': ExpandedStrings.qq,
    'wy': ExpandedStrings.netease,
    'kg': ExpandedStrings.kugou,
  };

  Widget _modernPolicy() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            const Text(SourceStrings.playOrder),
            _policySelect(),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(
                      () => _value = _value.copyWith(
                        autoSwitch: true,
                        sourceFirst: true,
                        highestQuality: true,
                      ),
                    ),
              child: const Text(SourceStrings.recommended),
            ),
          ],
        ),
      ),
      SwitchListTile(
        key: const ValueKey('manager-auto-switch'),
        contentPadding: EdgeInsets.zero,
        title: const Text(SourceStrings.autoSwitch),
        value: _value.autoSwitch,
        onChanged: _busy
            ? null
            : (value) =>
                  setState(() => _value = _value.copyWith(autoSwitch: value)),
      ),
      SwitchListTile(
        key: const ValueKey('manager-highest'),
        contentPadding: EdgeInsets.zero,
        title: const Text(SourceStrings.highest),
        value: _value.highestQuality,
        onChanged: _busy
            ? null
            : (value) => setState(
                () => _value = _value.copyWith(highestQuality: value),
              ),
      ),
      const SizedBox(height: 12),
    ],
  );

  Widget _policySelect() {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 232),
      child: LayoutBuilder(
        builder: (context, constraints) => MenuAnchor(
          controller: _policyMenu,
          childFocusNode: _policyFocus,
          crossAxisUnconstrained: false,
          onOpen: () => setState(() {}),
          onClose: () {
            if (mounted) setState(() {});
          },
          alignmentOffset: const Offset(0, 6),
          style: MenuStyle(
            fixedSize: WidgetStatePropertyAll(
              Size.fromWidth(constraints.maxWidth),
            ),
            elevation: const WidgetStatePropertyAll(8),
            backgroundColor: WidgetStatePropertyAll(theme.colorScheme.surface),
            surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
            padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
            ),
          ),
          menuChildren: [
            for (final sourceFirst in [false, true])
              Semantics(
                selected: _value.sourceFirst == sourceFirst,
                child: MenuItemButton(
                  key: ValueKey('manager-policy-option-$sourceFirst'),
                  focusNode: _policyOptions[sourceFirst ? 1 : 0],
                  onPressed: _busy
                      ? null
                      : () {
                          setState(
                            () => _value = _value.copyWith(
                              sourceFirst: sourceFirst,
                            ),
                          );
                          _policyFocus.requestFocus();
                        },
                  trailingIcon: _value.sourceFirst == sourceFirst
                      ? Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: VideoTheme.textAccent(context),
                        )
                      : const SizedBox(width: 18),
                  style: ButtonStyle(
                    minimumSize: const WidgetStatePropertyAll(Size(0, 62)),
                    padding: const WidgetStatePropertyAll(EdgeInsets.all(10)),
                    backgroundColor: _value.sourceFirst == sourceFirst
                        ? WidgetStatePropertyAll(
                            theme.colorScheme.primary.withValues(alpha: .09),
                          )
                        : null,
                    foregroundColor: _value.sourceFirst == sourceFirst
                        ? WidgetStatePropertyAll(VideoTheme.textAccent(context))
                        : null,
                    shape: WidgetStatePropertyAll(
                      RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        sourceFirst
                            ? SourceStrings.customFirst
                            : ExpandedStrings.officialFirst,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          builder: (context, controller, _) => Focus(
            canRequestFocus: false,
            onKeyEvent: (_, event) {
              if (!_busy &&
                  event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.arrowDown ||
                      event.logicalKey == LogicalKeyboardKey.arrowUp)) {
                controller.open();
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && controller.isOpen) {
                    _policyOptions[_value.sourceFirst ? 1 : 0].requestFocus();
                  }
                });
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Semantics(
              label: SourceStrings.playOrder,
              child: OutlinedButton(
                key: const ValueKey('manager-policy-trigger'),
                focusNode: _policyFocus,
                onPressed: _busy
                    ? null
                    : () => controller.isOpen
                          ? controller.close()
                          : controller.open(),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 42),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  backgroundColor: theme.colorScheme.surface,
                  foregroundColor: theme.colorScheme.onSurface,
                  side: BorderSide(
                    color: controller.isOpen
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outlineVariant,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: theme.textTheme.labelLarge?.copyWith(fontSize: 13),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _value.sourceFirst
                            ? SourceStrings.customFirst
                            : ExpandedStrings.officialFirst,
                      ),
                    ),
                    const SizedBox(width: 12),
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
          ),
        ),
      ),
    );
  }

  Widget _modernWorkspacePage() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final notice =
        widget.maintenanceNotice ??
        (_operationBusy ? IkSourceWorkspaceStrings.working : null);
    final body = LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 480;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                compact ? 4 : 12,
                16,
                compact ? 2 : 6,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          IkSourceWorkspaceStrings.title,
                          style: compact
                              ? theme.textTheme.titleMedium
                              : theme.textTheme.titleLarge,
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        key: const ValueKey('manager-tab-add'),
                        onPressed: () => setState(() => _organizedView = 'add'),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text(IkSourceWorkspaceStrings.addSources),
                      ),
                    ],
                  ),
                  if (!compact) ...[
                    const SizedBox(height: 3),
                    Text(
                      SourceStrings.sourceCount(
                        _value.entries.length,
                        _value.enabled.length,
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _modernWorkspaceTab(
                      'list',
                      IkSourceWorkspaceStrings.sourceList,
                      Icons.library_music_outlined,
                    ),
                    _modernWorkspaceTab(
                      'updates',
                      IkSourceWorkspaceStrings.maintenance,
                      Icons.system_update_alt_rounded,
                    ),
                    _modernWorkspaceTab(
                      'policy',
                      IkSourceWorkspaceStrings.playbackPolicy,
                      Icons.tune_rounded,
                    ),
                    if (_organizedView == 'list' &&
                        widget.playbackQualityControl != null) ...[
                      const SizedBox(width: 12),
                      widget.playbackQualityControl!,
                    ],
                  ],
                ),
              ),
            ),
            if (notice != null &&
                !(_organizedView == 'add' &&
                    widget.maintenanceNoticeIsImport &&
                    !_operationBusy))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                child: Material(
                  color: colors.surfaceContainerHighest.withValues(alpha: .55),
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          widget.maintenanceNoticeIsImport
                              ? Icons.info_outline_rounded
                              : Icons.sync_rounded,
                          color: VideoTheme.textAccent(context),
                          size: 18,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextButton(
                            key: const ValueKey('manager-notice-details'),
                            style: TextButton.styleFrom(
                              alignment: Alignment.centerLeft,
                            ),
                            onPressed: () {
                              setState(() {
                                _organizedView =
                                    widget.maintenanceNoticeIsImport
                                    ? 'add'
                                    : 'updates';
                                if (widget.maintenanceNoticeIsImport) {
                                  _modernImportReveal++;
                                }
                              });
                              if (widget.maintenanceNoticeIsImport) {
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  if (mounted && _modernAddScroll.hasClients) {
                                    _modernAddScroll.jumpTo(0);
                                  }
                                });
                              }
                            },
                            child: Text(notice),
                          ),
                        ),
                        if (_operationBusy)
                          IconButton(
                            key: const ValueKey('manager-cancel-background'),
                            tooltip: ExpandedStrings.cancelOperation,
                            onPressed: () {
                              _token?.cancel();
                              widget.onCancelBackground?.call();
                            },
                            icon: const Icon(Icons.close_rounded, size: 19),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            if (_operationBusy) const LinearProgressIndicator(minHeight: 2),
            if (widget.warning != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: Text(
                  widget.warning!,
                  style: TextStyle(color: colors.error),
                ),
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Material(
                  color: colors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: colors.outlineVariant),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: KeyedSubtree(
                    key: PageStorageKey('modern-$_organizedView'),
                    child: switch (_organizedView) {
                      'add' => _modernWorkspaceAdd(theme),
                      'updates' => _organizedUpdatesView(theme),
                      'policy' => _modernWorkspacePolicy(theme),
                      _ => _modernWorkspaceList(theme, compact: compact),
                    },
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                compact ? 4 : 8,
                16,
                compact ? 4 : 8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _message ??
                            (compact && !_dirty && !widget.backgroundDirty
                                ? SourceStrings.sourceCount(
                                    _value.entries.length,
                                    _value.enabled.length,
                                  )
                                : null) ??
                            (_dirty || widget.backgroundDirty
                                ? IkSourceWorkspaceStrings.unsavedSettings
                                : IkSourceWorkspaceStrings.savedSettings),
                        key: const ValueKey('manager-message'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  _organizedSaveButton(),
                ],
              ),
            ),
          ],
        );
      },
    );
    return PopScope(
      canPop:
          !_policyMenu.isOpen &&
          (_leaving || (!(_dirty && !widget.keepBackgroundDraft) && !_busy)),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _return();
      },
      child: widget.embedded
          ? body
          : Scaffold(
              appBar: AppBar(leading: BackButton(onPressed: _return)),
              body: SafeArea(child: body),
            ),
    );
  }

  Widget _modernWorkspaceTab(String id, String label, IconData icon) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: MergeSemantics(
        child: Semantics(
          selected: _organizedView == id,
          child: TextButton.icon(
            key: ValueKey('manager-tab-$id'),
            onPressed: () => setState(() => _organizedView = id),
            style: TextButton.styleFrom(
              foregroundColor: _organizedView == id
                  ? VideoTheme.textAccent(context)
                  : colors.onSurfaceVariant,
              backgroundColor: _organizedView == id
                  ? colors.primary.withValues(alpha: .08)
                  : null,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            icon: Icon(icon, size: 17),
            label: Text(label),
          ),
        ),
      ),
    );
  }

  Widget _compactWorkspaceFilters(List<SourceEntry> entries, ThemeData theme) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('manager-search'),
                    controller: _search,
                    enabled: !_busy,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: ExpandedStrings.searchName,
                      isDense: true,
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: ExpandedStrings.clearSearch,
                              onPressed: _busy
                                  ? null
                                  : () => setState(() => _search.clear()),
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('manager-compact-filters'),
                  tooltip: IkSourceWorkspaceStrings.filter,
                  isSelected: _modernFiltersExpanded,
                  onPressed: () => setState(
                    () => _modernFiltersExpanded = !_modernFiltersExpanded,
                  ),
                  icon: const Icon(Icons.filter_list_rounded, size: 20),
                ),
              ],
            ),
            if (_modernFiltersExpanded) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final entry in _platformNames.entries)
                    ChoiceChip(
                      key: ValueKey('manager-platform-${entry.key}'),
                      label: Text(entry.value),
                      selected: _platform == entry.key,
                      onSelected: _busy
                          ? null
                          : (_) => setState(() => _platform = entry.key),
                      visualDensity: VisualDensity.compact,
                    ),
                  FilterChip(
                    label: const Text(ExpandedStrings.enabled),
                    selected: _enabledOnly,
                    onSelected: _busy
                        ? null
                        : (value) => setState(() => _enabledOnly = value),
                    visualDensity: VisualDensity.compact,
                  ),
                  IconButton(
                    key: const ValueKey('manager-inspect-all'),
                    tooltip: ExpandedStrings.inspectList,
                    onPressed: _operationBusy || !entries.any(_canUse)
                        ? null
                        : () => _inspect(entries),
                    icon: const Icon(Icons.fact_check_outlined),
                  ),
                ],
              ),
              if (_filtered) ...[
                const SizedBox(height: 8),
                Text(
                  ExpandedStrings.filterCount(entries.length),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ],
          ],
        ),
      );

  Widget _modernWorkspaceList(ThemeData theme, {bool compact = false}) {
    final entries = _visible;
    return LayoutBuilder(
      builder: (context, size) {
        final wide =
            size.maxWidth >= 700 &&
            MediaQuery.textScalerOf(context).scale(14) <= 19;
        return CustomScrollView(
          key: const ValueKey('manager-scroll'),
          slivers: [
            if (!compact)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  child: Text(
                    IkSourceWorkspaceStrings.mySources,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: compact
                  ? _compactWorkspaceFilters(entries, theme)
                  : _organizedFilters(entries, theme),
            ),
            if (wide)
              SliverToBoxAdapter(
                child: Container(
                  color: theme.colorScheme.surfaceContainerLow,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: DefaultTextStyle(
                    style: theme.textTheme.labelSmall!.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 44,
                          child: Text(IkSourceWorkspaceStrings.sourceOrder),
                        ),
                        const Expanded(
                          child: Text(IkSourceWorkspaceStrings.sourceName),
                        ),
                        const SizedBox(
                          width: 180,
                          child: Text(IkSourceWorkspaceStrings.sourcePlatforms),
                        ),
                        const SizedBox(
                          width: 64,
                          child: Text(
                            ExpandedStrings.enabled,
                            textAlign: TextAlign.center,
                          ),
                        ),
                        if (widget.showReorderHandles)
                          const SizedBox(width: 48),
                      ],
                    ),
                  ),
                ),
              ),
            if (entries.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Text(
                        _value.entries.isEmpty
                            ? IkSourceWorkspaceStrings.noSources
                            : ExpandedStrings.noMatches,
                      ),
                      const SizedBox(height: 12),
                      if (_value.entries.isEmpty)
                        OutlinedButton.icon(
                          key: const ValueKey('manager-empty-add'),
                          onPressed: () =>
                              setState(() => _organizedView = 'add'),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text(
                            IkSourceWorkspaceStrings.addSources,
                          ),
                        )
                      else
                        TextButton(
                          key: const ValueKey('manager-empty-reset'),
                          onPressed: () => setState(() {
                            _search.clear();
                            _platform = 'all';
                            _enabledOnly = false;
                          }),
                          child: const Text(ExpandedStrings.clearSearch),
                        ),
                    ],
                  ),
                ),
              )
            else
              _sourceListSliver(
                entries,
                (entry, index) =>
                    _modernWorkspaceRow(entry, index, theme, wide),
                proxyDecorator: widget.showReorderHandles
                    ? _sourceDragProxy
                    : null,
              ),
          ],
        );
      },
    );
  }

  Widget _modernWorkspaceRow(
    SourceEntry entry,
    int index,
    ThemeData theme,
    bool wide,
  ) {
    final expanded = _expandedSourceId == entry.id;
    final config = entry.config;
    final colors = theme.colorScheme;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final order = _value.entries.indexWhere((item) => item.id == entry.id);
    final platforms = Text(
      config.sources.keys.map((key) => _platformNames[key] ?? key).join(' · '),
      style: secondary,
    );
    final name = Wrap(
      spacing: 8,
      runSpacing: 3,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(_displayName(entry), style: theme.textTheme.titleSmall),
        if (_value.preferred?.id == entry.id)
          Text(
            IkSourceWorkspaceStrings.preferred,
            style: theme.textTheme.labelSmall?.copyWith(
              color: VideoTheme.textAccent(context),
            ),
          ),
      ],
    );
    return DecoratedBox(
      key: ValueKey(entry.id),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: colors.outlineVariant.withValues(alpha: .5),
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox(
                  width: wide ? 44 : 28,
                  child: Text(
                    '${order + 1}'.padLeft(2, '0'),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                Expanded(
                  child: Semantics(
                    button: true,
                    expanded: expanded,
                    child: InkWell(
                      key: ValueKey('manager-entry-details-${entry.id}'),
                      onTap: () => setState(
                        () => _expandedSourceId = expanded ? null : entry.id,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  name,
                                  if (!wide) ...[
                                    const SizedBox(height: 4),
                                    platforms,
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              expanded
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                              size: 18,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (wide) SizedBox(width: 180, child: platforms),
                SizedBox(
                  width: 64,
                  child: Switch.adaptive(
                    key: ValueKey('manager-enabled-${entry.id}'),
                    value: config.enabled,
                    onChanged: _busy || !_canUse(entry)
                        ? null
                        : (value) => setState(
                            () => _value = _value.replace(
                              entry.id,
                              config.copyWith(enabled: value),
                            ),
                          ),
                  ),
                ),
                if (widget.showReorderHandles)
                  _sourceDragHandle(entry, index, busy: _busy),
              ],
            ),
            if (expanded)
              Padding(
                padding: EdgeInsets.only(left: wide ? 44 : 28, bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 16,
                      runSpacing: 5,
                      children: [
                        Text(
                          SourceStrings.version(config.version, false),
                          style: secondary,
                        ),
                        Text(_originLabel(config), style: secondary),
                        Text(
                          widget.updateStatus?.call(entry) ?? _status(entry),
                          style: secondary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton.icon(
                          key: ValueKey('manager-prefer-${entry.id}'),
                          onPressed: _busy || !config.enabled || !_canUse(entry)
                              ? null
                              : () => _action(entry, _SourceAction.prefer),
                          icon: const Icon(
                            Icons.star_outline_rounded,
                            size: 17,
                          ),
                          label: const Text(ExpandedStrings.prefer),
                        ),
                        IconButton(
                          tooltip: ExpandedStrings.moveUp,
                          onPressed: _busy || _filtered || !_canMove(entry, -1)
                              ? null
                              : () => _action(entry, _SourceAction.up),
                          icon: const Icon(
                            Icons.arrow_upward_rounded,
                            size: 18,
                          ),
                        ),
                        IconButton(
                          tooltip: ExpandedStrings.moveDown,
                          onPressed: _busy || _filtered || !_canMove(entry, 1)
                              ? null
                              : () => _action(entry, _SourceAction.down),
                          icon: const Icon(
                            Icons.arrow_downward_rounded,
                            size: 18,
                          ),
                        ),
                        if (!widget.showReorderHandles && !_busy && !_filtered)
                          ReorderableDragStartListener(
                            index: index,
                            child: const Padding(
                              padding: EdgeInsets.all(12),
                              child: Icon(
                                Icons.drag_indicator_rounded,
                                size: 18,
                              ),
                            ),
                          ),
                        _refinedMenu(entry),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _modernWorkspacePolicy(ThemeData theme) => CustomScrollView(
    key: const ValueKey('manager-scroll'),
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.all(16),
        sliver: SliverList.list(
          children: [
            Text(
              IkSourceWorkspaceStrings.playbackPolicy,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 20),
            if (widget.playbackQualityControl != null) ...[
              _organizedPolicyField(
                WindowsMusicStrings.playQuality,
                widget.playbackQualityControl!,
                theme,
              ),
              const SizedBox(height: 20),
            ],
            _organizedPolicyField(
              SourceStrings.playOrder,
              _policySelect(),
              theme,
            ),
            const SizedBox(height: 12),
            SwitchListTile.adaptive(
              key: const ValueKey('manager-auto-switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text(SourceStrings.autoSwitch),
              value: _value.autoSwitch,
              onChanged: _busy
                  ? null
                  : (value) => setState(
                      () => _value = _value.copyWith(autoSwitch: value),
                    ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _modernWorkspaceAdd(ThemeData theme) => CustomScrollView(
    key: const ValueKey('manager-scroll'),
    controller: _modernAddScroll,
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.all(16),
        sliver: SliverList.list(
          children: [
            Text(
              IkSourceWorkspaceStrings.importLink,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              key: const PageStorageKey('manager-import-field'),
              builder: (context, constraints) {
                final field = TextField(
                  key: const ValueKey('manager-import-link'),
                  controller: _link,
                  enabled: !_operationBusy,
                  keyboardType: TextInputType.url,
                  onChanged: (_) {
                    if (_modernImportError != null) {
                      setState(() => _modernImportError = null);
                    }
                  },
                  onSubmitted: _operationBusy ? null : (_) => _modernImport(),
                  decoration: InputDecoration(
                    hintText: IkSourceWorkspaceStrings.scriptLink,
                    errorText: _modernImportError,
                    errorMaxLines: 4,
                    prefixIcon: const Icon(Icons.link_rounded, size: 19),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                );
                final button = OutlinedButton(
                  key: const ValueKey('manager-import'),
                  onPressed: _operationBusy ? null : _modernImport,
                  child: const Text(IkSourceWorkspaceStrings.importLink),
                );
                return constraints.maxWidth < 480
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [field, const SizedBox(height: 8), button],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: field),
                          const SizedBox(width: 10),
                          button,
                        ],
                      );
              },
            ),
            if (widget.localImportPanel != null) ...[
              const SizedBox(height: 16),
              KeyedSubtree(
                key: PageStorageKey(
                  'modern-import-reveal-$_modernImportReveal',
                ),
                child: widget.localImportPanel!,
              ),
            ],
            if (widget.catalogPanel != null) ...[
              const SizedBox(height: 16),
              widget.catalogPanel!,
            ],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _busy ? null : widget.onHttp,
                icon: const Icon(Icons.settings_ethernet_rounded, size: 18),
                label: const Text(ExpandedStrings.httpSettings),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _organizedPage() {
    final entries = _visible;
    final theme = Theme.of(context);
    final notice =
        widget.maintenanceNotice ??
        (_operationBusy
            ? widget.onBackgroundCheck != null
                  ? IkSourceWorkspaceStrings.checking
                  : IkSourceWorkspaceStrings.working
            : null);
    final body = LayoutBuilder(
      builder: (context, size) =>
          _organizedBody(entries, theme, size.maxWidth < 480, notice),
    );
    return PopScope(
      canPop:
          !_policyMenu.isOpen &&
          (_leaving || (!(_dirty && !widget.keepBackgroundDraft) && !_busy)),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _return();
      },
      child: widget.embedded
          ? body
          : Scaffold(
              appBar: AppBar(
                title: const Text(ExpandedStrings.managerTitle),
                leading: BackButton(onPressed: _return),
              ),
              body: SafeArea(
                child: Padding(padding: const EdgeInsets.all(16), child: body),
              ),
            ),
    );
  }

  Widget _organizedBody(
    List<SourceEntry> entries,
    ThemeData theme,
    bool narrow,
    String? notice,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: narrow
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _organizedTitle(theme),
                  const SizedBox(height: 8),
                  _organizedSaveButton(),
                ],
              )
            : Row(
                children: [
                  Expanded(child: _organizedTitle(theme)),
                  const SizedBox(width: 12),
                  _organizedSaveButton(),
                ],
              ),
      ),
      if (_operationBusy) const LinearProgressIndicator(minHeight: 2),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 2,
          children: [
            _organizedTab(
              'list',
              IkSourceWorkspaceStrings.addedSources,
              Icons.library_music_outlined,
            ),
            _organizedTab(
              'updates',
              IkSourceWorkspaceStrings.maintenance,
              Icons.system_update_alt_rounded,
            ),
            _organizedTab(
              'add',
              IkSourceWorkspaceStrings.addSources,
              Icons.add_link_rounded,
            ),
            if (notice != null &&
                !(_organizedView == 'add' && widget.maintenanceNoticeIsImport))
              _organizedNotice(notice, theme),
          ],
        ),
      ),
      if (widget.warning != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Text(
            widget.warning!,
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ),
      if (_message != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Text(
            _message!,
            key: const ValueKey('manager-message'),
            style: theme.textTheme.bodySmall,
          ),
        ),
      Expanded(
        child: KeyedSubtree(
          key: PageStorageKey(_organizedView),
          child: switch (_organizedView) {
            'updates' => _organizedUpdatesView(theme),
            'add' => _organizedAddView(theme),
            _ => _organizedListView(entries, theme),
          },
        ),
      ),
    ],
  );

  Widget _organizedTitle(ThemeData theme) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(IkSourceWorkspaceStrings.title, style: theme.textTheme.titleLarge),
      Text(
        SourceStrings.sourceCount(_value.entries.length, _value.enabled.length),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    ],
  );

  Widget _organizedSaveButton() => FilledButton.icon(
    key: const ValueKey('manager-save'),
    onPressed: _operationBusy || (!_dirty && !widget.backgroundDirty)
        ? null
        : _save,
    icon: const Icon(Icons.check_rounded, size: 18),
    label: const Text(ExpandedStrings.saveSettings),
  );

  Widget _organizedTab(String id, String label, IconData icon) => ChoiceChip(
    key: ValueKey('manager-tab-$id'),
    avatar: Icon(icon, size: 16),
    label: Text(label, maxLines: 2),
    selected: _organizedView == id,
    showCheckmark: false,
    onSelected: (_) => setState(() => _organizedView = id),
    visualDensity: VisualDensity.compact,
  );

  Widget _organizedNotice(String notice, ThemeData theme) => Tooltip(
    message: SourceStrings.details,
    child: TextButton.icon(
      key: const ValueKey('manager-notice-details'),
      icon: Icon(
        widget.maintenanceNoticeIsImport
            ? Icons.info_outline_rounded
            : Icons.sync_rounded,
        size: 16,
      ),
      label: Text(notice, maxLines: 2, overflow: TextOverflow.ellipsis),
      style: TextButton.styleFrom(
        foregroundColor: theme.colorScheme.onSurfaceVariant,
        visualDensity: VisualDensity.compact,
      ),
      onPressed: () => setState(
        () => _organizedView = widget.maintenanceNoticeIsImport
            ? 'add'
            : 'updates',
      ),
    ),
  );

  Widget _organizedCard(Widget child) => Material(
    color: Theme.of(context).colorScheme.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );

  Widget _organizedListView(List<SourceEntry> entries, ThemeData theme) =>
      CustomScrollView(
        key: const ValueKey('manager-scroll'),
        slivers: [
          SliverToBoxAdapter(child: _organizedPolicy(theme)),
          SliverToBoxAdapter(child: _organizedFilters(entries, theme)),
          if (entries.isEmpty)
            SliverToBoxAdapter(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _value.entries.isEmpty
                            ? IkSourceWorkspaceStrings.noSources
                            : ExpandedStrings.noMatches,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 10),
                      if (_value.entries.isEmpty)
                        OutlinedButton.icon(
                          key: const ValueKey('manager-empty-add'),
                          onPressed: () =>
                              setState(() => _organizedView = 'add'),
                          icon: const Icon(Icons.add_link_rounded),
                          label: const Text(
                            IkSourceWorkspaceStrings.addSources,
                          ),
                        )
                      else
                        TextButton(
                          key: const ValueKey('manager-empty-reset'),
                          onPressed: () => setState(() {
                            _search.clear();
                            _platform = 'all';
                            _enabledOnly = false;
                          }),
                          child: const Text(ExpandedStrings.clearSearch),
                        ),
                    ],
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: _sourceListSliver(
                entries,
                (entry, index) => _organizedRow(entry, index, theme),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
        ],
      );

  Widget _organizedPolicy(ThemeData theme) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
    child: Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 20,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (widget.playbackQualityControl != null)
                  _organizedPolicyField(
                    WindowsMusicStrings.playQuality,
                    widget.playbackQualityControl!,
                    theme,
                  ),
                _organizedPolicyField(
                  SourceStrings.playOrder,
                  SizedBox(width: 156, child: _policySelect()),
                  theme,
                ),
                Row(
                  key: const ValueKey('manager-auto-switch'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(SourceStrings.autoSwitch),
                    Switch.adaptive(
                      value: _value.autoSwitch,
                      onChanged: _busy
                          ? null
                          : (value) => setState(
                              () => _value = _value.copyWith(autoSwitch: value),
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Widget _organizedPolicyField(String label, Widget control, ThemeData theme) =>
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 3),
          control,
        ],
      );

  Widget _organizedFilters(List<SourceEntry> entries, ThemeData theme) {
    final filters = <Widget>[
      for (final entry in _platformNames.entries)
        Padding(
          padding: EdgeInsets.only(right: widget.modernWorkspace ? 0 : 4),
          child: ChoiceChip(
            key: ValueKey('manager-platform-${entry.key}'),
            label: Text(entry.value),
            selected: _platform == entry.key,
            onSelected: _busy
                ? null
                : (_) => setState(() => _platform = entry.key),
            visualDensity: VisualDensity.compact,
          ),
        ),
      FilterChip(
        label: const Text(ExpandedStrings.enabled),
        selected: _enabledOnly,
        onSelected: _busy
            ? null
            : (value) => setState(() => _enabledOnly = value),
        visualDensity: VisualDensity.compact,
      ),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, widget.modernWorkspace ? 16 : 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            key: const PageStorageKey('manager-search-field'),
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('manager-search'),
                  controller: _search,
                  enabled: !_busy,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: ExpandedStrings.searchName,
                    isDense: true,
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: ExpandedStrings.clearSearch,
                            onPressed: _busy
                                ? null
                                : () => setState(() => _search.clear()),
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                  ),
                ),
              ),
              if (widget.modernWorkspace) const SizedBox(width: 8),
              IconButton(
                key: const ValueKey('manager-inspect-all'),
                tooltip: ExpandedStrings.inspectList,
                onPressed: _operationBusy || !entries.any(_canUse)
                    ? null
                    : () => _inspect(entries),
                icon: const Icon(Icons.fact_check_outlined),
              ),
            ],
          ),
          if (widget.modernWorkspace) ...[
            const SizedBox(height: 12),
            Wrap(
              key: const PageStorageKey('manager-platform-filters'),
              spacing: 8,
              runSpacing: 8,
              children: filters,
            ),
            const SizedBox(height: 8),
          ] else
            SingleChildScrollView(
              key: const PageStorageKey('manager-platform-filters'),
              scrollDirection: Axis.horizontal,
              child: Row(children: filters),
            ),
          if (_filtered)
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                ExpandedStrings.filterCount(entries.length),
                maxLines: widget.modernWorkspace ? null : 1,
                overflow: widget.modernWorkspace
                    ? TextOverflow.visible
                    : TextOverflow.ellipsis,
                style: widget.modernWorkspace
                    ? theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.4,
                      )
                    : theme.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  Widget _organizedUpdatesView(ThemeData theme) => CustomScrollView(
    key: const ValueKey('manager-scroll'),
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        sliver: SliverList.list(
          children: [
            if (widget.updatePanel != null) ...[
              _organizedCard(widget.updatePanel!),
              const SizedBox(height: 12),
            ],
            if (widget.onCheckUpdates != null ||
                widget.onBackgroundCheck != null)
              OutlinedButton.icon(
                key: const ValueKey('manager-check-updates'),
                onPressed: _operationBusy
                    ? null
                    : widget.onBackgroundCheck == null
                    ? _checkUpdates
                    : () => unawaited(widget.onBackgroundCheck!(_value)),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text(IkSourceWorkspaceStrings.checkUpdates),
              ),
            if (widget.onUpdateAll != null ||
                widget.onBackgroundUpdateAll != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton.icon(
                  key: const ValueKey('manager-update-all'),
                  onPressed: _operationBusy
                      ? null
                      : widget.onBackgroundUpdateAll == null
                      ? _updateAll
                      : () => unawaited(widget.onBackgroundUpdateAll!(_value)),
                  icon: const Icon(Icons.system_update_alt_rounded, size: 18),
                  label: const Text(IkSourceWorkspaceStrings.updateAll),
                ),
              ),
            if (_operationBusy)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextButton.icon(
                  onPressed: () {
                    _token?.cancel();
                    widget.onCancelBackground?.call();
                  },
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: const Text(ExpandedStrings.cancelOperation),
                ),
              ),
            if (widget.updatePanel == null &&
                widget.onCheckUpdates == null &&
                widget.onBackgroundCheck == null &&
                widget.onUpdateAll == null &&
                widget.onBackgroundUpdateAll == null)
              const Text(IkSourceWorkspaceStrings.noUpdateTasks),
          ],
        ),
      ),
    ],
  );

  Widget _organizedAddView(ThemeData theme) => CustomScrollView(
    key: const ValueKey('manager-scroll'),
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        sliver: SliverList.list(
          children: [
            LayoutBuilder(
              key: const PageStorageKey('manager-import-field'),
              builder: (context, constraints) {
                final field = TextField(
                  key: const ValueKey('manager-import-link'),
                  controller: _link,
                  enabled: !_operationBusy,
                  keyboardType: TextInputType.url,
                  onSubmitted: _operationBusy ? null : (_) => _import(),
                  decoration: InputDecoration(
                    hintText: IkSourceWorkspaceStrings.scriptLink,
                    prefixIcon: const Icon(Icons.link_rounded, size: 19),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                );
                final button = OutlinedButton(
                  key: const ValueKey('manager-import'),
                  onPressed: _operationBusy ? null : () => _import(),
                  child: const Text(IkSourceWorkspaceStrings.importLink),
                );
                return constraints.maxWidth < 420
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [field, const SizedBox(height: 6), button],
                      )
                    : Row(
                        children: [
                          Expanded(child: field),
                          const SizedBox(width: 10),
                          button,
                        ],
                      );
              },
            ),
            if (widget.localImportPanel != null) ...[
              const SizedBox(height: 12),
              widget.localImportPanel!,
            ],
            if (widget.catalogPanel != null) ...[
              const SizedBox(height: 12),
              widget.catalogPanel!,
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : widget.onHttp,
              icon: const Icon(Icons.settings_ethernet_rounded, size: 18),
              label: const Text(ExpandedStrings.httpSettings),
            ),
          ],
        ),
      ),
    ],
  );

  Future<void> _mobileSheet(
    String title,
    Widget Function(BuildContext) content,
  ) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * .9,
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: Theme.of(sheetContext).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('manager-mobile-sheet-close'),
                      tooltip: SourceStrings.close,
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                Flexible(
                  child: SingleChildScrollView(child: content(sheetContext)),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> _mobilePlatforms() => _mobileSheet(
    ExpandedStrings.allPlatforms,
    (sheetContext) => Column(
      children: [
        for (final platform in _platformNames.entries)
          ListTile(
            key: ValueKey('manager-platform-${platform.key}'),
            minVerticalPadding: 12,
            title: Text(platform.value),
            trailing: _platform == platform.key
                ? const Icon(Icons.check)
                : null,
            onTap: () {
              setState(() => _platform = platform.key);
              Navigator.pop(sheetContext);
            },
          ),
      ],
    ),
  );

  Future<void> _mobilePolicy() => _mobileSheet(
    ExpandedStrings.playPolicy,
    (sheetContext) => StatefulBuilder(
      builder: (sheetContext, refresh) {
        void change(SourceCollection next) {
          setState(() => _value = next);
          refresh(() {});
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.playbackQualityControl != null)
              widget.playbackQualityControl!,
            for (final sourceFirst in [false, true])
              ListTile(
                key: ValueKey('manager-policy-option-$sourceFirst'),
                title: Text(
                  sourceFirst
                      ? SourceStrings.customFirst
                      : ExpandedStrings.officialFirst,
                ),
                trailing: _value.sourceFirst == sourceFirst
                    ? const Icon(Icons.check)
                    : null,
                onTap: _operationBusy
                    ? null
                    : () => change(_value.copyWith(sourceFirst: sourceFirst)),
              ),
            SwitchListTile(
              key: const ValueKey('manager-auto-switch'),
              title: const Text(SourceStrings.autoSwitch),
              value: _value.autoSwitch,
              onChanged: _operationBusy
                  ? null
                  : (value) => change(_value.copyWith(autoSwitch: value)),
            ),
            SwitchListTile(
              key: const ValueKey('manager-highest'),
              title: const Text(SourceStrings.highest),
              value: _value.highestQuality,
              onChanged: _operationBusy
                  ? null
                  : (value) => change(_value.copyWith(highestQuality: value)),
            ),
            TextButton(
              onPressed: _operationBusy
                  ? null
                  : () => change(
                      _value.copyWith(
                        autoSwitch: true,
                        sourceFirst: true,
                        highestQuality: true,
                      ),
                    ),
              child: const Text(SourceStrings.recommended),
            ),
          ],
        );
      },
    ),
  );

  Future<void> _mobileEntryMenu(SourceEntry entry) => _mobileSheet(
    entry.config.name,
    (sheetContext) {
      Widget action(
        _SourceAction action,
        String label,
        IconData icon, {
        bool enabled = true,
      }) => ListTile(
        key: ValueKey('manager-mobile-action-${action.name}'),
        minVerticalPadding: 12,
        leading: Icon(icon),
        title: Text(label),
        enabled: enabled && !_operationBusy,
        trailing:
            action == _SourceAction.downloads && entry.config.allowForDownloads
            ? const Icon(Icons.check)
            : null,
        onTap: enabled && !_operationBusy
            ? () {
                Navigator.pop(sheetContext);
                unawaited(_action(entry, action));
              }
            : null,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            ExpandedStrings.version(
              entry.config.version,
              _value.preferred?.id == entry.id,
            ),
          ),
          Text(_status(entry)),
          Text(entry.config.origin.toString()),
          if (widget.updateStatus?.call(entry) case final status?) Text(status),
          action(
            _SourceAction.prefer,
            ExpandedStrings.prefer,
            Icons.star_outline,
            enabled: entry.config.enabled && _canUse(entry),
          ),
          action(
            _SourceAction.inspect,
            ExpandedStrings.inspect,
            Icons.fact_check_outlined,
            enabled: _canUse(entry),
          ),
          if (_canUpdate(entry))
            action(
              _SourceAction.update,
              ExpandedStrings.update,
              Icons.system_update_alt,
            ),
          action(
            _SourceAction.downloads,
            ExpandedStrings.allowDownloads,
            Icons.download_outlined,
            enabled: _canUse(entry),
          ),
          if (_filtered) const Text(IkMobileSourceStrings.filteredOrderHint),
          action(
            _SourceAction.up,
            ExpandedStrings.moveUp,
            Icons.arrow_upward,
            enabled: !_filtered && _canMove(entry, -1),
          ),
          action(
            _SourceAction.down,
            ExpandedStrings.moveDown,
            Icons.arrow_downward,
            enabled: !_filtered && _canMove(entry, 1),
          ),
          action(
            _SourceAction.remove,
            ExpandedStrings.deleteSource,
            Icons.delete_outline,
          ),
        ],
      );
    },
  );

  Future<void> _mobileAdd() => _mobileSheet(
    IkSourceWorkspaceStrings.addSources,
    (sheetContext) => StatefulBuilder(
      builder: (sheetContext, refresh) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('manager-import-link'),
            controller: _link,
            enabled: !_operationBusy,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: ExpandedStrings.scriptLink,
              hintText: 'https://…/latest.js',
              errorText: _modernImportError,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_modernImportError != null) {
                setState(() => _modernImportError = null);
                refresh(() {});
              }
            },
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('manager-import'),
            onPressed: _operationBusy
                ? null
                : () async {
                    final before = _value;
                    final operation = _modernImport();
                    refresh(() {});
                    await operation;
                    if (!sheetContext.mounted) return;
                    if (!identical(before, _value)) {
                      Navigator.pop(sheetContext);
                    } else {
                      setState(() {
                        _modernImportError = _message;
                        _message = null;
                      });
                      refresh(() {});
                    }
                  },
            icon: const Icon(Icons.add_link),
            label: const Text(ExpandedStrings.importLink),
          ),
          if (_operationBusy)
            TextButton(
              onPressed: () => _token?.cancel(),
              child: const Text(ExpandedStrings.cancelOperation),
            ),
          if (widget.localImportPanel != null) widget.localImportPanel!,
          if (widget.catalogPanel != null) widget.catalogPanel!,
          OutlinedButton.icon(
            onPressed: _operationBusy || _dirty
                ? null
                : () {
                    Navigator.pop(sheetContext);
                    widget.onHttp();
                  },
            icon: const Icon(Icons.settings_ethernet),
            label: const Text(ExpandedStrings.httpSettings),
          ),
          if (_dirty) const Text(ExpandedStrings.saveToApply),
        ],
      ),
    ),
  );

  Widget _sourceDragProxy(
    Widget child,
    int index,
    Animation<double> animation,
  ) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) => Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: 4 * animation.value,
      borderRadius: BorderRadius.circular(8),
      child: child,
    ),
  );

  Widget _sourceDragHandle(SourceEntry entry, int index, {required bool busy}) {
    final enabled = !busy && !_filtered;
    final label = _filtered
        ? IkSourceWorkspaceStrings.dragOrderFiltered
        : busy
        ? IkSourceWorkspaceStrings.dragOrderBusy
        : IkSourceWorkspaceStrings.dragOrder;
    final handle = Tooltip(
      message: label,
      child: Semantics(
        label: '${entry.config.name} · $label',
        enabled: enabled,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.grab : SystemMouseCursors.basic,
          child: SizedBox.square(
            key: ValueKey('manager-reorder-${entry.id}'),
            dimension: 48,
            child: Icon(
              Icons.drag_indicator_rounded,
              size: 20,
              color: enabled
                  ? Theme.of(context).colorScheme.onSurfaceVariant
                  : Theme.of(context).disabledColor,
            ),
          ),
        ),
      ),
    );
    return enabled
        ? ReorderableDragStartListener(index: index, child: handle)
        : handle;
  }

  Widget _mobileSourceRow(SourceEntry entry, int index) => Padding(
    key: ValueKey(entry.id),
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(
      children: [
        if (widget.showReorderHandles)
          _sourceDragHandle(entry, index, busy: _operationBusy),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.showReorderHandles)
                Wrap(
                  spacing: 8,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _displayName(entry),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (_value.preferred?.id == entry.id)
                      Text(
                        IkSourceWorkspaceStrings.preferred,
                        style: Theme.of(context).textTheme.labelSmall
                            ?.copyWith(color: VideoTheme.textAccent(context)),
                      ),
                  ],
                )
              else
                Text(
                  _displayName(entry),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              const SizedBox(height: 4),
              Text(
                '${entry.config.sources.keys.map((key) => _platformNames[key] ?? key).join(' · ')} · ${entry.config.version}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Semantics(
          label: '${SourceStrings.enable}${entry.config.name}',
          child: Switch(
            key: ValueKey('manager-enabled-${entry.id}'),
            materialTapTargetSize: MaterialTapTargetSize.padded,
            value: entry.config.enabled,
            onChanged: _operationBusy || !_canUse(entry)
                ? null
                : (value) => setState(
                    () => _value = _value.replace(
                      entry.id,
                      entry.config.copyWith(enabled: value),
                    ),
                  ),
          ),
        ),
        IconButton(
          key: ValueKey('manager-mobile-entry-menu-${entry.id}'),
          tooltip: '${entry.config.name} · ${ExpandedStrings.more}',
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          onPressed: _operationBusy ? null : () => _mobileEntryMenu(entry),
          icon: const Icon(Icons.more_horiz),
        ),
      ],
    ),
  );

  Widget _mobilePage() {
    final theme = Theme.of(context);
    final entries = _visible;
    final notice = _message ?? widget.maintenanceNotice ?? widget.warning;
    return PopScope(
      canPop: _leaving || (!_dirty && !_busy),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _return();
      },
      child: Scaffold(
        key: const ValueKey('ik-mobile-source-page'),
        appBar: AppBar(
          title: const Text(ExpandedStrings.managerTitle),
          leading: BackButton(onPressed: _return),
          actions: [
            IconButton(
              key: const ValueKey('manager-mobile-add'),
              tooltip: IkSourceWorkspaceStrings.addSources,
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              onPressed: _operationBusy ? null : _mobileAdd,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              if (_operationBusy) const LinearProgressIndicator(),
              if (notice != null)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * .18,
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Text(notice, key: const ValueKey('manager-message')),
                  ),
                ),
              if (_operationBusy)
                TextButton(
                  onPressed: widget.backgroundBusy
                      ? widget.onCancelBackground
                      : () => _token?.cancel(),
                  child: const Text(ExpandedStrings.cancelOperation),
                ),
              Expanded(
                child: CustomScrollView(
                  key: const ValueKey('manager-scroll'),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              key: const ValueKey('manager-search'),
                              controller: _search,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                hintText: ExpandedStrings.searchName,
                                prefixIcon: const Icon(Icons.search),
                                border: const OutlineInputBorder(),
                                suffixIcon: _search.text.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: ExpandedStrings.clearSearch,
                                        onPressed: () =>
                                            setState(() => _search.clear()),
                                        icon: const Icon(Icons.clear),
                                      ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  key: const ValueKey(
                                    'manager-mobile-platform-filter',
                                  ),
                                  onPressed: _mobilePlatforms,
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(48, 36),
                                  ),
                                  icon: const Icon(Icons.keyboard_arrow_down),
                                  label: Text(_platformNames[_platform]!),
                                ),
                                OutlinedButton.icon(
                                  key: const ValueKey('manager-enabled-filter'),
                                  onPressed: () => setState(
                                    () => _enabledOnly = !_enabledOnly,
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(48, 36),
                                    backgroundColor: _enabledOnly
                                        ? theme.colorScheme.secondaryContainer
                                        : null,
                                  ),
                                  icon: Icon(
                                    _enabledOnly
                                        ? Icons.check
                                        : Icons.toggle_on_outlined,
                                  ),
                                  label: const Text(ExpandedStrings.enabled),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ListTile(
                              key: const ValueKey('manager-mobile-policy'),
                              contentPadding: EdgeInsets.zero,
                              title: const Text(ExpandedStrings.playPolicy),
                              subtitle: Text(
                                _value.sourceFirst
                                    ? SourceStrings.customFirst
                                    : ExpandedStrings.officialFirst,
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: _operationBusy ? null : _mobilePolicy,
                            ),
                            if (widget.updatePanel != null ||
                                widget.onCheckUpdates != null ||
                                widget.onBackgroundCheck != null)
                              ListTile(
                                key: const ValueKey(
                                  'manager-mobile-maintenance',
                                ),
                                contentPadding: EdgeInsets.zero,
                                title: const Text(
                                  IkSourceWorkspaceStrings.maintenance,
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => _mobileSheet(
                                  IkSourceWorkspaceStrings.maintenance,
                                  (_) => AnimatedBuilder(
                                    animation: _operationChanges,
                                    builder: (_, _) => SizedBox(
                                      height:
                                          MediaQuery.sizeOf(context).height *
                                          .65,
                                      child: _organizedUpdatesView(theme),
                                    ),
                                  ),
                                ),
                              ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 12,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  SourceStrings.sourceCount(
                                    _value.entries.length,
                                    _value.enabled.length,
                                  ),
                                  style: theme.textTheme.bodySmall,
                                ),
                                TextButton(
                                  key: const ValueKey('manager-inspect-all'),
                                  onPressed:
                                      _operationBusy || !entries.any(_canUse)
                                      ? null
                                      : () => _inspect(entries),
                                  child: const Text(
                                    ExpandedStrings.inspectList,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (entries.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            _value.entries.isEmpty
                                ? SourceStrings.empty
                                : ExpandedStrings.noMatches,
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        sliver: _sourceListSliver(
                          entries,
                          _mobileSourceRow,
                          reorderable: widget.showReorderHandles,
                          proxyDecorator: _sourceDragProxy,
                        ),
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 16)),
                  ],
                ),
              ),
              if (_dirty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Text(
                        ExpandedStrings.dirty,
                        style: theme.textTheme.bodySmall,
                      ),
                      FilledButton.icon(
                        key: const ValueKey('manager-save'),
                        onPressed: _operationBusy ? null : _save,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 36),
                        ),
                        icon: const Icon(Icons.save_outlined),
                        label: const Text(ExpandedStrings.saveSettings),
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

  @override
  Widget build(BuildContext context) {
    if (widget.mobileLayout) return _mobilePage();
    if (widget.modernWorkspace) return _modernWorkspacePage();
    if (widget.organizedLayout) return _organizedPage();
    if (widget.refinedLayout || widget.embedded) return _refinedPage();
    final entries = _visible;
    return PopScope(
      canPop:
          !(widget.modernPolicyMenu && _policyMenu.isOpen) &&
          (_leaving || (!_dirty && !_busy)),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _return();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text(ExpandedStrings.managerTitle),
          leading: BackButton(onPressed: _return),
          actions: [
            IconButton(
              tooltip: ExpandedStrings.httpSettings,
              onPressed: _busy || _dirty ? null : widget.onHttp,
              icon: const Icon(Icons.settings_ethernet),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: CustomScrollView(
                  key: const ValueKey('manager-scroll'),
                  slivers: [
                    SliverToBoxAdapter(
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  SourceStrings.sourceCount(
                                    _value.entries.length,
                                    _value.enabled.length,
                                  ),
                                ),
                                if (widget.warning != null)
                                  Text(widget.warning!),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _link,
                                        enabled: !_busy,
                                        keyboardType: TextInputType.url,
                                        decoration: const InputDecoration(
                                          labelText: ExpandedStrings.scriptLink,
                                          hintText: 'https://…/latest.js',
                                          isDense: true,
                                          border: OutlineInputBorder(),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    IconButton.filled(
                                      tooltip: ExpandedStrings.importLink,
                                      onPressed: _busy ? null : () => _import(),
                                      icon: const Icon(Icons.add_link),
                                    ),
                                  ],
                                ),
                                if (widget.modernPolicyMenu)
                                  _modernPolicy()
                                else
                                  ExpansionTile(
                                    tilePadding: EdgeInsets.zero,
                                    title: const Text(
                                      ExpandedStrings.playPolicy,
                                    ),
                                    subtitle: Text(
                                      '${_value.sourceFirst ? ExpandedStrings.sourceFirst : ExpandedStrings.officialFirst} · ${_value.highestQuality ? ExpandedStrings.highest : ExpandedStrings.fixed}',
                                    ),
                                    children: [
                                      TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => setState(
                                                () => _value = _value.copyWith(
                                                  autoSwitch: true,
                                                  sourceFirst: true,
                                                  highestQuality: true,
                                                ),
                                              ),
                                        child: const Text(
                                          SourceStrings.recommended,
                                        ),
                                      ),
                                      SwitchListTile(
                                        title: const Text(
                                          SourceStrings.autoSwitch,
                                        ),
                                        value: _value.autoSwitch,
                                        onChanged: _busy
                                            ? null
                                            : (value) => setState(
                                                () => _value = _value.copyWith(
                                                  autoSwitch: value,
                                                ),
                                              ),
                                      ),
                                      SwitchListTile(
                                        title: const Text(
                                          SourceStrings.sourceFirst,
                                        ),
                                        value: _value.sourceFirst,
                                        onChanged: _busy
                                            ? null
                                            : (value) => setState(
                                                () => _value = _value.copyWith(
                                                  sourceFirst: value,
                                                ),
                                              ),
                                      ),
                                      SwitchListTile(
                                        title: const Text(
                                          SourceStrings.highest,
                                        ),
                                        value: _value.highestQuality,
                                        onChanged: _busy
                                            ? null
                                            : (value) => setState(
                                                () => _value = _value.copyWith(
                                                  highestQuality: value,
                                                ),
                                              ),
                                      ),
                                    ],
                                  ),
                                TextField(
                                  key: const ValueKey('manager-search'),
                                  controller: _search,
                                  enabled: !_busy,
                                  onChanged: (_) => setState(() {}),
                                  decoration: InputDecoration(
                                    hintText: ExpandedStrings.searchName,
                                    isDense: true,
                                    prefixIcon: const Icon(Icons.search),
                                    suffixIcon: _search.text.isEmpty
                                        ? null
                                        : IconButton(
                                            tooltip:
                                                ExpandedStrings.clearSearch,
                                            onPressed: () =>
                                                setState(() => _search.clear()),
                                            icon: const Icon(Icons.clear),
                                          ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 2,
                                  children: [
                                    for (final entry in _platformNames.entries)
                                      ChoiceChip(
                                        key: ValueKey(
                                          'manager-platform-${entry.key}',
                                        ),
                                        label: Text(entry.value),
                                        selected: _platform == entry.key,
                                        onSelected: _busy
                                            ? null
                                            : (_) => setState(
                                                () => _platform = entry.key,
                                              ),
                                      ),
                                    FilterChip(
                                      label: const Text(
                                        ExpandedStrings.enabled,
                                      ),
                                      selected: _enabledOnly,
                                      onSelected: _busy
                                          ? null
                                          : (value) => setState(
                                              () => _enabledOnly = value,
                                            ),
                                    ),
                                  ],
                                ),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _filtered
                                          ? Text(
                                              ExpandedStrings.filterCount(
                                                entries.length,
                                              ),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall,
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                    TextButton(
                                      key: const ValueKey(
                                        'manager-inspect-all',
                                      ),
                                      onPressed: _busy || !entries.any(_canUse)
                                          ? null
                                          : () => _inspect(entries),
                                      child: const Text(
                                        ExpandedStrings.inspectList,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (_busy) const LinearProgressIndicator(),
                          if (_message != null)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 4,
                              ),
                              child: Text(
                                _message!,
                                key: const ValueKey('manager-message'),
                              ),
                            ),
                          if (_busy)
                            TextButton(
                              onPressed: () => _token?.cancel(),
                              child: const Text(
                                ExpandedStrings.cancelOperation,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (entries.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Text(
                            _value.entries.isEmpty
                                ? SourceStrings.empty
                                : ExpandedStrings.noMatches,
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        sliver: _sourceListSliver(entries, _row),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _dirty
                            ? ExpandedStrings.dirty
                            : ExpandedStrings.settingsSaved,
                      ),
                    ),
                    FilledButton.icon(
                      key: const ValueKey('manager-save'),
                      onPressed: _busy ? null : _save,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text(ExpandedStrings.saveSettings),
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

  Widget _refinedPage() {
    final entries = _visible;
    final body = LayoutBuilder(
      builder: (context, size) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: size.maxHeight * .48),
            child: SingleChildScrollView(child: _refinedToolbar()),
          ),
          const SizedBox(height: 12),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          if (_message != null)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: size.maxHeight * .18),
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 4),
                  child: Text(
                    _message!,
                    key: const ValueKey('manager-message'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            ),
          Expanded(
            child: CustomScrollView(
              key: const ValueKey('manager-scroll'),
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.catalogPanel != null) ...[
                        widget.catalogPanel!,
                        const SizedBox(height: 16),
                      ],
                      if (widget.warning != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            widget.warning!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      _refinedCard(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              IkSourceWorkspaceStrings.playbackPolicy,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            _modernPolicy(),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _refinedFilters(entries),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
                if (entries.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            _value.entries.isEmpty
                                ? IkSourceWorkspaceStrings.noSources
                                : ExpandedStrings.noMatches,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  _sourceListSliver(entries, _refinedRow),
                const SliverToBoxAdapter(child: SizedBox(height: 16)),
              ],
            ),
          ),
        ],
      ),
    );
    return PopScope(
      canPop:
          !_policyMenu.isOpen &&
          (_leaving || (!(_dirty && !widget.keepBackgroundDraft) && !_busy)),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _return();
      },
      child: widget.embedded
          ? body
          : Scaffold(
              appBar: AppBar(
                title: const Text(ExpandedStrings.managerTitle),
                leading: BackButton(onPressed: _return),
              ),
              body: SafeArea(
                child: Padding(padding: const EdgeInsets.all(20), child: body),
              ),
            ),
    );
  }

  Widget _refinedToolbar() {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    IkSourceWorkspaceStrings.title,
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    SourceStrings.sourceCount(
                      _value.entries.length,
                      _value.enabled.length,
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              key: const ValueKey('manager-save'),
              onPressed: _operationBusy ? null : _save,
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text(ExpandedStrings.saveSettings),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (widget.onCheckUpdates != null ||
                widget.onBackgroundCheck != null)
              OutlinedButton.icon(
                key: const ValueKey('manager-check-updates'),
                onPressed: _operationBusy
                    ? null
                    : widget.onBackgroundCheck == null
                    ? _checkUpdates
                    : () => unawaited(widget.onBackgroundCheck!(_value)),
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text(IkSourceWorkspaceStrings.checkUpdates),
              ),
            if (widget.onUpdateAll != null ||
                widget.onBackgroundUpdateAll != null)
              OutlinedButton.icon(
                key: const ValueKey('manager-update-all'),
                onPressed: _operationBusy
                    ? null
                    : widget.onBackgroundUpdateAll == null
                    ? _updateAll
                    : () => unawaited(widget.onBackgroundUpdateAll!(_value)),
                icon: const Icon(Icons.system_update_alt_rounded, size: 17),
                label: const Text(IkSourceWorkspaceStrings.updateAll),
              ),
            TextButton.icon(
              onPressed: _busy ? null : widget.onHttp,
              icon: const Icon(Icons.settings_ethernet_rounded, size: 17),
              label: const Text(ExpandedStrings.httpSettings),
            ),
            if (_operationBusy)
              TextButton.icon(
                onPressed: () {
                  _token?.cancel();
                  widget.onCancelBackground?.call();
                },
                icon: const Icon(Icons.close_rounded, size: 17),
                label: const Text(ExpandedStrings.cancelOperation),
              ),
            Text(
              widget.keepBackgroundDraft
                  ? widget.backgroundDirty
                        ? IkSourceWorkspaceStrings.pendingDraft
                        : ExpandedStrings.settingsSaved
                  : _dirty
                  ? ExpandedStrings.dirty
                  : ExpandedStrings.settingsSaved,
              style: theme.textTheme.bodySmall?.copyWith(
                color: _dirty
                    ? VideoTheme.textAccent(context)
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('manager-import-link'),
                controller: _link,
                enabled: !_operationBusy,
                keyboardType: TextInputType.url,
                onSubmitted: _operationBusy ? null : (_) => _import(),
                decoration: InputDecoration(
                  hintText: IkSourceWorkspaceStrings.scriptLink,
                  prefixIcon: const Icon(Icons.link_rounded, size: 19),
                  isDense: true,
                  filled: true,
                  fillColor: theme.colorScheme.surfaceContainerLow,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              key: const ValueKey('manager-import'),
              onPressed: _operationBusy ? null : () => _import(),
              child: const Text(IkSourceWorkspaceStrings.importLink),
            ),
          ],
        ),
      ],
    );
  }

  Widget _refinedCard(Widget child) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );

  Widget _refinedFilters(List<SourceEntry> entries) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('manager-search'),
          controller: _search,
          enabled: !_busy,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: ExpandedStrings.searchName,
            isDense: true,
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: ExpandedStrings.clearSearch,
                    onPressed: _busy
                        ? null
                        : () => setState(() => _search.clear()),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final entry in _platformNames.entries)
              TextButton(
                key: ValueKey('manager-platform-${entry.key}'),
                onPressed: _busy
                    ? null
                    : () => setState(() => _platform = entry.key),
                style: TextButton.styleFrom(
                  backgroundColor: _platform == entry.key
                      ? theme.colorScheme.primary.withValues(alpha: .09)
                      : Colors.transparent,
                  foregroundColor: _platform == entry.key
                      ? VideoTheme.textAccent(context)
                      : theme.colorScheme.onSurfaceVariant,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(entry.value),
              ),
            FilterChip(
              label: const Text(ExpandedStrings.enabled),
              selected: _enabledOnly,
              elevation: 0,
              pressElevation: 0,
              onSelected: _busy
                  ? null
                  : (value) => setState(() => _enabledOnly = value),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: _filtered
                  ? Text(
                      ExpandedStrings.filterCount(entries.length),
                      style: theme.textTheme.bodySmall,
                    )
                  : const SizedBox.shrink(),
            ),
            const SizedBox(width: 8),
            TextButton(
              key: const ValueKey('manager-inspect-all'),
              onPressed: _operationBusy || !entries.any(_canUse)
                  ? null
                  : () => _inspect(entries),
              child: const Text(ExpandedStrings.inspectList),
            ),
          ],
        ),
      ],
    );
  }

  Widget _organizedRow(SourceEntry entry, int index, ThemeData theme) {
    final expanded = _expandedSourceId == entry.id;
    final colors = theme.colorScheme;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final config = entry.config;
    return Padding(
      key: ValueKey(entry.id),
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (!_busy && !_filtered)
                  ReorderableDragStartListener(
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 10,
                      ),
                      child: Icon(
                        Icons.drag_indicator_rounded,
                        size: 16,
                        color: colors.outline,
                      ),
                    ),
                  )
                else
                  const SizedBox(width: 12),
                Expanded(
                  child: Semantics(
                    button: true,
                    expanded: expanded,
                    child: InkWell(
                      key: ValueKey('manager-entry-details-${entry.id}'),
                      onTap: () => setState(
                        () => _expandedSourceId = expanded ? null : entry.id,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        _displayName(entry),
                                        style: theme.textTheme.titleSmall,
                                      ),
                                      if (_value.preferred?.id == entry.id)
                                        Text(
                                          IkSourceWorkspaceStrings.preferred,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color: VideoTheme.textAccent(
                                                  context,
                                                ),
                                              ),
                                        ),
                                    ],
                                  ),
                                  Text(
                                    config.sources.keys
                                        .map(
                                          (key) => _platformNames[key] ?? key,
                                        )
                                        .join(' · '),
                                    style: secondary,
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              expanded
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                              size: 16,
                              color: colors.outline,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Switch.adaptive(
                  key: ValueKey('manager-enabled-${entry.id}'),
                  value: config.enabled,
                  onChanged: _busy || !_canUse(entry)
                      ? null
                      : (value) => setState(
                          () => _value = _value.replace(
                            entry.id,
                            config.copyWith(enabled: value),
                          ),
                        ),
                ),
                _refinedMenu(entry),
                const SizedBox(width: 4),
              ],
            ),
            if (expanded)
              Padding(
                padding: const EdgeInsets.fromLTRB(30, 0, 12, 10),
                child: Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: [
                    Text(
                      SourceStrings.version(config.version, false),
                      style: secondary,
                    ),
                    Text(_originLabel(config), style: secondary),
                    Text(
                      widget.updateStatus?.call(entry) ?? _status(entry),
                      style: secondary,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _refinedRow(SourceEntry entry, int index) {
    final theme = Theme.of(context);
    final updateStatus = widget.updateStatus?.call(entry);
    final preferred = _value.preferred?.id == entry.id;
    return Padding(
      key: ValueKey(entry.id),
      padding: const EdgeInsets.only(bottom: 8),
      child: _refinedCard(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        _displayName(entry),
                        style: theme.textTheme.titleSmall,
                      ),
                      if (preferred)
                        Text(
                          IkSourceWorkspaceStrings.preferred,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: VideoTheme.textAccent(context),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${entry.config.version} · ${entry.config.sources.keys.map((key) => _platformNames[key] ?? key).join(' / ')}',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    updateStatus ?? _status(entry),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _originLabel(entry.config),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Switch.adaptive(
                  key: ValueKey('manager-enabled-${entry.id}'),
                  value: entry.config.enabled,
                  onChanged: _busy || !_canUse(entry)
                      ? null
                      : (value) => setState(
                          () => _value = _value.replace(
                            entry.id,
                            entry.config.copyWith(enabled: value),
                          ),
                        ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!_busy && !_filtered)
                      ReorderableDragStartListener(
                        index: index,
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(Icons.drag_indicator_rounded, size: 19),
                        ),
                      ),
                    _refinedMenu(entry),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _refinedMenu(SourceEntry entry) => MenuAnchor(
    style: MenuStyle(
      elevation: const WidgetStatePropertyAll(8),
      padding: const WidgetStatePropertyAll(EdgeInsets.all(5)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    menuChildren: [
      _sourceMenuAction(
        entry,
        _SourceAction.prefer,
        ExpandedStrings.prefer,
        Icons.star_outline_rounded,
        enabled: entry.config.enabled && _canUse(entry),
      ),
      _sourceMenuAction(
        entry,
        _SourceAction.inspect,
        ExpandedStrings.inspect,
        Icons.fact_check_outlined,
        enabled: _canUse(entry),
      ),
      if (_canUpdate(entry) &&
          (widget.onUpdateEntry != null ||
              widget.onBackgroundUpdateEntry != null))
        _sourceMenuAction(
          entry,
          _SourceAction.update,
          IkSourceWorkspaceStrings.update,
          Icons.system_update_alt_rounded,
        ),
      _sourceMenuAction(
        entry,
        _SourceAction.downloads,
        ExpandedStrings.allowDownloads,
        Icons.download_outlined,
        enabled: _canUse(entry),
        selected: entry.config.allowForDownloads,
      ),
      const Divider(height: 10),
      _sourceMenuAction(
        entry,
        _SourceAction.up,
        ExpandedStrings.moveUp,
        Icons.arrow_upward_rounded,
        enabled: !_filtered && _canMove(entry, -1),
      ),
      _sourceMenuAction(
        entry,
        _SourceAction.down,
        ExpandedStrings.moveDown,
        Icons.arrow_downward_rounded,
        enabled: !_filtered && _canMove(entry, 1),
      ),
      const Divider(height: 10),
      _sourceMenuAction(
        entry,
        _SourceAction.remove,
        ExpandedStrings.deleteSource,
        Icons.delete_outline_rounded,
      ),
    ],
    builder: (context, controller, _) => IconButton(
      tooltip: ExpandedStrings.more,
      onPressed: _busy
          ? null
          : () => controller.isOpen ? controller.close() : controller.open(),
      icon: const Icon(Icons.more_horiz_rounded, size: 20),
    ),
  );

  Widget _sourceMenuAction(
    SourceEntry entry,
    _SourceAction action,
    String label,
    IconData icon, {
    bool enabled = true,
    bool selected = false,
  }) => MenuItemButton(
    onPressed:
        _busy ||
            !enabled ||
            (widget.backgroundBusy &&
                (action == _SourceAction.update ||
                    action == _SourceAction.inspect))
        ? null
        : () => _action(entry, action),
    leadingIcon: Icon(icon, size: 18),
    trailingIcon: selected ? const Icon(Icons.check_rounded, size: 17) : null,
    child: Text(label),
  );

  Widget _row(SourceEntry entry, int index) => Card(
    key: ValueKey(entry.id),
    margin: const EdgeInsets.symmetric(vertical: 4),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _displayName(entry),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(
                  ExpandedStrings.version(
                    entry.config.version,
                    _value.preferred?.id == entry.id,
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Text(
                  entry.config.sources.keys
                      .map((key) => _platformNames[key] ?? key)
                      .join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Text(
                  _status(entry),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Text(
                  entry.config.origin.host,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Column(
            children: [
              Switch(
                key: ValueKey('manager-enabled-${entry.id}'),
                value: entry.config.enabled,
                onChanged: _busy || !_canUse(entry)
                    ? null
                    : (value) => setState(
                        () => _value = _value.replace(
                          entry.id,
                          entry.config.copyWith(enabled: value),
                        ),
                      ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!_busy && !_filtered)
                    ReorderableDragStartListener(
                      index: index,
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(Icons.drag_handle, size: 20),
                      ),
                    ),
                  PopupMenuButton<_SourceAction>(
                    tooltip: ExpandedStrings.more,
                    enabled: !_busy,
                    onSelected: (action) => _action(entry, action),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: _SourceAction.prefer,
                        enabled: entry.config.enabled && _canUse(entry),
                        child: const Text(ExpandedStrings.prefer),
                      ),
                      PopupMenuItem(
                        value: _SourceAction.inspect,
                        enabled: _canUse(entry),
                        child: const Text(ExpandedStrings.inspect),
                      ),
                      if (_canUpdate(entry))
                        const PopupMenuItem(
                          value: _SourceAction.update,
                          child: Text(ExpandedStrings.update),
                        ),
                      CheckedPopupMenuItem(
                        value: _SourceAction.downloads,
                        checked: entry.config.allowForDownloads,
                        enabled: _canUse(entry),
                        child: const Text(ExpandedStrings.allowDownloads),
                      ),
                      PopupMenuItem(
                        value: _SourceAction.up,
                        enabled: !_filtered && _canMove(entry, -1),
                        child: const Text(ExpandedStrings.moveUp),
                      ),
                      PopupMenuItem(
                        value: _SourceAction.down,
                        enabled: !_filtered && _canMove(entry, 1),
                        child: const Text(ExpandedStrings.moveDown),
                      ),
                      const PopupMenuItem(
                        value: _SourceAction.remove,
                        child: Text(ExpandedStrings.deleteSource),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
