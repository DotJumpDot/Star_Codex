import 'package:flutter/material.dart';

/// Horizontal padding shared by the filter sheet's sections and the cloud.
const double filterSheetPadding = 16;

/// Lazily-built tag cloud for the Browse filter sheet (user report
/// 2026-12-03: the sheet opened laggy — it built one `FilterChip` per
/// stored tag name inside a non-lazy `Wrap`, so hundreds of chips were
/// constructed and laid out synchronously at open and again on every
/// toggle).
///
/// Chips are pre-measured with a `TextPainter` and greedily packed into
/// rows; the rows are emitted by a `ListView.builder`, so only the rows
/// inside the (bounded) viewport + cache extent are ever built. Rows are
/// laid out with a `Wrap`, so a font that loads a hair wider than measured
/// wraps the last chip to a new line instead of overflowing.
class TagCloud extends StatefulWidget {
  const TagCloud({
    super.key,
    required this.names,
    required this.selected,
    required this.onToggle,
    this.padding = const EdgeInsets.fromLTRB(filterSheetPadding, 10, 0, 16),
  });

  /// Names in display order (the sheet pins selected tags first). Only
  /// the rows holding them are built — the list itself may be long.
  final List<String> names;
  final Set<String> selected;
  final void Function(String name, bool on) onToggle;

  /// Inner list padding. The filter sheet's inline tag section passes
  /// zero horizontal padding because the surrounding scroll already
  /// supplies it.
  final EdgeInsets padding;

  @override
  State<TagCloud> createState() => _TagCloudState();
}

class _TagCloudState extends State<TagCloud> {
  /// Chip width per name for the current text style + text scale — keyed
  /// by name only, cleared wholesale whenever either changes.
  Map<String, double> _widths = {};
  TextStyle? _widthsStyle;
  TextScaler? _widthsScaler;

  static const _gap = 8.0;

  double _chipWidth(String name, TextStyle style, TextScaler scaler) {
    if (!identical(_widthsStyle, style) || _widthsScaler != scaler) {
      _widths = {};
      _widthsStyle = style;
      _widthsScaler = scaler;
    }
    return _widths[name] ??= () {
      final painter = TextPainter(
        text: TextSpan(text: name, style: style),
        textScaler: scaler,
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      // Label + horizontal padding + the 1 dp outline.
      return painter.width + TagChip.horizontalPadding * 2 + 2;
    }();
  }

  List<List<String>> _pack(
    List<String> names,
    double maxWidth,
    TextStyle style,
    TextScaler scaler,
  ) {
    final rows = <List<String>>[];
    var row = <String>[];
    var used = 0.0;
    for (final name in names) {
      final w = _chipWidth(name, style, scaler);
      if (row.isNotEmpty && used + _gap + w > maxWidth) {
        rows.add(row);
        row = <String>[];
        used = 0;
      }
      used += (row.isEmpty ? 0 : _gap) + w;
      row.add(name);
    }
    if (row.isNotEmpty) rows.add(row);
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final style = TagChip.labelStyle(Theme.of(context));
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - widget.padding.horizontal;
        final rows = _pack(widget.names, width, style, scaler);
        return ListView.builder(
          padding: widget.padding,
          itemCount: rows.length,
          itemBuilder: (context, i) => Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : _gap),
            child: Wrap(
              spacing: _gap,
              runSpacing: _gap,
              children: [
                for (final name in rows[i])
                  TagChip(
                    label: name,
                    selected: widget.selected.contains(name),
                    // A single name wider than the pane ellipsizes rather
                    // than overflowing its row.
                    maxWidth: width,
                    onTap: () => widget.onToggle(
                      name,
                      !widget.selected.contains(name),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// One toggle pill. A plain Material + InkWell (not `FilterChip`): the
/// Material chip builds ink features, semantics, tooltips and an avatar
/// slot per instance, which is what made hundreds of them slow.
class TagChip extends StatelessWidget {
  const TagChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.maxWidth = double.infinity,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final double maxWidth;

  static const double horizontalPadding = 12;

  /// The one style both the painter and the painted label use. Never
  /// null — the measurement needs a concrete style.
  static TextStyle labelStyle(ThemeData theme) =>
      theme.textTheme.labelLarge ?? const TextStyle();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textStyle = labelStyle(Theme.of(context)).copyWith(
      color: selected
          ? scheme.onSecondaryContainer
          : scheme.onSurfaceVariant,
      fontWeight: selected ? FontWeight.w600 : null,
    );
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? scheme.secondaryContainer : scheme.outlineVariant,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: 6,
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textStyle,
            ),
          ),
        ),
      ),
    );
  }
}
