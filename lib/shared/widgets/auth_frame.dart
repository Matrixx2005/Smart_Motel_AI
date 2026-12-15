import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'auth_neural_scene.dart';
import 'auth_tunnel_scene.dart';

/// Shared public authentication shell for owners and tenants.
class AuthFrame extends StatelessWidget {
  const AuthFrame({
    super.key,
    required this.child,
    this.tenant = false,
    this.buildingScene = false,
  });

  final Widget child;
  final bool tenant;
  final bool buildingScene;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF080D1B),
        body: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= 1000;
          final form = _AuthCard(child: child);
          return Stack(children: [
            const Positioned.fill(child: _AmbientBackground()),
            SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: wide ? (box.maxWidth >= 1280 ? 64 : 32) : 20,
                  vertical: wide ? 28 : 24,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (box.maxHeight -
                            MediaQuery.paddingOf(context).vertical -
                            (wide ? 56 : 48))
                        .clamp(0.0, double.infinity),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const _BrandHeader(),
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: wide ? 32 : 28),
                        child: wide
                            ? Row(children: [
                                Expanded(
                                    child: _AuthHero(
                                        tenant: tenant,
                                        buildingScene: buildingScene)),
                                const SizedBox(width: 56),
                                SizedBox(width: 440, child: form),
                              ])
                            : Column(children: [
                                _AuthHero(
                                  tenant: tenant,
                                  compact: true,
                                  buildingScene: buildingScene,
                                ),
                                const SizedBox(height: 24),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 440),
                                  child: form,
                                ),
                              ]),
                      ),
                      const _AuthFooter(),
                    ],
                  ),
                ),
              ),
            ),
          ]);
        }),
      );
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader();

  @override
  Widget build(BuildContext context) => Row(children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF73F3D5), Color(0xFF159DB6)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(12),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x6673F3D5), blurRadius: 28, spreadRadius: 1)
            ],
          ),
          child: const Icon(AppIcons.apartment, color: Colors.white, size: 24),
        ),
        const SizedBox(width: 12),
        const Text('Nhà Trọ',
            style: TextStyle(
                fontSize: 20,
                color: Color(0xFFF3F2FF),
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5)),
        const Spacer(),
        if (MediaQuery.sizeOf(context).width >= 600)
          const Text('Không gian quản lý của bạn',
              style: TextStyle(color: Color(0xFFA3ABC4), fontSize: 12)),
      ]);
}

class _AuthHero extends StatelessWidget {
  const _AuthHero({
    required this.tenant,
    required this.buildingScene,
    this.compact = false,
  });

  final bool tenant;
  final bool buildingScene;
  final bool compact;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment:
            compact ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: buildingScene ? 24 : (compact ? 96 : 120),
            width: double.infinity,
            child: buildingScene
                ? const SizedBox.shrink()
                : const AuthNeuralScene(),
          ),
          const SizedBox(height: 16),
          Text(
            tenant
                ? 'Kết nối với\nkhông gian sống.'
                : 'Quản lý tinh gọn.\nKết nối mọi không gian.',
            textAlign: compact ? TextAlign.center : TextAlign.start,
            style: TextStyle(
                color: const Color(0xFFFAFBFF),
                fontSize: compact ? 26 : 46,
                height: 1.16,
                fontWeight: FontWeight.w600,
                letterSpacing: compact ? -1 : -1.8,
                shadows: const [
                  Shadow(color: Color(0x99030814), blurRadius: 18),
                ]),
          ),
          if (!compact) ...[
            const SizedBox(height: 18),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Text(
                tenant
                    ? 'Hóa đơn, hợp đồng và yêu cầu hỗ trợ. Mọi thông tin về căn phòng, ngay trong tầm tay.'
                    : 'Từ phòng trọ đến dòng tiền. Một nơi để theo dõi, chăm sóc và vận hành nhà trọ mỗi ngày.',
                textAlign: compact ? TextAlign.center : TextAlign.start,
                style: const TextStyle(
                    color: Color(0xFFD0D8E5),
                    fontSize: 14,
                    height: 1.8,
                    shadows: [
                      Shadow(color: Color(0xAA030814), blurRadius: 10)
                    ]),
              ),
            ),
            const SizedBox(height: 30),
            Wrap(spacing: 20, runSpacing: 12, children: [
              _Feature(
                  icon: tenant ? AppIcons.receiptLong : AppIcons.meetingRoom,
                  text: tenant ? 'Hóa đơn rõ ràng' : 'Phòng & hợp đồng'),
              _Feature(
                  icon: tenant
                      ? AppIcons.supportAgent
                      : AppIcons.accountBalanceWallet,
                  text: tenant ? 'Kết nối chủ trọ' : 'Thu chi & công nợ'),
            ]),
          ],
        ],
      );
}

