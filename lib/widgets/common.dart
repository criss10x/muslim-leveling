import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';
import '../services/theme_service.dart';
import '../services/game_service.dart';
import '../services/sky_phase.dart';
import '../theme/app_icons.dart';

/// Glass panel — translucent surface with subtle border.
/// Light: solid FlatCard-equivalent (no frosted alpha, no blur).
/// Dark: translucent glass; set [blurSigma] > 0 sparingly (BackdropFilter cost).
class GlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? borderColor;
  final double borderWidth;
  final List<BoxShadow>? shadow;
  final double blurSigma;

  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.radius = AppRadius.xl,
    this.borderColor,
    this.borderWidth = 1.0,
    this.shadow,
    this.blurSigma = 0,
  });

  @override
  Widget build(BuildContext context) {
    final light = isLightTheme;
    final panel = Container(
      padding: padding,
      decoration: BoxDecoration(
        // Light: solid raised surface (alpha 0.6 on near-white = muddy grey).
        // Dark: translucent glass over ambient bg.
        color: light
            ? AppColors.surfaceContainerLow
            : AppColors.surfaceContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: borderColor ?? AppColors.outlineVariant.withValues(alpha: light ? 0.6 : 0.4),
          width: borderWidth,
        ),
        boxShadow: shadow ?? AppShadow.card(),
      ),
      child: child,
    );
    // Never blur in light — frosted glass on solid canvas is smudge + cost.
    if (blurSigma <= 0 || light) return panel;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: panel,
      ),
    );
  }
}

/// HudHeader — header section bahasa desain minimalis (redesign 2026-07):
/// label mono + hairline + meta live (mis. "3/5"). Struktur = informasi.
class HudHeader extends StatelessWidget {
  final String label;
  final String? meta;
  final Color? accent;

  const HudHeader(this.label, {super.key, this.meta, this.accent});

  @override
  Widget build(BuildContext context) {
    final color = accent ?? AppColors.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        children: [
          Text(label, style: AppText.labelCapsSm().copyWith(color: color)),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Container(
              height: 1,
              color: AppColors.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
          if (meta != null) ...[
            const SizedBox(width: AppSpacing.sm),
            Text(meta!, style: AppText.labelCapsSm().copyWith(color: color)),
          ],
        ],
      ),
    );
  }
}

/// Header layar yang di-push: kembali, judul, meta opsional, aksi di kanan.
/// Satu widget = satu ukuran judul dan satu perilaku tombol kembali.
class ScreenHeader extends StatelessWidget {
  final String title;
  final String? meta;
  final List<Widget> actions;
  const ScreenHeader({
    super.key,
    required this.title,
    this.meta,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Row(
        children: [
          IconButton(
            icon: Icon(AppIcons.arrowBack, color: AppColors.onSurface),
            tooltip: AppL10n.of(context).dlBack,
            onPressed: () => Navigator.maybePop(context),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.titleLg().copyWith(
                      color: AppColors.onSurface,
                    ),
                  ),
                ),
                if (meta case final m?)
                  Text(
                    m,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.labelCapsSm().copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// Error + retry — dipakai Doa & Hadis (satu pola).
class ErrorRetry extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const ErrorRetry({super.key, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message,
              style: AppText.bodyMd().copyWith(color: AppColors.onSurfaceVariant)),
          const SizedBox(height: AppSpacing.md),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(AppIcons.refresh, size: 18),
            label: Text(AppL10n.of(context).commonRetry),
          ),
        ],
      ),
    );
  }
}

/// FlatCard — kartu datar standar: surfaceContainerLow, radius 16,
/// tanpa border/shadow. Depth dari surface ramp, bukan BoxShadow.
class FlatCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const FlatCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.md),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.xxl),
      ),
      child: child,
    );
  }
}

/// Entrance — fades and slides a child up into place on first build.
/// Give each section an increasing [delay] for a staggered "HUD boot" feel.
class Entrance extends StatefulWidget {
  final Widget child;
  final Duration delay;
  final Duration duration;
  final double offsetY;

