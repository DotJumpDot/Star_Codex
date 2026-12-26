import 'package:flutter/material.dart';

/// The app's popup-menu look (reworked 2026-12-27 after the user found the
/// first version off-style: "black green white line and it's big"):
///
/// - the app's own elevated-container tone (`surfaceContainerHighest` — the
///   same neutral grey as chips and the site-switch button), with NO accent
///   tint and NO outline. The stock M3 popup (`surfaceContainer`) is
///   invisible on the OLED black themes, which is why it is overridden.
/// - a moderate width (the stock menu hugs its labels; the first version was
///   250–320 wide and read as a big card),
/// - thin, inset, low-contrast separators between actions.
///
/// Shared by the detail ⋯ menu and the Offline series menu.
typedef PopupMenuLook = ({Color color, ShapeBorder shape});

PopupMenuLook styledPopupMenu(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return (
    color: scheme.surfaceContainerHighest,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
  );
}

const styledPopupMenuConstraints =
    BoxConstraints(minWidth: 196, maxWidth: 260);

/// Separator between two menu actions: a faint, inset hairline — never the
/// full-width bright line the stock divider draws on the OLED themes.
PopupMenuDivider styledMenuDivider(BuildContext context) => PopupMenuDivider(
      height: 7,
      indent: 16,
      endIndent: 16,
      color:
          Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.10),
    );
