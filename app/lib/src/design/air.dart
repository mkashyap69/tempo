// Tempo Air (0.21.0): the reference's feel on Tempo's v3 bones. A sky that
// follows the hour sits behind the top of a screen, numbers float on it in
// frosted glass, and the rest of the screen rises over it as a sheet.
// Colour still only means recovery, strain or sleep; the sky is neutral.
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'components.dart';
import 'icons.dart';
import 'theme.dart';
import 'tokens.dart';
import 'type.dart';

/// Text and icons on the sky are always light, in both themes.
const airInk = Color(0xFFFFFFFF);
const airInk2 = Color(0xD9FFFFFF);
const airInk3 = Color(0xB3FFFFFF);

/// Part of the day, for the sky's colours.
enum SkyPhase { dawn, day, dusk, night }

SkyPhase skyPhaseAt(DateTime now) {
  final h = now.hour;
  if (h >= 5 && h < 8) return SkyPhase.dawn;
  if (h >= 8 && h < 17) return SkyPhase.day;
  if (h >= 17 && h < 20) return SkyPhase.dusk;
  return SkyPhase.night;
}

/// The sky's gradient stops, top to bottom, ending in the page colour.
List<Color> skyColors(SkyPhase p, {required bool dark, required Color bg}) {
  final top = dark
      ? switch (p) {
          SkyPhase.dawn => const [
            Color(0xFF0C1626),
            Color(0xFF1E3550),
            Color(0xFF4A4660),
          ],
          SkyPhase.day => const [
            Color(0xFF07121F),
            Color(0xFF0E2A36),
            Color(0xFF123F42),
          ],
          SkyPhase.dusk => const [
            Color(0xFF0B0D1C),
            Color(0xFF2A1E3F),
            Color(0xFF4A2E3A),
          ],
          SkyPhase.night => const [
            Color(0xFF05060B),
            Color(0xFF141535),
            Color(0xFF2A1E3F),
          ],
        }
      // Light: a pale sky, so the page's own dark ink reads on it.
      : switch (p) {
          SkyPhase.dawn => const [
            Color(0xFFC9D6E8),
            Color(0xFFE6DAD6),
            Color(0xFFF1E5DC),
          ],
          SkyPhase.day => const [
            Color(0xFFBCD7EA),
            Color(0xFFD8E8EE),
            Color(0xFFEDF2F0),
          ],
          SkyPhase.dusk => const [
            Color(0xFFCAC5E2),
            Color(0xFFE7CFD2),
            Color(0xFFF2E3D9),
          ],
          SkyPhase.night => const [
            Color(0xFFBBC2DC),
            Color(0xFFD5D5E8),
            Color(0xFFEAE7F0),
          ],
        };
  return [...top, bg];
}

/// The sky behind the top of a screen: the hour's gradient and two soft
/// halos, one in [tint] (usually today's recovery colour).
class AirSky extends StatelessWidget {
  const AirSky({
    super.key,
    this.height = 480,
    this.tint,
    this.tint2,
    this.phase,
    this.fade = true,
  });

  /// Null fills the parent.
  final double? height;

  /// Ends in the page colour (a backdrop) or stays sky (behind a hero).
  final bool fade;
  final Color? tint, tint2;
  final SkyPhase? phase;

  @override
  Widget build(BuildContext context) {
    final c = context.c, s = context.s;
    final p = phase ?? skyPhaseAt(DateTime.now());
    return IgnorePointer(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: fade ? const [0, .45, .75, 1] : const [0, .5, 1],
                    colors: fade
                        ? skyColors(p, dark: c.dark, bg: c.bg)
                        : skyColors(p, dark: c.dark, bg: c.bg).sublist(0, 3),
                  ),
                ),
              ),
            ),
            _Halo(
              right: -70,
              top: (height ?? 420) * .3,
              size: 300,
              color: tint ?? s.recHigh,
            ),
            _Halo(
              left: -90,
              top: 10,
              size: 260,
              color: tint2 ?? s.sleepChannel,
            ),
          ],
        ),
      ),
    );
  }
}

class _Halo extends StatelessWidget {
  const _Halo({
    this.left,
    this.right,
    required this.top,
    required this.size,
    required this.color,
  });
  final double? left, right;
  final double top, size;
  final Color color;
  @override
  Widget build(BuildContext context) => Positioned(
    left: left,
    right: right,
    top: top,
    width: size,
    height: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color.withValues(alpha: .34), color.withValues(alpha: 0)],
        ),
      ),
    ),
  );
}