  const Entrance({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 450),
    this.offsetY = 24,
  });

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance> with SingleTickerProviderStateMixin {
  late final AnimationController _ctl;
  late final Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctl = AnimationController(vsync: this, duration: widget.duration);
    _anim = CurvedAnimation(parent: _ctl, curve: Curves.easeOutCubic);
    Future.delayed(widget.delay, () {
      if (mounted) _ctl.forward();
    });
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (_, child) => Opacity(
        opacity: _anim.value,
        child: Transform.translate(
          offset: Offset(0, widget.offsetY * (1 - _anim.value)),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

/// PressableScale — shrinks slightly while pressed, springs back on release.
/// Wrap any tappable card/button for tactile "game button" feedback.
class PressableScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;

  const PressableScale({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.96,
  });

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: enabled,
      enabled: enabled,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled
            ? (_) {
                setState(() => _pressed = false);
                widget.onTap?.call();
              }
            : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        child: AnimatedScale(
          scale: _pressed ? widget.pressedScale : 1.0,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      ),
    );
  }
}

/// AnimatedCount — rolls a number toward its new value whenever it changes.
class AnimatedCount extends StatelessWidget {
  final int value;
  final TextStyle? style;
  final Duration duration;
  final String prefix;
  final String suffix;

  const AnimatedCount({
    super.key,
    required this.value,
    this.style,
    this.duration = const Duration(milliseconds: 700),
    this.prefix = '',
    this.suffix = '',
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value.toDouble()),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => Text('$prefix${v.round()}$suffix', style: style),
    );
  }
}

/// ShimmerSweep — a diagonal light band that periodically sweeps across the
/// child. Perfect for "reward ready" states (daily chest, claimable quests).
class ShimmerSweep extends StatefulWidget {
  final Widget child;
  final double radius;
  final Color color;
  final bool enabled;

  const ShimmerSweep({
    super.key,
    required this.child,
    this.radius = AppRadius.xl,
    this.color = Colors.white,
    this.enabled = true,
  });

  @override
  State<ShimmerSweep> createState() => _ShimmerSweepState();
}

