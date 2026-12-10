import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';

/// Màn hình mở app: logo PlanteraGo, tên app và khẩu hiệu.
///
/// Bắt đầu bằng đúng màu splash native nên chuyển cảnh không bị giật,
/// sau đó gradient thương hiệu hiện dần, logo nảy nhẹ và chữ trượt lên.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.next, this.duration = const Duration(milliseconds: 2600)});

  /// Màn hình mở ra sau khi splash kết thúc.
  final WidgetBuilder next;
  final Duration duration;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..forward();

  late final AnimationController _dots = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  late final Animation<double> _gradient = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0.0, 0.45, curve: Curves.easeOut),
  );
  late final Animation<double> _logo = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0.0, 0.6, curve: Curves.elasticOut),
  );
  late final Animation<double> _title = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0.35, 0.8, curve: Curves.easeOutCubic),
  );
  late final Animation<double> _tagline = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0.55, 1.0, curve: Curves.easeOutCubic),
  );

  @override
  void initState() {
    super.initState();
    Future.delayed(widget.duration, _goNext);
  }

  void _goNext() {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 500),
        pageBuilder: (context, _, _) => widget.next(context),
        transitionsBuilder: (context, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  void dispose() {
    _intro.dispose();
    _dots.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: AppColors.splash,
        body: Stack(
          fit: StackFit.expand,
          children: [
            FadeTransition(
              opacity: _gradient,
              child: const DecoratedBox(decoration: BoxDecoration(gradient: AppColors.brandGradient)),
            ),
            // Vệt sáng góc phải — giống lớp nền của icon.
            Positioned(
              top: -60,
              right: -60,
              child: FadeTransition(
                opacity: _gradient,
                child: Container(
                  width: 220,
                  height: 220,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.10),
                  ),
                ),
              ),
            ),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ScaleTransition(
                    scale: Tween(begin: 0.8, end: 1.0).animate(_logo),
                    child: Image.asset(
                      'assets/images/logo_mark.png',
                      height: 132,
                      semanticLabel: 'Logo PlanteraGo',
                    ),
                  ),
                  const SizedBox(height: 28),
                  _SlideFade(
                    animation: _title,
                    child: const Text(
                      'PlanteraGo',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _SlideFade(
                    animation: _tagline,
                    child: Text(
                      'Lên lịch cùng nhau · Đi muôn nơi',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.88),
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 56 + MediaQuery.paddingOf(context).bottom,
              child: FadeTransition(opacity: _tagline, child: _RouteDots(controller: _dots)),
            ),
          ],
        ),
      ),
    );
  }
}

class _SlideFade extends StatelessWidget {
  const _SlideFade({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.6), end: Offset.zero).animate(animation),
        child: child,
      ),
    );
  }
}

/// Ba chấm nhấp nháy lần lượt — như ba người trong nhóm đang đi.
class _RouteDots extends StatelessWidget {
  const _RouteDots({required this.controller});

  final AnimationController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(3, (i) {
          final t = (controller.value - i * 0.18) % 1.0;
          final lift = math.max(0.0, math.sin(t * math.pi * 2));
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: Transform.translate(
              offset: Offset(0, -6 * lift),
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.55 + 0.45 * lift),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}