/// Frosted glass over the sky.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 26,
    this.padding,
    this.shape = BoxShape.rectangle,
    this.width,
    this.height,
  });
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final BoxShape shape;
  final double? width, height;

  @override
  Widget build(BuildContext context) {
    final dark = context.c.dark;
    final border = shape == BoxShape.circle
        ? null
        : BorderRadius.circular(radius);
    final box = Container(
      width: width,
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        shape: shape,
        borderRadius: border,
        color: Colors.white.withValues(alpha: dark ? .08 : .5),
        border: Border.all(
          color: Colors.white.withValues(alpha: dark ? .14 : .75),
        ),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: context.c.text1),
        child: IconTheme.merge(
          data: IconThemeData(color: context.c.text1),
          child: child,
        ),
      ),
    );
    final clip = shape == BoxShape.circle
        ? ClipOval(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: box,
            ),
          )
        : ClipRRect(
            borderRadius: border!,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: box,
            ),
          );
    return clip;
  }
}

/// A round glass button on the sky (back, info, share…).
class GlassIconButton extends StatelessWidget {
  const GlassIconButton(
    this.icon, {
    super.key,
    required this.label,
    this.onTap,
    this.size = 44,
  });
  final String icon, label;
  final VoidCallback? onTap;
  final double size;
  @override
  Widget build(BuildContext context) => Pressable(
    label: label,
    onTap: onTap,
    child: Glass(
      shape: BoxShape.circle,
      width: size,
      height: size,
      child: Center(child: TempoIcon(icon, size: 18, color: context.c.text1)),
    ),
  );
}

/// A small glass chip on the sky: a dot and a line of text.
class GlassChip extends StatelessWidget {
  const GlassChip(
    this.text, {
    super.key,
    this.dot,
    this.icon,
    this.onTap,
    this.chevron = false,
  });
  final String text;
  final Color? dot;
  final String? icon;
  final VoidCallback? onTap;
  final bool chevron;
  @override
  Widget build(BuildContext context) {
    final chip = Glass(
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot != null) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: 7),
          ],
          if (icon != null) ...[
            TempoIcon(icon!, size: 14, color: context.c.text1),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TempoType.bodyS.c(context.c.text1).tnum,
            ),
          ),
          if (chevron) ...[
            const SizedBox(width: 4),
            TempoIcon(
              TempoIcons.chevron,
              size: 12,
              color: context.c.text2,
              stroke: 2,
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return chip;
    return Pressable(label: text, onTap: onTap, child: chip);
  }
}

/// A page's headline on the sky (lifted with TempoPage.heroCount): an
/// overline in the page's colour, one big value with its unit, a line
/// under it, then up to three glass numbers.
class AirHeadline extends StatelessWidget {
  const AirHeadline({
    super.key,
    this.overline,
    required this.value,
    this.unit,
    this.line,
    this.color,
    this.stats = const [],
    this.big = true,
  });
  final String? overline, unit, line;
  final String value;
  final Color? color;
  final List<GlassStat> stats;

  /// False for a word or a name (a smaller title, not a number).
  final bool big;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (overline != null) ...[
          Text(
            overline!.toUpperCase(),
            style: TempoType.overline.c(
              color == null ? c.text3 : Color.lerp(color, c.text1, .3)!,
            ),
          ),
          const SizedBox(height: 4),
        ],
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: value,
                style: big
                    ? TempoType.hero.copyWith(
                        fontSize: 56,
                        height: 1.05,
                        fontWeight: FontWeight.w300,
                        color: c.text1,
                      )
                    : TempoType.titleL.copyWith(fontSize: 30, color: c.text1),
              ),
              if (unit != null)
                TextSpan(
                  text: '\u2002$unit',
                  style: TempoType.titleM.c(c.text2),
                ),
            ],
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle().tnum,
        ),
        if (line != null) ...[
          const SizedBox(height: 6),
          Text(line!, style: TempoType.body.c(c.text2)),
        ],
        if (stats.isNotEmpty) ...[
          const SizedBox(height: 16),
          GlassStats(stats),
        ],
      ],
    );
  }
}

/// One number on the sky in glass: a short name, the value and a note.
class GlassStat {
  const GlassStat(
    this.value,
    this.label, {
    this.sub,
    this.icon,
    this.color,
    this.onTap,
  });
  final String value, label;
  final String? sub, icon;
  final Color? color;
  final VoidCallback? onTap;
}