class _ShimmerSweepState extends State<ShimmerSweep>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctl;

  @override
  void initState() {
    super.initState();
    _ctl = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
    if (widget.enabled) _ctl.repeat();
  }

  @override
  void didUpdateWidget(covariant ShimmerSweep old) {
    super.didUpdateWidget(old);
    if (widget.enabled && !_ctl.isAnimating) _ctl.repeat();
    if (!widget.enabled && _ctl.isAnimating) _ctl.stop();
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: Stack(
        children: [
          widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _ctl,
                builder: (_, __) {
                  // Band travels from left(-1.5) to right(+1.5); rests between sweeps.
                  final t = Curves.easeInOut.transform(_ctl.value);
                  final dx = -1.5 + 3.0 * t;
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment(dx - 0.4, -1),
                        end: Alignment(dx + 0.4, 1),
                        colors: [
                          widget.color.withValues(alpha: 0),
                          widget.color.withValues(alpha: 0.10),
                          widget.color.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// ConfettiBurst — celebratory particles (emerald/gold/cyan) that fall and
/// sway across the child. Runs once; used on the level-up screen.
class ConfettiBurst extends StatefulWidget {
  final Duration duration;
  final int particleCount;

  const ConfettiBurst({
    super.key,
    this.duration = const Duration(milliseconds: 3200),
    this.particleCount = 60,
  });

  @override
  State<ConfettiBurst> createState() => _ConfettiBurstState();
}

class _ConfettiBurstState extends State<ConfettiBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctl;

  @override
  void initState() {
    super.initState();
    _ctl = AnimationController(vsync: this, duration: widget.duration)..forward();
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _ctl,
        builder: (_, __) => CustomPaint(
          size: Size.infinite,
          painter: _ConfettiPainter(_ctl.value, widget.particleCount),
        ),
      ),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  final double t; // 0..1
  final int count;
  _ConfettiPainter(this.t, this.count);

  static final _palette = [
    AppColors.primary,
    AppColors.secondaryFixed,
    AppColors.tertiary,
    AppColors.secondaryContainer,
    Colors.white,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(7);
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      final startX = rnd.nextDouble() * size.width;
      final speed = 0.6 + rnd.nextDouble() * 0.8;
      final sway = (rnd.nextDouble() - 0.5) * 80;
      final spin = rnd.nextDouble() * math.pi * 6;
      final sizePx = 4 + rnd.nextDouble() * 5;
      final color = _palette[i % _palette.length];
      final delay = rnd.nextDouble() * 0.25;

      final p = ((t - delay) / (1 - delay)).clamp(0.0, 1.0);
      if (p <= 0) continue;
      final y = -20 + p * speed * (size.height + 60);
      final x = startX + math.sin(p * math.pi * 3) * sway;
      final fade = p > 0.75 ? (1 - p) / 0.25 : 1.0;

      paint.color = color.withValues(alpha: 0.9 * fade);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(spin * p);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: sizePx, height: sizePx * 0.6),
          const Radius.circular(1.5),
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter old) => old.t != t;
}

/// Hero button — emerald gradient, inner highlight, glow, "gaming" feel.
class HeroButton extends StatelessWidget {
  final String label;
  final IconData? trailingIcon;
  final VoidCallback? onPressed;
  final bool expanded;

  const HeroButton({
    super.key,
    required this.label,
    this.trailingIcon,
    this.onPressed,
    this.expanded = true,
  });

  @override
  Widget build(BuildContext context) {
    final light = isLightTheme;
    final btn = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: Container(
          width: expanded ? double.infinity : null,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.md,
          ),
          decoration: BoxDecoration(
            // Light: solid deep primary (AA). Dark: neon gradient + glow.
            color: light ? AppColors.primary : null,
            gradient: light
                ? null
                : LinearGradient(
                    colors: [AppColors.primary, AppColors.primaryFixed],
                  ),
            borderRadius: BorderRadius.circular(AppRadius.xl),
            boxShadow: light
                ? null
                : [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.3),
                      blurRadius: 30,
                      offset: const Offset(0, 8),
                    ),
                  ],
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: AppText.headlineMd().copyWith(color: AppColors.onPrimary),
                ),
                if (trailingIcon != null) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Icon(trailingIcon, color: AppColors.onPrimary),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return btn;
  }
}

/// Ghost button — cyan 1px border, transparent background.
class GhostButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color? color;

  const GhostButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.tertiary;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            vertical: AppSpacing.md,
            horizontal: AppSpacing.md,
          ),
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.xl),
            border: Border.all(color: c.withValues(alpha: 0.4)),
          ),
          // FittedBox: sama seperti HeroButton. Tanpa ini, label panjang
          // (mis. "LEWATI, NANTI SAJA") jebol horizontal — terukur 242px di
          // dalam constraint 238px pada textScale 1.5.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, color: c, size: 18),
                  const SizedBox(width: AppSpacing.xs),
                ],
                Text(
                  label.toUpperCase(),
                  style: AppText.labelCaps().copyWith(color: c),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Latar bersama semua tab. Tema gelap: langit waktu sholat (6 fase, lihat
/// `sky_phase.dart`) + kunang-kunang. Tema terang: kanvas polos.
class AmbientBackground extends StatefulWidget {
  final Widget child;
  const AmbientBackground({super.key, required this.child});

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<AmbientBackground>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _fireflyController;
  late SkyPhase _phase;
  Timer? _phaseTimer;

  // ponytail: 8 small fireflies, cheap CustomPainter animation
  final List<_Firefly> _fireflies = List.generate(
    8,
    (i) => _Firefly(
      phase: i * 0.6,
      speed: 0.25 + (i % 3) * 0.08,
      color: i.isEven ? AppColors.primary : AppColors.tertiary,
    ),
  );

  @override
  void initState() {
    super.initState();
    _fireflyController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    // Light mode paints a static canvas — don't burn a 12s ticker for
    // fireflies that never get drawn.
    if (!isLightTheme) _fireflyController.repeat();
    themeNotifier.addListener(_onThemeChange);

    _phase = _currentPhase();
    // ponytail: cek tiap menit, bukan Timer tepat di batas fase berikutnya —
    // telat maksimal 59 detik, tanpa hitung jadwal ulang. Ganti kalau perlu presisi detik.
    _phaseTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _refreshPhase(),
    );
    // Ganti kota → fetch jadwal → GameService.setTimings → _save → stateVersion++.
    GameService.stateVersion.addListener(_refreshPhase);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _phaseTimer?.cancel();
    GameService.stateVersion.removeListener(_refreshPhase);
    WidgetsBinding.instance.removeObserver(this);
    themeNotifier.removeListener(_onThemeChange);
    _fireflyController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshPhase();
  }

  SkyPhase _currentPhase() =>
      skyPhaseAt(GameService.current.timings, GameService.nowHHmm());

  void _refreshPhase() {
    final next = _currentPhase();
    if (next != _phase && mounted) setState(() => _phase = next);
  }

  void _onThemeChange() {
    if (isLightTheme) {
      if (_fireflyController.isAnimating) _fireflyController.stop();
    } else if (!_fireflyController.isAnimating) {
      _fireflyController.repeat();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // Light mode: calm, clean canvas. The firefly + sky motif is a
    // dark-only night effect; on a light surface it reads as smudges.
    if (isLightTheme) {
      return Stack(
        children: [
          Positioned.fill(child: ColoredBox(color: AppColors.background)),
          widget.child,
        ],
      );
    }
    final sky = _SkyLayer(
      key: ValueKey<SkyPhase>(_phase),
      palette: skyPaletteFor(_phase),
      canvas: AppColors.background,
    );
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Stack(
      children: [
        Positioned.fill(
          // Kunang-kunang repaint tiap frame; langit jangan ikut.
          child: RepaintBoundary(
            child: reduceMotion
                ? sky
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 1200),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeOut,
                    child: sky,
                  ),
          ),
        ),
        AnimatedBuilder(
          animation: _fireflyController,
          builder: (_, __) => CustomPaint(
            painter: _FireflyPainter(
              fireflies: _fireflies,
              time: _fireflyController.value,
            ),
            size: Size.infinite,
          ),
        ),
        widget.child,
      ],
    );
  }
}

