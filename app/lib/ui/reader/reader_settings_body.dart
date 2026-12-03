import 'package:flutter/material.dart';

import '../../core/i18n/i18n.dart';
import '../../core/theme/app_fonts.dart';
import 'reader_crop.dart';

/// Novel reader themes (doc 11 B): ขาว / น้ำตาลเหลือง (sepia) / ดำ. The
/// background color is further scaled by the `novel_bg_opacity` setting.
/// Since 2026-12-04 the novel reader also stores explicit
/// `novel_bg_color` / `novel_fg_color` values; these presets are only
/// their defaults.
const novelThemes = <String, ({Color bg, Color fg})>{
  'light': (bg: Colors.white, fg: Color(0xFF1A1B1F)),
  'sepia': (bg: Color(0xFFF5EDDC), fg: Color(0xFF5B4636)),
  'dark': (bg: Colors.black, fg: Color(0xFFE4E2E6)),
};

/// Novel-reader background swatches (user request 2026-12-04).
const novelBgSwatches = <Color>[
  Color(0xFF000000),
  Color(0xFF151515),
  Color(0xFF2A2A2A),
  Color(0xFFFFFFFF),
  Color(0xFFF5EDDC),
  Color(0xFFE7EFE3),
];

/// Novel-reader text-color swatches.
const novelFgSwatches = <Color>[
  Color(0xFFE4E2E6),
  Color(0xFFBDBDBD),
  Color(0xFF000000),
  Color(0xFF5B4636),
  Color(0xFF1E3A5F),
  Color(0xFF7B2D26),
];

/// Reader settings panel (doc 10 §6 + doc 11), rendered inside the
/// right-hand control drawer:
/// - shared: reader-mode override (persisted per series), prefetch ahead,
///   keep-screen-on, auto-next (gates the drag-to-continue pull), RTL
/// - novel only: font family, font size, line height, text color,
///   background color, background opacity
class ReaderSettingsBody extends StatefulWidget {
  const ReaderSettingsBody({
    super.key,
    required this.prefetchAhead,
    required this.keepAwake,
    required this.autoNext,
    required this.rtl,
    required this.onChanged,
    this.mode,
    this.onMode,
    this.novel = false,
    this.fontSize = 18,
    this.lineHeight = 1.7,
    this.novelTheme = 'dark',
    this.fontId = 'sarabun',
    this.bgColor = const Color(0xFF000000),
    this.fgColor = const Color(0xFFE4E2E6),
    this.bgOpacity = 1.0,
    this.onNovelChanged,
    this.crop,
    this.onCrop,
    this.onCropAuto,
    this.cropAutoBusy = false,
  });

  final int prefetchAhead;
  final bool keepAwake;
  final bool autoNext;
  final bool rtl;
  final void Function(int prefetch, bool awake, bool autoNext, bool rtl)
  onChanged;

  /// Current override: auto|webtoon|paged|novel (null hides the section).
  final String? mode;
  final ValueChanged<String>? onMode;

  final bool novel;
  final int fontSize;
  final double lineHeight;
  final String novelTheme;
  final String fontId;
  final Color bgColor;
  final Color fgColor;
  final double bgOpacity;
  final void Function(
    int font,
    double line,
    String fontId,
    Color bg,
    Color fg,
    double opacity,
  )?
  onNovelChanged;

  /// Webtoon-only screen-crop controls (letterboxed chapters). Non-null
  /// [crop] shows the section.
  final ReaderCrop? crop;
  final ValueChanged<ReaderCrop>? onCrop;
  final VoidCallback? onCropAuto;
  final bool cropAutoBusy;

  @override
  State<ReaderSettingsBody> createState() => _ReaderSettingsBodyState();
}

class _ReaderSettingsBodyState extends State<ReaderSettingsBody> {
  late int prefetch = widget.prefetchAhead;
  late bool awake = widget.keepAwake;
  late bool next = widget.autoNext;
  late bool rtlValue = widget.rtl;
  late int font = widget.fontSize;
  late double leading = widget.lineHeight;
  late String fontId = widget.fontId;
  late Color bg = widget.bgColor;
  late Color fg = widget.fgColor;
  late double opacity = widget.bgOpacity;
  String? mode;

