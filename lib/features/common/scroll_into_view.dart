import 'package:material_ui/material_ui.dart';

/// Scrolls its child into view when it first appears.
///
/// For an error that shows up in the answer to a tap: the content grows below
/// the fold of the scroll view the user is in, and nothing says it is there.
/// Mount it only while there is something to show; a new mount is a new
/// scroll, a rebuild is not.
class ScrollIntoView extends StatefulWidget {
  const ScrollIntoView({super.key, required this.child});

  final Widget child;

  @override
  State<ScrollIntoView> createState() => _ScrollIntoViewState();
}

class _ScrollIntoViewState extends State<ScrollIntoView> {
  @override
  void initState() {
    super.initState();
    // After the frame: the scroll extent does not include this child yet.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.ensureVisible(context);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
