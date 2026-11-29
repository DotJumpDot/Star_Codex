import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/i18n/i18n.dart';
import '../../core/providers.dart';
import '../../data/repo/series_repo.dart';
import '../../data/storage/image_pipeline.dart';
import '../browse/cover_thumb.dart';

/// Fullscreen cover viewer for the detail hero (user request 2026-11-30):
/// tap the title picture → black fullscreen sheet with the cover.
///
/// Source ladder mirrors DetailCover: the series' cached blob (if any)
/// shows INSTANTLY — the viewer opens with something, offline included —
/// while a background walk upgrades to the sharpest bytes available
/// (`coverCandidates(fullSizeFirst: true)`: the un-suffixed WP original
/// first, then the thumbnail, then sibling sites' covers). The image
/// swaps in with a short fade when the upgrade lands.
///
/// Gestures: pinch to zoom (max 4×), double-tap toggles 2.5× anchored at
/// the tap point, single tap or ✕ closes.
Future<void> showCoverViewer(BuildContext context, SeriesDetailVm vm) {
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black,
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (_, _, _) => CoverViewer(vm: vm),
    transitionBuilder: (context, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

class CoverViewer extends ConsumerStatefulWidget {
  const CoverViewer({super.key, required this.vm});

  final SeriesDetailVm vm;

  @override
  ConsumerState<CoverViewer> createState() => _CoverViewerState();
}

class _CoverViewerState extends ConsumerState<CoverViewer> {
  final _transform = TransformationController();
  File? _instant;
  PageResult? _sharp;
  bool _walkDone = false;
  bool _zoomed = false;
  Offset? _doubleTapAt;

  @override
  void initState() {
    super.initState();
    final hash = widget.vm.series.coverHash;
    if (hash != null) {
      // Instant layer: the blob the hero already showed (null = evicted).
      ref.read(blobStoreProvider).blobRow(hash).then((row) {
        if (!mounted || row == null) return;
        final dir = ref.read(libraryDirProvider);
        setState(() => _instant = File(p.join(dir.path, row.path)));
      });
    }
    _loadSharpest().then((result) {
      if (!mounted) return;
      setState(() {
        _sharp = result;
        _walkDone = true;
      });
    });
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  /// Same primary/fallback ladder as DetailCover._fallback (primary pair,
  /// else the first sibling promoted to primary) but full-size first —
  /// the viewer wants the sharpest bytes, not the fastest.
  List<(String, String)> _candidates() {
    final vm = widget.vm;
    final sources = ref.read(sourcesProvider);
    String refererFor(String sourceId) =>
        sources.where((s) => s.id == sourceId).firstOrNull?.referer ?? '';
    final fallbacks = <(String, String)>[
      for (final l in vm.links)
        if (l.coverUrl != null && l.coverUrl != vm.coverUrl)
          (l.coverUrl!, refererFor(l.sourceId)),
    ];
    if (vm.coverUrl != null && vm.coverReferer != null) {
      return coverCandidates(
        url: vm.coverUrl!,
        referer: vm.coverReferer!,
        fallbacks: fallbacks,
        fullSizeFirst: true,
      );
    }
    if (fallbacks.isNotEmpty) {
      return coverCandidates(
        url: fallbacks.first.$1,
        referer: fallbacks.first.$2,
        fallbacks: fallbacks.skip(1).toList(),
        fullSizeFirst: true,
      );
    }
    return const [];
  }

  Future<PageResult?> _loadSharpest() async {
    final cache = ref.read(coverCacheProvider);
    final pipeline = ref.read(imagePipelineProvider);
    for (final (u, r) in _candidates()) {
      final result = await cache.get(u, r, pipeline);
      if (result != null) return result;
    }
    return null;
  }

  void _toggleZoom() {
    if (_zoomed) {
      _transform.value = Matrix4.identity();
      _zoomed = false;
      return;
    }
    // Anchor in the detector's LOCAL space — TransformationController
    // transforms in the InteractiveViewer's box coordinates, and the
    // detector fills exactly that box (Positioned.fill), so
    // localPosition maps 1:1 (globalPosition would be wrong the moment
    // the dialog ever sits inside a nested/offset navigator).
    final size = context.size;
    final anchor = _doubleTapAt ??
        (size == null
            ? Offset.zero
            : Offset(size.width / 2, size.height / 2));
    // Zoom anchored at the tap point: T(a)·S·T(-a). translate/scale are
    // deprecated on vector_math 2.4 (Flutter 3.47) — use the explicit
    // double forms.
    _transform.value = Matrix4.identity()
      ..translateByDouble(anchor.dx, anchor.dy, 0, 1)
      ..scaleByDouble(2.5, 2.5, 1, 1)
      ..translateByDouble(-anchor.dx, -anchor.dy, 0, 1);
    _zoomed = true;
  }

  @override
  Widget build(BuildContext context) {
    final dir = ref.watch(libraryDirProvider);
    final sharpPath = _sharp?.path;
    final file = sharpPath != null
        ? File(p.join(dir.path, sharpPath))
        : _instant;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // White status-bar icons over the black sheet (the detail screen's
      // theme style is restored automatically when the dialog pops).
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            // Tap/double-tap detector wraps ONLY the image area — an
            // ancestor detector with onDoubleTap registered swallows
            // nested buttons' taps in the gesture arena (the ✕'s
            // onPressed never fired with it as a parent, widget-test
            // QA 2026-11-30), so the button stays a SIBLING above it.
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).maybePop(),
                onDoubleTapDown: (d) => _doubleTapAt = d.localPosition,
                onDoubleTap: _toggleZoom,
                child: file != null
                    ? _zoomableImage(context, file)
                    : _status(context, failed: _walkDone),
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: SafeArea(
                child: IconButton(
                  tooltip: t(context, 'detail.cover_close'),
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _zoomableImage(BuildContext context, File file) {
    return InteractiveViewer(
      transformationController: _transform,
      maxScale: 4,
      onInteractionEnd: (_) =>
          _zoomed = _transform.value.getMaxScaleOnAxis() > 1.01,
      child: AnimatedSwitcher(
        // Cross-fade when the sharp walk lands on a different file than
        // the instant blob — a hard cut reads as a flicker.
        duration: const Duration(milliseconds: 220),
        child: Image.file(
          key: ValueKey(file.path),
          file,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => _status(context, failed: true),
        ),
      ),
    );
  }

  Widget _status(BuildContext context, {required bool failed}) => Center(
        child: failed
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.image_not_supported_outlined,
                    color: Colors.white54,
                    size: 40,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    t(context, 'detail.cover_failed'),
                    style: const TextStyle(color: Colors.white70),
                  ),
                ],
              )
            : const CircularProgressIndicator(color: Colors.white),
      );
}