  @override
  void initState() {
    super.initState();
    mode = widget.mode;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.onMode != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              t(context, 'reader.mode'),
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
          RadioGroup<String>(
            groupValue: mode,
            onChanged: (v) {
              if (v != null) widget.onMode!(v);
              setState(() => mode = v);
            },
            child: Column(
              children: [
                // A novel only has a text reader: offering the image modes
                // here used to brick the chapter (webtoon/paged load page
                // images a novel does not have — user report 2026-12-03).
                for (final m in widget.novel
                    ? const ['auto', 'novel']
                    : const ['auto', 'webtoon', 'paged', 'novel'])
                  RadioListTile<String>(
                    dense: true,
                    title: Text(t(context, 'reader.mode.$m')),
                    value: m,
                  ),
              ],
            ),
          ),
          const Divider(),
        ],
        SwitchListTile(
          dense: true,
          title: Text(t(context, 'reader.keep_awake')),
          value: awake,
          onChanged: (v) {
            setState(() => awake = v);
            widget.onChanged(prefetch, awake, next, rtlValue);
          },
        ),
        SwitchListTile(
          dense: true,
          title: Text(t(context, 'reader.auto_next')),
          subtitle: Text(
            t(context, 'reader.auto_next_hint'),
            style: Theme.of(context).textTheme.labelSmall,
          ),
          value: next,
          onChanged: (v) {
            setState(() => next = v);
            widget.onChanged(prefetch, awake, next, rtlValue);
          },
        ),
        SwitchListTile(
          dense: true,
          title: Text(t(context, 'reader.rtl')),
          value: rtlValue,
          onChanged: (v) {
            setState(() => rtlValue = v);
            widget.onChanged(prefetch, awake, next, rtlValue);
          },
        ),
        ListTile(
          dense: true,
          title: Text(t(context, 'reader.prefetch_ahead')),
          subtitle: Slider(
            min: 3,
            max: 12,
            divisions: 9,
            label: '$prefetch',
            value: prefetch.toDouble(),
            onChanged: (v) {
              setState(() => prefetch = v.round());
              widget.onChanged(prefetch, awake, next, rtlValue);
            },
          ),
          trailing: Text('$prefetch'),
        ),
        if (widget.crop != null && widget.onCrop != null) ...[
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              t(context, 'reader.crop.title'),
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(
              t(context, 'reader.crop.position_hint'),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          ListTile(
            dense: true,
            title: Text(t(context, 'reader.crop.zoom')),
            subtitle: Slider(
              min: 1.0,
              max: 3.0,
              divisions: 20,
              label: '${widget.crop!.zoom.toStringAsFixed(1)}×',
              value: widget.crop!.zoom.clamp(1.0, 3.0),
              onChanged: (v) => widget.onCrop!(
                ReaderCrop(zoom: v, cropX: widget.crop!.cropX),
              ),
            ),
            trailing: Text('${widget.crop!.zoom.toStringAsFixed(1)}×'),
          ),
          ListTile(
            dense: true,
            title: Text(t(context, 'reader.crop.position')),
            subtitle: Slider(
              min: 0.0,
              max: 1.0,
              divisions: 20,
              value: widget.crop!.cropX,
              label: widget.crop!.cropX < 0.33
                  ? t(context, 'reader.crop.position_left')
                  : widget.crop!.cropX > 0.67
                  ? t(context, 'reader.crop.position_right')
                  : t(context, 'reader.crop.position_center'),
              onChanged: widget.crop!.zoom > 1.01
                  ? (v) => widget.onCrop!(
                      ReaderCrop(zoom: widget.crop!.zoom, cropX: v),
                    )
                  : null,
            ),
            trailing: const Icon(Icons.swap_horiz, size: 18),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: widget.cropAutoBusy
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.crop_free, size: 18),
                    label: Text(t(context, 'reader.crop.auto')),
                    onPressed: widget.cropAutoBusy ? null : widget.onCropAuto,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextButton(
                    onPressed: widget.crop!.active
                        ? () => widget.onCrop!(const ReaderCrop())
                        : null,
                    child: Text(t(context, 'reader.crop.reset')),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (widget.novel) ...[
          const Divider(),
          ListTile(
            dense: true,
            title: Text(t(context, 'reader.novel.font_family')),
            subtitle: Text(fontById(fontId).name),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _pickNovelFont(context),
          ),
          ListTile(
            dense: true,
            title: Text(t(context, 'reader.novel.font')),
            subtitle: Slider(
              min: 14,
              max: 30,
              divisions: 16,
              label: '$font',
              value: font.toDouble(),
              onChanged: (v) {
                setState(() => font = v.round());
                _novelChanged();
              },
            ),
            trailing: Text('$font'),
          ),
          _NovelColorRow(
            label: t(context, 'reader.novel.text_color'),
            colors: novelFgSwatches,
            selected: fg,
            onPick: (c) {
              setState(() => fg = c);
              _novelChanged();
            },
          ),
          _NovelColorRow(
            label: t(context, 'reader.novel.bg_color'),
            colors: novelBgSwatches,
            selected: bg,
            onPick: (c) {
              setState(() => bg = c);
              _novelChanged();
            },
          ),
          ListTile(
            dense: true,
            title: Text(t(context, 'reader.novel.line_height')),
            subtitle: Slider(
              min: 1.4,
              max: 2.2,
              divisions: 8,
              label: leading.toStringAsFixed(1),
              value: leading,
              onChanged: (v) {
                setState(() => leading = double.parse(v.toStringAsFixed(1)));
                _novelChanged();
              },
            ),
            trailing: Text(leading.toStringAsFixed(1)),
          ),
          ListTile(
            dense: true,
            title: Text(t(context, 'reader.novel.bg_opacity')),
            subtitle: Slider(
              min: 0.3,
              max: 1.0,
              divisions: 14,
              label: '${(opacity * 100).round()}%',
              value: opacity,
              onChanged: (v) {
                setState(() => opacity = v);
                _novelChanged();
              },
            ),
            trailing: Text('${(opacity * 100).round()}%'),
          ),
        ],
      ],
    );
  }

