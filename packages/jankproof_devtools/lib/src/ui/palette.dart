import 'package:flutter/material.dart';

/// The tab's chart and status colours, picked for the current theme so
/// they keep enough contrast on DevTools' light and dark backgrounds.
@immutable
class JankPalette {
  const JankPalette._({
    required this.ui,
    required this.raster,
    required this.jank,
    required this.good,
    required this.warning,
    required this.screens,
  });

  /// Bars for UI thread time.
  final Color ui;

  /// Bars for raster thread time.
  final Color raster;

  /// Anything over the frame budget.
  final Color jank;

  /// A proven improvement.
  final Color good;

  /// Warnings: a finding to look at, a result that can't be trusted.
  final Color warning;

  /// Bands under the chart, one colour per screen.
  final List<Color> screens;

  static const light = JankPalette._(
    ui: Color(0xFF1F6FC5),
    raster: Color(0xFF00806F),
    jank: Color(0xFFC62828),
    good: Color(0xFF1B7A43),
    warning: Color(0xFFA85400),
    screens: [
      Color(0xFF6A55B0),
      Color(0xFFB35C00),
      Color(0xFF4A7F32),
      Color(0xFFA8457A),
      Color(0xFF2B6CB0),
      Color(0xFF8A6A00),
    ],
  );

  static const dark = JankPalette._(
    ui: Color(0xFF6FB1F2),
    raster: Color(0xFF4FD1BE),
    jank: Color(0xFFFF7A7A),
    good: Color(0xFF5FD08F),
    warning: Color(0xFFFFB45C),
    screens: [
      Color(0xFFB4A5E8),
      Color(0xFFF2A65A),
      Color(0xFF94CF78),
      Color(0xFFE69CC4),
      Color(0xFF7FB2EA),
      Color(0xFFE0C35A),
    ],
  );

  /// The palette for [context]'s theme brightness.
  static JankPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}
