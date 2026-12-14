import 'dart:math' as math;

import 'package:flutter/material.dart';

class SelectOption<T> {
  const SelectOption({
    required this.value,
    required this.label,
    this.enabled = true,
  });

  final T value;
  final String label;
  final bool enabled;
}

/// Controlled, keyboard-accessible select with a bounded native-style sheet.
class AppSelect<T> extends StatefulWidget {
  const AppSelect({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final T? value;
  final List<SelectOption<T>> items;
  final ValueChanged<T?>? onChanged;

  @override
  State<AppSelect<T>> createState() => _AppSelectState<T>();
}

class _AppSelectState<T> extends State<AppSelect<T>> {
  bool _open = false;

  Future<void> _pick() async {
    if (_open || widget.onChanged == null || widget.items.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _open = true);
    try {
      final selected = await showModalBottomSheet<SelectOption<T>>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: false,
        constraints: const BoxConstraints(maxWidth: 600),
        builder: (_) => _SelectSheet<T>(
          label: widget.label,
          value: widget.value,
          items: List.unmodifiable(widget.items),
        ),
      );
      if (!mounted || selected == null || selected.value == widget.value) {
        return;
      }
      if (widget.items.any(
        (item) => item.enabled && item.value == selected.value,
      )) {
        widget.onChanged?.call(selected.value);
      }
    } finally {
      if (mounted) setState(() => _open = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    String? selected;
    for (final item in widget.items) {
      if (item.value == widget.value) selected = item.label;
    }
    final enabled = widget.onChanged != null && widget.items.isNotEmpty;
    return Semantics(
      label: widget.label,
      value: selected ?? 'No selection',
      button: true,
      enabled: enabled,
      child: Material(
        color: enabled
            ? colors.surfaceContainerLow
            : colors.surfaceContainerLow.withValues(alpha: 0.5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: _open ? colors.primary : colors.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? _pick : null,
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.label, style: text.bodySmall),
                        const SizedBox(height: 3),
                        Text(
                          selected ?? 'Choose an option',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleSmall?.copyWith(
                            color: enabled
                                ? colors.onSurface
                                : colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Icon(
                    _open
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: enabled ? colors.primary : colors.onSurfaceVariant,
                    size: 22,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectSheet<T> extends StatefulWidget {
  const _SelectSheet({
    required this.label,
    required this.value,
    required this.items,
  });

  final String label;
  final T? value;
  final List<SelectOption<T>> items;

  @override
  State<_SelectSheet<T>> createState() => _SelectSheetState<T>();
}

class _SelectSheetState<T> extends State<_SelectSheet<T>> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  bool _keyboardDismissScheduled = false;

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final colors = Theme.of(context).colorScheme;
    final query = _search.text.trim().toLowerCase();
    final options = widget.items
        .where((item) => item.label.toLowerCase().contains(query))
        .toList();
    final searchable = widget.items.length >= 8;
    final bottom = math.max(media.viewInsets.bottom, media.padding.bottom);
    final available = math.max(
      0.0,
      media.size.height - bottom - media.padding.top,
    );
    final textScale = media.textScaler.scale(14) / 14;
    final minControls =
        (searchable ? 112.0 : 56.0) + math.max(0.0, textScale - 1) * 60;
    if (media.viewInsets.bottom > 0 && available < minControls + 24) {
      // A pinned heading, search and options cannot all fit above this keyboard.
      // Keep the query and dismiss the keyboard rather than overflow or shrink text.
      if (!_keyboardDismissScheduled) {
        _keyboardDismissScheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) FocusScope.of(context).unfocus();
        });
      }
      return Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: SizedBox(
          height: available,
          child: Center(
            child: TextButton.icon(
              onPressed: () => FocusScope.of(context).unfocus(),
              icon: const Icon(Icons.keyboard_hide_rounded),
              label: const Text('Hide keyboard'),
            ),
          ),
        ),
      );
    }
    _keyboardDismissScheduled = false;
    final compact = available < 240;
    // With a keyboard, use the available area so pinned controls leave list space.
    final height = math.min(
      440.0,
      media.viewInsets.bottom > 0 || compact ? available : available * 0.6,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: ConstrainedBox(
        key: const ValueKey('select-sheet'),
        constraints: BoxConstraints(
          minHeight: searchable ? height : 0,
          maxHeight: height,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!compact)
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 8),
                child: Center(
                  child: Container(
                    width: 32,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.outlineVariant,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                compact ? 4 : 0,
                8,
                compact ? 4 : 8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.label,
                      key: const ValueKey('select-heading'),
                      maxLines: compact ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: compact
                          ? Theme.of(context).textTheme.titleSmall
                          : Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close selection',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            if (searchable)
              Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, compact ? 8 : 12),
                child: TextField(
                  key: const ValueKey('select-search'),
                  controller: _search,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  style: compact
                      ? Theme.of(context).textTheme.bodyMedium
                      : null,
                  onSubmitted: (_) => FocusScope.of(context).unfocus(),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search options',
                    isDense: compact,
                    contentPadding: compact
                        ? const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          )
                        : null,
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () => setState(() => _search.clear()),
                            icon: const Icon(Icons.close_rounded),
                          ),
                  ),
                ),
              ),
            Flexible(
              child: Scrollbar(
                controller: _scroll,
                child: ListView.separated(
                  key: const ValueKey('select-options'),
                  controller: _scroll,
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                  itemCount: options.isEmpty ? 1 : options.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 4),
                  itemBuilder: (context, index) {
                    if (options.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('No matching options'),
                      );
                    }
                    final option = options[index];
                    final selected = option.value == widget.value;
                    return Material(
                      color: selected
                          ? colors.primaryContainer
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      child: ListTile(
                        enabled: option.enabled,
                        selected: selected,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        title: Text(option.label),
                        trailing: selected
                            ? Icon(Icons.check_rounded, color: colors.primary)
                            : null,
                        onTap: option.enabled
                            ? () => Navigator.of(context).pop(option)
                            : null,
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
