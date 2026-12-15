import 'package:flutter/material.dart';

/// Replays a short entrance on navigation while retaining the router subtree.
class WorkspacePageTransition extends StatefulWidget {
  const WorkspacePageTransition(
      {super.key, required this.path, required this.child});

  final String path;
  final Widget child;

  @override
  State<WorkspacePageTransition> createState() =>
      _WorkspacePageTransitionState();
}

class _WorkspacePageTransitionState extends State<WorkspacePageTransition>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );
  late final _curve =
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
  late final _position =
      Tween(begin: const Offset(0, .012), end: Offset.zero).animate(_curve);

  @override
  void didUpdateWidget(WorkspacePageTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.path != oldWidget.path &&
        !MediaQuery.disableAnimationsOf(context)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _controller.value = 1;
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _curve,
        child: SlideTransition(position: _position, child: widget.child),
      );
}

/// Subtle depth feedback for existing cards without adding a tap target.
class WorkspaceHover extends StatefulWidget {
  const WorkspaceHover({super.key, required this.child});

  final Widget child;

  @override
  State<WorkspaceHover> createState() => _WorkspaceHoverState();
}

class _WorkspaceHoverState extends State<WorkspaceHover> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 170),
        curve: Curves.easeOutCubic,
        transform:
            Matrix4.translationValues(0, _hovered && !reduced ? -2 : 0, 0),
        child: widget.child,
      ),
    );
  }
}