  /// Novel-only font picker (user request 2026-12-04): the family is
  /// stored as `novel_font` and applied by the novel reader only.
  Future<void> _pickNovelFont(BuildContext context) async {
    final picked = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(t(dialogContext, 'reader.novel.font_family')),
        children: [
          for (final f in starFonts)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, f.id),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      f.name,
                      style: fontPreviewStyle(
                        f,
                        Theme.of(dialogContext).textTheme.titleMedium!,
                      ),
                    ),
                  ),
                  if (f.id == fontId)
                    Icon(Icons.check,
                        color: Theme.of(dialogContext).colorScheme.primary),
                ],
              ),
            ),
        ],
      ),
    );
    if (picked == null) return;
    setState(() => fontId = picked);
    _novelChanged();
  }

  void _novelChanged() =>
      widget.onNovelChanged?.call(font, leading, fontId, bg, fg, opacity);
}

/// One labelled row of color swatches for the novel reader (text color /
/// background color). Tapping a swatch picks it immediately.
class _NovelColorRow extends StatelessWidget {
  const _NovelColorRow({
    required this.label,
    required this.colors,
    required this.selected,
    required this.onPick,
  });

  final String label;
  final List<Color> colors;
  final Color selected;
  final ValueChanged<Color> onPick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              for (final c in colors)
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => onPick(c),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c,
                      border: Border.all(
                        color: c.toARGB32() == selected.toARGB32()
                            ? scheme.primary
                            : scheme.outlineVariant,
                        width: c.toARGB32() == selected.toARGB32() ? 3 : 1,
                      ),
                    ),
                    child: c.toARGB32() == selected.toARGB32()
                        ? Icon(
                            Icons.check,
                            size: 16,
                            color: ThemeData.estimateBrightnessForColor(c) ==
                                    Brightness.dark
                                ? Colors.white
                                : Colors.black,
                          )
                        : null,
                  ),
                ),
              // RGB picker (user request 2026-12-04): pick any color of
              // your own, at the rightmost end of the row.
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _pickColor(context),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const SweepGradient(
                      colors: [
                        Color(0xFFFF3B30),
                        Color(0xFFFFCC00),
                        Color(0xFF34C759),
                        Color(0xFF32ADE6),
                        Color(0xFF5856D6),
                        Color(0xFFAF52DE),
                        Color(0xFFFF3B30),
                      ],
                    ),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: const Icon(
                    Icons.colorize,
                    size: 15,
                    color: Colors.white,
                    shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// HSV picker for a color row (user request 2026-12-04 — the 2D
  /// saturation/value square + hue strip is easier than RGB sliders).
  /// No extra dependency.
  Future<void> _pickColor(BuildContext context) async {
    final picked = await showDialog<Color>(
      context: context,
      builder: (_) => _HsvColorDialog(initial: selected),
    );
    if (picked != null) onPick(picked);
  }
}