/// Langit satu fase: gradient vertikal di setengah atas layar lalu kanvas,
/// cahaya matahari opsional, bintang opsional. Statis.
class _SkyLayer extends StatelessWidget {
  final SkyPalette palette;
  final Color canvas;
  const _SkyLayer({super.key, required this.palette, required this.canvas});

  @override
  Widget build(BuildContext context) {
    final glow = palette.glow;
    return SizedBox.expand(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [...palette.colors, canvas],
            stops: AppSky.stops,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (glow != null)
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: palette.glowCenter,
                    radius: 0.45,
                    colors: [glow, glow.withValues(alpha: 0)],
                  ),
                ),
              ),
            if (palette.stars > 0)
              CustomPaint(painter: _StarPainter(palette.stars)),
          ],
        ),
      ),
    );
  }
}

/// Bintang statis di 0–36% tinggi layar, makin redup ke arah ufuk. Seed tetap
/// → posisi sama tiap paint; tidak dianimasikan.
class _StarPainter extends CustomPainter {
  final int count;
  const _StarPainter(this.count);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rng = math.Random(7);
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      final x = rng.nextDouble();
      final y = rng.nextDouble();
      paint.color = AppColors.onSurface.withValues(
        alpha: (0.3 + rng.nextDouble() * 0.45) * (1 - y * 0.7),
      );
      canvas.drawCircle(
        Offset(x * size.width, y * size.height * 0.36),
        rng.nextDouble() < 0.2 ? 1.2 : 0.7,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StarPainter oldDelegate) =>
      oldDelegate.count != count;
}

class _Firefly {
  final double phase;
  final double speed;
  final Color color;
  const _Firefly({
    required this.phase,
    required this.speed,
    required this.color,
  });
}

