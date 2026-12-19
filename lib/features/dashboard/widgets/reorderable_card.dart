import 'package:app_diagnostics/app_diagnostics.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/layout/responsive.dart';
import '../../../core/theme/dash_theme.dart';
import '../../../l10n/app_localizations.dart';
import '../../../providers.dart';

/// A dashboard card that is picked up by holding it and dropped onto another,
/// whose place it takes.
class ReorderableCard extends StatefulWidget {
  const ReorderableCard({
    super.key,
    required this.chart,
    required this.index,
    required this.onDrop,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.playHint,
    required this.onHintPlayed,
    required this.child,
  });

  final DashboardChart chart;

  /// Its place in the order, for a screen reader: two columns would otherwise be
  /// read one after the other, and "move up" would not match what was heard.
  final int index;
  final ValueChanged<DashboardChart> onDrop;

  /// The screen reader's way to reorder; null at the ends of the list.
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  /// Act out one hold and drag over this card, to show how cards are moved.
  /// Turning it off cuts a running one short.
  final bool playHint;
  final VoidCallback onHintPlayed;
  final Widget child;

  @override
  State<ReorderableCard> createState() => _ReorderableCardState();
}

class _ReorderableCardState extends State<ReorderableCard>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  static const double _hintTravel = 120;

  final _hintOverlay = OverlayPortalController();
  final _hintLink = LayerLink();
  AnimationController? _hint;
  EdgeDraggingAutoScroller? _scroller;
  Offset _finger = Offset.zero;
  bool _dragging = false;

  // Auto-scrolling can carry the dragged card out of view, and a disposed one
  // gets no drag callbacks, so nothing would stop the scroll.
  @override
  bool get wantKeepAlive => _dragging;

  @override
  void initState() {
    super.initState();
    if (widget.playHint) _scheduleHint();
  }

  void _scheduleHint() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.playHint || _hint != null) return;
      final hint = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 3600),
      );
      setState(() => _hint = hint);
      _hintOverlay.show();
      // Completes only if it runs to the end, not when cut short.
      hint.forward().then((_) => widget.onHintPlayed());
    });
  }

  @override
  void didUpdateWidget(ReorderableCard old) {
    super.didUpdateWidget(old);
    if (widget.playHint) {
      // Animations can be switched back on while the dashboard is open.
      if (!old.playHint) _scheduleHint();
      return;
    }
    // The overlay stays shown, and empty: it cannot be hidden during a build.
    _hint?.dispose();
    _hint = null;
  }

  double get _lift => _phase(0.35, 0.45) - _phase(0.92, 1);

  // Forgotten as well as stopped: the step in flight still calls [_autoScroll]
  // when it lands, which would start the scroller again.
  void _stopScroll() {
    _scroller?.stopAutoScroll();
    _scroller = null;
  }

  @override
  void dispose() {
    _stopScroll();
    _hint?.dispose();
    super.dispose();
  }

  void _setDragging(bool dragging) {
    if (!dragging) _stopScroll();
    if (!mounted) return;
    setState(() => _dragging = dragging);
    updateKeepAlive();
  }

  // The scroller only goes as far as the rect it was given reaches, so it is
  // asked again after every step. shortcut: the card under a finger that stays
  // still is not re-read while the list scrolls; the next move updates it.
  void _autoScroll() => _scroller?.startAutoScrollIfNecessary(
    Rect.fromCenter(center: _finger, width: 1, height: 96),
  );

  /// The card off the page: opaque, since its own fill is see-through.
  Widget _lifted(Widget child, double amount) {
    final t = DashTokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: t.brand
            .surfacesOf(t.brightness)
            .middle
            .withValues(alpha: amount),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4 * amount),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }

  /// How far into the [begin]..[end] part of the hint [hint] is, 0 to 1.
  double _phase(double begin, double end) => Interval(
    begin,
    end,
    curve: Curves.easeInOut,
  ).transform(_hint?.value ?? 0);

  /// The card itself, faded while its stand-in above it is being moved. Wrapped
  /// the same way with and without a hint, so the chart keeps its state.
  Widget _slot() => AnimatedBuilder(
    animation: _hint ?? kAlwaysDismissedAnimation,
    child: widget.child,
    builder: (context, child) =>
        Opacity(opacity: _lift > 0 ? 0.3 : 1, child: child),
  );

  /// The stand-in: a finger holds it, it lifts, travels towards the next card
  /// and returns. Drawn in the overlay so it passes over its neighbours.
  Widget _hintStandIn(double width) {
    final hint = _hint;
    if (hint == null) return const SizedBox.shrink();
    final towards = responsiveColumns(MediaQuery.sizeOf(context).width) == 1
        ? const Offset(0, _hintTravel)
        : const Offset(_hintTravel, 0);
    final t = DashTokens.of(context);
    final label = AppLocalizations.of(context).dashDragHint;
    // Unbounded in height, like the list the card came from: bounded by the
    // overlay, the card would stretch to the whole screen.
    return OverflowBox(
      alignment: Alignment.topLeft,
      minWidth: 0,
      minHeight: 0,
      maxHeight: double.infinity,
      child: CompositedTransformFollower(
        link: _hintLink,
        showWhenUnlinked: false,
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: Material(
              type: MaterialType.transparency,
              child: SizedBox(
                width: width,
                child: AnimatedBuilder(
                  animation: hint,
                  builder: (context, _) {
                    final lift = _lift;
                    final travel = _phase(0.45, 0.63) - _phase(0.75, 0.92);
                    return Transform.translate(
                      offset: towards * travel,
                      child: Stack(
                        children: [
                          // Until it lifts, only gives the cue its size: two
                          // see-through cards on top of each other look lit.
                          Opacity(
                            opacity: lift > 0 ? 1 : 0,
                            child: _lifted(widget.child, lift),
                          ),
                          if (hint.value > 0.08)
                            Positioned.fill(
                              child: _hintCue(
                                t,
                                width,
                                label,
                                held: _phase(0.08, 0.35),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The finger, the ring that fills while it holds, and the words for it.
  Widget _hintCue(
    DashTokens t,
    double width,
    String label, {
    required double held,
  }) {
    return Center(
      // Large text must not overflow a short card.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: width - 32,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 72,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      value: held,
                      strokeWidth: 4,
                      color: t.accent,
                    ),
                    Icon(Icons.touch_app, size: 44, color: t.textPrimary),
                  ],
                ),
              ),
              const SizedBox(height: DashSpace.sm),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: t.accent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: DashSpace.lg,
                    vertical: DashSpace.sm,
                  ),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: DashTokens.fontUi,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: t.brand.onAccent,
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

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final labels = WidgetsLocalizations.of(context);
    final card = Semantics(
      container: true,
      customSemanticsActions: {
        CustomSemanticsAction(label: labels.reorderItemUp): ?widget.onMoveUp,
        CustomSemanticsAction(label: labels.reorderItemDown):
            ?widget.onMoveDown,
      },
      child: LayoutBuilder(
        builder: (context, constraints) => DragTarget<DashboardChart>(
          onWillAcceptWithDetails: (d) => d.data != widget.chart,
          onAcceptWithDetails: (d) => widget.onDrop(d.data),
          builder: (context, candidates, _) => LongPressDraggable(
            data: widget.chart,
            maxSimultaneousDrags: 1,
            onDragStarted: () {
              _scroller = EdgeDraggingAutoScroller(
                Scrollable.of(context),
                onScrollViewScrolled: _autoScroll,
                velocityScalar: 20,
              );
              _setDragging(true);
            },
            onDragUpdate: (d) {
              _finger = d.globalPosition;
              _autoScroll();
            },
            onDragEnd: (_) => _setDragging(false),
            feedback: SizedBox(
              width: constraints.maxWidth,
              child: Material(
                type: MaterialType.transparency,
                child: _lifted(widget.child, 1),
              ),
            ),
            childWhenDragging: Opacity(opacity: 0.3, child: widget.child),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: candidates.isEmpty
                    ? null
                    : Border.all(
                        color: DashTokens.of(context).accent,
                        width: 2,
                      ),
              ),
              child: OverlayPortal(
                controller: _hintOverlay,
                overlayChildBuilder: (_) => _hintStandIn(constraints.maxWidth),
                child: CompositedTransformTarget(
                  link: _hintLink,
                  child: _slot(),
                ),
              ),
            ),
          ),
        ),
      ),
    ).tagged('dashboard.card');
    // Outside the tag, whose node is the one the cards are sorted among.
    return Semantics(
      container: true,
      sortKey: OrdinalSortKey(widget.index.toDouble()),
      child: card,
    );
  }
}