/// HSV color dialog: drag the square for saturation/value, the strip for
/// hue, or type a hex value. OK returns the picked color.
class _HsvColorDialog extends StatefulWidget {
  const _HsvColorDialog({required this.initial});

  final Color initial;

  @override
  State<_HsvColorDialog> createState() => _HsvColorDialogState();
}

class _HsvColorDialogState extends State<_HsvColorDialog> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initial);
  late final TextEditingController _hex =
      TextEditingController(text: _hexOf(widget.initial));

  static String _hexOf(Color c) =>
      '#${c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

  Color get _color => _hsv.toColor();

  void _apply(HSVColor v) {
    setState(() => _hsv = v);
    _hex.text = _hexOf(v.toColor());
  }

  void _typeHex(String raw) {
    final s = raw.replaceAll('#', '').trim();
    if (s.length != 6) return;
    final v = int.tryParse(s, radix: 16);
    if (v == null) return;
    setState(() => _hsv = HSVColor.fromColor(Color(0xFF000000 | v)));
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(t(context, 'reader.novel.custom_color')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _svSquare(scheme),
          const SizedBox(height: 12),
          _hueStrip(),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _color,
                  border: Border.all(color: scheme.outlineVariant),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _hex,
                  decoration: const InputDecoration(
                    labelText: 'HEX',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: _typeHex,
                ),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t(context, 'common.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _color),
          child: Text(t(context, 'common.ok')),
        ),
      ],
    );
  }

  /// 2D saturation (x) / value (y) square: white → hue horizontally, then
  /// transparent → black downwards — the standard HSV field.
  Widget _svSquare(ColorScheme scheme) {
    const height = 200.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        void handle(Offset p) {
          final s = (p.dx / width).clamp(0.0, 1.0);
          final v = 1 - (p.dy / height).clamp(0.0, 1.0);
          _apply(_hsv.withSaturation(s).withValue(v));
        }

        return GestureDetector(
          onPanDown: (d) => handle(d.localPosition),
          onPanUpdate: (d) => handle(d.localPosition),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: width,
              height: height,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ColoredBox(
                      color: HSVColor.fromAHSV(1, _hsv.hue, 1, 1).toColor(),
                    ),
                  ),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Colors.white, Colors.transparent],
                        ),
                      ),
                    ),
                  ),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.black],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: _hsv.saturation * width - 10,
                    top: (1 - _hsv.value) * height - 10,
                    child: IgnorePointer(
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                          boxShadow: const [
                            BoxShadow(color: Colors.black45, blurRadius: 4),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Full-spectrum hue strip with a draggable thumb.
  Widget _hueStrip() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        void handle(Offset p) {
          final hue = (p.dx / width).clamp(0.0, 1.0) * 360;
          _apply(_hsv.withHue(hue >= 360 ? 359.999 : hue));
        }

        return GestureDetector(
          onPanDown: (d) => handle(d.localPosition),
          onPanUpdate: (d) => handle(d.localPosition),
          child: SizedBox(
            width: width,
            height: 26,
            child: Stack(
              children: [
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      gradient: const LinearGradient(
                        colors: [
                          Color(0xFFFF0000),
                          Color(0xFFFFFF00),
                          Color(0xFF00FF00),
                          Color(0xFF00FFFF),
                          Color(0xFF0000FF),
                          Color(0xFFFF00FF),
                          Color(0xFFFF0000),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: (_hsv.hue / 360).clamp(0.0, 1.0) * width - 11,
                  top: 2,
                  child: IgnorePointer(
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _color,
                        border: Border.all(color: Colors.white, width: 2),
                        boxShadow: const [
                          BoxShadow(color: Colors.black45, blurRadius: 3),
                        ],
                      ),
                    ),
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