class _FireflyPainter extends CustomPainter {
  final List<_Firefly> fireflies;
  final double time;
  _FireflyPainter({required this.fireflies, required this.time});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    for (final f in fireflies) {
      final t = (time * f.speed + f.phase) % 1.0;
      final x = size.width * (0.1 + 0.8 * ((t + f.phase * 0.3) % 1.0));
      final y = size.height * (0.2 + 0.6 * math.sin(t * 2 * math.pi + f.phase));
      final opacity = 0.15 + 0.25 * math.sin(t * 2 * math.pi).abs();
      final paint = Paint()
        ..color = f.color.withValues(alpha: opacity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
      canvas.drawCircle(Offset(x, y), 2, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

/// Progress bar — segmented or continuous, with optional animated gradient.
class NeonProgressBar extends StatelessWidget {
  final double progress; // 0..1
  final Color fromColor;
  final Color toColor;
  final double height;
  final bool segmented;
  final int segments;
  final bool leadingGlow; // glow di ujung leading bar (hero rank card)

  NeonProgressBar({
    super.key,
    required this.progress,
    Color? fromColor,
    Color? toColor,
    this.height = 16,
    this.segmented = false,
    this.segments = 5,
    this.leadingGlow = false,
  })  : fromColor = fromColor ?? AppColors.primary,
        toColor = toColor ?? AppColors.primaryFixed;

  @override
  Widget build(BuildContext context) {
    final p = progress.clamp(0.0, 1.0);
    if (segmented) {
      return Row(
        children: List.generate(segments, (i) {
          final filled = (i / segments) < p;
          return Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 1),
              height: height,
              decoration: BoxDecoration(
                color: filled ? toColor : AppColors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(1),
                // Segment glow: dark only.
                boxShadow: filled && !isLightTheme
                    ? [
                        BoxShadow(
                          color: toColor.withValues(alpha: 0.6),
                          blurRadius: 6,
                        ),
                      ]
                    : null,
              ),
            ),
          );
        }),
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(end: p),
      duration: const Duration(milliseconds: 800),
      curve: Curves.easeOutCubic,
      builder: (context, animP, _) => _bar(animP),
    );
  }

  Widget _bar(double p) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final barWidth = constraints.maxWidth;
        final fillWidth = barWidth * p;
        final glowSize = height * 1.4;
        final radius = height / 2;
        return SizedBox(
          height: height,
          width: barWidth,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // base bar with rounded corners + border
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(radius),
                    border: Border.all(
                      color: AppColors.outlineVariant.withValues(alpha: 0.4),
                    ),
                  ),
                ),
              ),
              // fill gradient (clipped to bar shape)
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: p,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [fromColor, toColor]),
                      ),
                    ),
                  ),
                ),
              ),
              // leading-edge glow: dark only (white halo vanishes / looks dirty on light).
              if (leadingGlow && !isLightTheme && p > 0.0 && p < 1.0)
                Positioned(
                  left: (fillWidth - glowSize / 2).clamp(0.0, barWidth - glowSize),
                  top: -(glowSize - height) / 2,
                  width: glowSize,
                  height: glowSize,
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          center: Alignment.center,
                          radius: 0.5,
                          colors: [
                            Colors.white.withValues(alpha: 0.95),
                            Colors.white.withValues(alpha: 0.35),
                            Colors.white.withValues(alpha: 0.0),
                          ],
                          stops: const [0.0, 0.4, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Penanda jujur bahwa isi layar masih berbahasa sumber, bukan bahasa aktif.
///
/// Dipakai Hadis/Doa/Quran: sumbernya (`myquran v3`, `equran.id`) hanya
/// mengembalikan teks Indonesia — `?lang=en` sudah diuji dan tetap Indonesia
/// atau 404. Tanpa penanda, user English mengira teks Indonesia itu memang
/// terjemahannya.
///
/// Hanya tampil kalau bahasa aktif != bahasa konten, jadi di locale `id`
/// penanda ini tidak muncul sama sekali.
class ContentLangNote extends StatelessWidget {
  /// Bahasa yang aktif dirender sekarang.
  final Locale locale;

  /// true = konten yang ditampilkan berbahasa Inggris; false = Indonesia.
  ///
  /// Dipertahankan untuk pemanggil yang hanya punya 2 bahasa konten.
  final bool contentIsEnglish;

  /// Kode bahasa konten yang BENAR-BENAR dimuat ('id', 'en', 'tr', ...).
  ///
  /// Dipakai kalau konten punya lebih dari 2 bahasa: membandingkan `!= 'id'`
  /// akan salah melabeli konten Turki sebagai Indonesia.
  final String? contentLang;

  const ContentLangNote({
    super.key,
    required this.locale,
    required this.contentIsEnglish,
    this.contentLang,
  });

  @override
  Widget build(BuildContext context) {
    final contentCode = contentLang ?? (contentIsEnglish ? 'en' : 'id');
    if (locale.languageCode == contentCode) return const SizedBox.shrink();
    final l10n = AppL10n.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(
          color: AppColors.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            AppIcons.translate,
            size: 14,
            color: AppColors.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Text(
            switch (contentCode) {
              'id' => l10n.contentNoteIndonesian,
              'tr' => l10n.contentNoteTurkish,
              _ => l10n.contentNoteInEnglish,
            },
            style: AppText.labelCapsSm().copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
