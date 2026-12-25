import 'package:flutter/material.dart';

const appLogo = AssetImage('assets/branding/iperf3-09-icon.png');
const numbers = [FontFeature.tabularFigures()];
const panelRadius = BorderRadius.all(Radius.circular(24));
const groupRadius = BorderRadius.all(Radius.circular(16));

// Keep the app's cyan primary. A warm second ink separates the two solid
// curves even in the high contrast theme where seed primaries converge.
extension ChartColors on ColorScheme {
  Color get seriesA => primary;
  Color get seriesB => brightness == Brightness.light
      ? const Color(0xff9c4400)
      : const Color(0xffffb66b);
}

Duration motion(BuildContext context, [int ms = 150]) =>
    Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : ms);

@immutable
class SuccessColors extends ThemeExtension<SuccessColors> {
  const SuccessColors(this.container, this.onContainer);

  final Color container;
  final Color onContainer;

  // Rebuilding the same palette must not start a new theme transition.
  @override
  bool operator ==(Object other) =>
      other is SuccessColors &&
      other.container == container &&
      other.onContainer == onContainer;

  @override
  int get hashCode => Object.hash(container, onContainer);

  @override
  SuccessColors copyWith({Color? container, Color? onContainer}) =>
      SuccessColors(
        container ?? this.container,
        onContainer ?? this.onContainer,
      );

  @override
  SuccessColors lerp(SuccessColors? other, double t) => other == null
      ? this
      : SuccessColors(
          Color.lerp(container, other.container, t)!,
          Color.lerp(onContainer, other.onContainer, t)!,
        );
}

ThemeData appTheme(Brightness brightness, {bool contrast = false}) {
  ColorScheme palette(Color seed) => ColorScheme.fromSeed(
    seedColor: seed,
    brightness: brightness,
    contrastLevel: contrast ? 1 : 0,
  );
  final c = palette(const Color(0xff006a78));
  final success = palette(const Color(0xff2e7d32));
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: c,
    extensions: [
      SuccessColors(success.primaryContainer, success.onPrimaryContainer),
    ],
    fontFamily: 'Google Sans',
    fontFamilyFallback: const [
      'Microsoft YaHei UI',
      'Microsoft YaHei',
      'Noto Sans CJK SC',
      'sans-serif',
    ],
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
  );
  return base.copyWith(
    scaffoldBackgroundColor: c.surface,
    splashFactory: InkRipple.splashFactory,
    iconTheme: IconThemeData(color: c.onSurfaceVariant, size: 24, weight: 420),
    textTheme: base.textTheme.copyWith(
      headlineSmall: base.textTheme.headlineSmall!.copyWith(
        fontWeight: FontWeight.w600,
      ),
      titleLarge: base.textTheme.titleLarge!.copyWith(
        fontWeight: FontWeight.w600,
        fontSize: 20,
      ),
      titleMedium: base.textTheme.titleMedium!.copyWith(
        fontWeight: FontWeight.w600,
      ),
      displayLarge: base.textTheme.displayLarge!.copyWith(
        fontFeatures: numbers,
        fontWeight: FontWeight.w600,
        letterSpacing: -1.5,
      ),
      displayMedium: base.textTheme.displayMedium!.copyWith(
        fontFeatures: numbers,
        fontWeight: FontWeight.w600,
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: c.surfaceContainerLow,
      minWidth: 88,
      minExtendedWidth: 204,
      groupAlignment: -1,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.surfaceContainer,
      elevation: 0,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 56),
        textStyle: base.textTheme.titleMedium,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        minimumSize: const Size(48, 48),
        visualDensity: VisualDensity.standard,
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
      filled: true,
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size.square(48)),
    ),
    dividerTheme: DividerThemeData(color: c.outlineVariant, space: 1),
  );
}

extension Styles on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get type => Theme.of(this).textTheme;
  bool get largeText => MediaQuery.textScalerOf(this).scale(16) > 21;
}
