import 'package:flutter/material.dart';

/// The app's popup-menu look (user request 2026-12-11): a tinted, outlined
/// panel that stands out from the page — the stock M3 popup sat one subtle
/// tone off the OLED background and read as the same black panel — and
/// wide enough for Thai labels. Shared by the detail ⋯ menu and the
/// Offline series menu.
typedef PopupMenuLook = ({Color color, ShapeBorder shape});

PopupMenuLook styledPopupMenu(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return (
    color: Color.alphaBlend(
      scheme.primary.withValues(alpha: 0.10),
      scheme.surfaceContainerHighest,
    ),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: scheme.outline),
    ),
  );
}

const styledPopupMenuConstraints =
    BoxConstraints(minWidth: 250, maxWidth: 320);