/// A row of [GlassStat]s, equal widths.
class GlassStats extends StatelessWidget {
  const GlassStats(this.stats, {super.key});
  final List<GlassStat> stats;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      children: [
        for (final (i, x) in stats.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Pressable(
              label: '${x.label} ${x.value}',
              onTap: x.onTap,
              child: Glass(
                radius: 22,
                padding: const EdgeInsets.fromLTRB(12, 9, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (x.icon != null) ...[
                          TempoIcon(
                            x.icon!,
                            size: 13,
                            color: x.color ?? c.text1,
                            stroke: 2,
                          ),
                          const SizedBox(width: 5),
                        ],
                        Flexible(
                          child: Text(
                            x.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TempoType.overline.copyWith(
                              fontSize: 9.5,
                              color: c.text3,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: x.value),
                          if (x.sub != null)
                            TextSpan(
                              text: ' ${x.sub}',
                              style: TempoType.caption.copyWith(
                                fontSize: 11,
                                color: c.text2,
                              ),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TempoType.label
                          .copyWith(fontSize: 15, color: c.text1)
                          .tnum,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The sheet the content rises in, over the sky.
class AirSheet extends StatelessWidget {
  const AirSheet({
    super.key,
    required this.child,
    this.minHeight = 0,
    this.padding = const EdgeInsets.fromLTRB(20, 10, 20, 0),
  });
  final Widget child;
  final double minHeight;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: padding,
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        border: Border(top: BorderSide(color: c.line)),
        boxShadow: c.shadowSheet,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [child],
      ),
    );
  }
}

/// The top of a detail screen: back and info on the sky, an overline, a
/// big number and a sentence, then up to three numbers in glass.
class AirHero extends StatelessWidget {
  const AirHero({
    super.key,
    required this.title,
    this.overline,
    this.overlineColor,
    this.big,
    this.unit,
    this.line,
    this.stats = const [],
    this.onInfo,
    this.trailing,
    this.child,
    this.center = false,
  });
  final String title;
  final String? overline, big, unit, line;
  final Color? overlineColor;
  final List<GlassStat> stats;
  final VoidCallback? onInfo;
  final Widget? trailing;

  /// Replaces the big number (a ring, a chart…).
  final Widget? child;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final nav = Navigator.of(context);
    final cross = center ? CrossAxisAlignment.center : CrossAxisAlignment.start;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        MediaQuery.paddingOf(context).top + 8,
        16,
        20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (nav.canPop())
                GlassIconButton(
                  TempoIcons.back,
                  label: 'Back',
                  onTap: () => nav.maybePop(),
                )
              else
                const SizedBox(width: 44),
              Expanded(
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TempoType.label.copyWith(
                    fontSize: 16,
                    color: context.c.text1,
                  ),
                ),
              ),
              trailing ??
                  (onInfo != null
                      ? GlassIconButton(
                          TempoIcons.info,
                          label: 'How it works',
                          onTap: onInfo,
                        )
                      : const SizedBox(width: 44)),
            ],
          ),
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              crossAxisAlignment: cross,
              children: [
                if (overline != null)
                  Text(
                    overline!.toUpperCase(),
                    style: TempoType.overline.c(
                      overlineColor ?? const Color(0xFF9FF0E8),
                    ),
                  ),
                if (child != null) ...[
                  const SizedBox(height: 8),
                  child!,
                ] else if (big != null) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: center
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.start,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(
                        child: Text(
                          big!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TempoType.hero.copyWith(
                            fontSize: 76,
                            height: 1.05,
                            color: context.c.text1,
                          ),
                        ),
                      ),
                      if (unit != null) ...[
                        const SizedBox(width: 8),
                        Text(
                          unit!,
                          style: TempoType.titleM.copyWith(
                            fontSize: 20,
                            color: context.c.text3,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
                if (line != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    line!,
                    textAlign: center ? TextAlign.center : TextAlign.start,
                    style: TempoType.body.copyWith(
                      fontSize: 16,
                      color: context.c.text2,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (stats.isNotEmpty) ...[
            const SizedBox(height: 20),
            GlassStats(stats),
          ],
        ],
      ),
    );
  }
}

/// A round solid play button (start the session).
class PlayButton extends StatelessWidget {
  const PlayButton({
    super.key,
    required this.label,
    this.onTap,
    this.size = 52,
    this.inverse = false,
  });
  final String label;
  final VoidCallback? onTap;
  final double size;

  /// Light on dark (inside a dark card) whatever the theme.
  final bool inverse;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final bg = inverse ? const Color(0xFFF3F2EF) : c.text1;
    final fg = inverse ? const Color(0xFF0A0B0D) : c.textInverse;
    return Pressable(
      label: label,
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: CustomPaint(
          size: Size.square(size * .34),
          painter: _PlayPainter(fg),
        ),
      ),
    );
  }
}

class _PlayPainter extends CustomPainter {
  _PlayPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width;
    final p = Path()
      ..moveTo(w * .18, 0)
      ..lineTo(w, s.height / 2)
      ..lineTo(w * .18, s.height)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PlayPainter o) => o.color != color;
}

/// One suggestion with one button, tinted with recovery's colour.
class NudgeCard extends StatelessWidget {
  const NudgeCard({
    super.key,
    required this.text,
    this.action,
    this.onAction,
    this.color,
    this.icon,
  });
  final String text;
  final String? action, icon;
  final VoidCallback? onAction;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final tone = color ?? context.s.recHigh;
    return Container(
      padding: EdgeInsets.fromLTRB(14, 10, action == null ? 14 : 8, 10),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: c.dark ? .14 : .1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tone.withValues(alpha: .35)),
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            TempoIcon(icon!, size: 18, color: tone),
            const SizedBox(width: 10),
          ],
          Expanded(child: Text(text, style: TempoType.bodyS.c(c.text1))),
          if (action != null) ...[
            const SizedBox(width: 10),
            Pressable(
              label: action!,
              onTap: onAction,
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.text1,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(action!, style: TempoType.label.c(c.textInverse)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The Tempo mark and word, on the sky.
class AirLockup extends StatelessWidget {
  const AirLockup({super.key});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      TempoMark(size: 22, color: context.c.text1),
      const SizedBox(width: 8),
      Text(
        'tempo',
        style: TempoType.titleM.copyWith(
          color: context.c.text1,
          letterSpacing: -.4,
        ),
      ),
    ],
  );
}

/// A hero on the sky: the hour's gradient behind [child], with [over]
/// (weather) drawn above the sky and under the content. The sheet that
/// follows overlaps its last [overlap] pixels.
class AirFrame extends StatelessWidget {
  const AirFrame({
    super.key,
    required this.child,
    this.tint,
    this.tint2,
    this.over,
    this.overlap = 24,
  });
  final Widget child;
  final Color? tint, tint2;
  final Widget? over;
  final double overlap;
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: AirSky(height: null, fade: false, tint: tint, tint2: tint2),
      ),
      if (over != null) Positioned(top: 0, left: 0, right: 0, child: over!),
      // The sheet's rounded top and grab handle, on the sky; the cards
      // that follow sit on the page colour, so it reads as one sheet.
      if (overlap > 0)
        Positioned(
          left: 0,
          right: 0,
          bottom: -1,
          height: overlap + 1,
          child: const _SheetCap(),
        ),
      Padding(
        padding: EdgeInsets.only(bottom: overlap),
        // The sky is dark in both themes, so what sits on it uses the dark
        // theme's colours.
        child: Theme(
          data: airTheme(dark: context.c.dark),
          child: AirScope(
            child: DefaultTextStyle.merge(
              style: TextStyle(color: context.c.text1),
              child: child,
            ),
          ),
        ),
      ),
    ],
  );
}

/// The sheet's rounded top edge. No grab handle: the sheet scrolls with
/// the page, it doesn't drag.
class _SheetCap extends StatelessWidget {
  const _SheetCap();
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        boxShadow: c.shadowSheet,
      ),
    );
  }
}

ThemeData? _airDark, _airLight;

/// What sits on the sky: frosted surfaces, ink for the sky's brightness.
ThemeData airTheme({required bool dark}) => dark
    ? _airDark ??= tempoTheme(Brightness.dark, air: true)
    : _airLight ??= tempoTheme(Brightness.light, air: true);

/// Marks content on the sky, so shared parts (the detail header) can
/// switch to their glass form.
class AirScope extends InheritedWidget {
  const AirScope({super.key, required super.child});
  static bool on(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AirScope>() != null;
  @override
  bool updateShouldNotify(AirScope old) => false;
}

/// The sky's top colour now, for the status bar strip over a hero.
Color skyTop(BuildContext context) => skyColors(
  skyPhaseAt(DateTime.now()),
  dark: context.c.dark,
  bg: context.c.bg,
).first;
