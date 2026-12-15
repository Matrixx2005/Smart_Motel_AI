import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

const _viewType = 'auth-tunnel-square-cross';
bool _viewRegistered = false;

void _registerTunnelView() {
  if (_viewRegistered) return;
  ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
    final element = web.document.createElement('div') as web.HTMLDivElement;
    element.className = 'auth-tunnel-host';
    element.style
      ..setProperty('width', '100%')
      ..setProperty('height', '100%')
      ..setProperty('position', 'relative')
      ..setProperty('overflow', 'hidden')
      ..setProperty('pointer-events', 'none');
    return element;
  });
  _viewRegistered = true;
}

class AuthTunnelScene extends StatelessWidget {
  const AuthTunnelScene({super.key});

  @override
  Widget build(BuildContext context) {
    _registerTunnelView();
    return const HtmlElementView(viewType: _viewType);
  }
}