class _AuthCard extends StatelessWidget {
  const _AuthCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF137D91);
    final base = AppTheme.light;
    final theme = base.copyWith(
      colorScheme: base.colorScheme.copyWith(primary: accent),
      textSelectionTheme: const TextSelectionThemeData(
          cursorColor: accent,
          selectionColor: Color(0x33137D91),
          selectionHandleColor: accent),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600),
      )),
      textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: accent)),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        fillColor: const Color(0xFFF8F9FD),
        labelStyle: const TextStyle(color: Color(0xFF69718A)),
        floatingLabelStyle: const TextStyle(color: accent),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFE3E6F0))),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: accent, width: 1.5)),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          boxShadow: const [
            BoxShadow(
                color: Color(0x285F6BE8), blurRadius: 80, spreadRadius: 4),
            BoxShadow(
                color: Color(0x33000000),
                blurRadius: 28,
                offset: Offset(0, 20)),
          ]),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: EdgeInsets.all(
                MediaQuery.sizeOf(context).width < 400 ? 24 : 36),
            decoration: BoxDecoration(
                color: const Color(0xF7FFFFFF),
                border: Border.all(color: const Color(0xCCFFFFFF)),
                borderRadius: BorderRadius.circular(28)),
            child: Theme(data: theme, child: child),
          ),
        ),
      ),
    );
  }
}

class _Feature extends StatefulWidget {
  const _Feature({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  State<_Feature> createState() => _FeatureState();
}

class _FeatureState extends State<_Feature> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, _hovered ? -3 : 0, 0),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: _hovered ? const Color(0xE6162739) : const Color(0xAA101B2A),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color:
                  _hovered ? const Color(0x887ABDEB) : const Color(0x445A718D),
            ),
            boxShadow: _hovered
                ? const [
                    BoxShadow(
                      color: Color(0x3360BCE8),
                      blurRadius: 22,
                      spreadRadius: 1,
                    ),
                  ]
                : const [],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(
              widget.icon,
              size: 17,
              color:
                  _hovered ? const Color(0xFF9FE7F4) : const Color(0xFF9CB8D7),
            ),
            const SizedBox(width: 8),
            Text(
              widget.text,
              style: const TextStyle(
                color: Color(0xFFE2E8F1),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ]),
        ),
      );
}

class _AuthFooter extends StatelessWidget {
  const _AuthFooter();

  @override
  Widget build(BuildContext context) => const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(AppIcons.lock, color: Color(0xFF8591B0), size: 13),
          SizedBox(width: 7),
          Flexible(
              child: Text('Dữ liệu được phân quyền theo tài khoản và nhà trọ.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFF8591B0), fontSize: 11))),
        ],
      );
}

class _AmbientBackground extends StatelessWidget {
  const _AmbientBackground();

  @override
  Widget build(BuildContext context) =>
      const Stack(fit: StackFit.expand, children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0E2633), Color(0xFF080D1B), Color(0xFF10182D)],
            ),
          ),
        ),
        AuthTunnelScene(),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                Color(0x1A030814),
                Color(0x46030814),
                Color(0x26030814),
              ],
            ),
          ),
        ),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(-0.6, -0.1),
                radius: 0.9,
                colors: [Color(0x174B83B9), Color(0x004B83B9)],
              ),
            ),
          ),
        ),
      ]);
}
