import 'package:material_ui/material_ui.dart'
    show FloatingActionButton, kFloatingActionButtonMargin;
import 'package:flutter/widgets.dart';

/// Layout helpers for adapting the (single-column, portrait-first) design to
/// wider viewports — phone landscape and tablets — so horizontal space is used
/// instead of stretching one column edge-to-edge.

/// Max width for a centered full-screen content column (e.g. Settings), so its
/// rows stay readable in landscape instead of running the whole width.
const double kContentMaxWidth = 760;

/// Bottom padding for a scroll view under a floating action button, so its last
/// card can scroll fully above the button instead of ending behind it.
double fabScrollClearance(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom +
    _fabSize +
    kFloatingActionButtonMargin +
    16;

/// A regular [FloatingActionButton]'s diameter; Material exports no constant.
const double _fabSize = 56;
