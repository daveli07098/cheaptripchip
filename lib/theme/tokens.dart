import 'package:flutter/material.dart';

/// Spacing scale (logical px). Use these for padding, gaps and margins
/// instead of ad-hoc numbers so screens share one rhythm.
abstract final class AppSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Corner radii. Pills (chips, buttons, tags) use [StadiumBorder] /
/// [pill] instead of a number.
abstract final class AppRadius {
  /// Thumbnails, small tiles, tags.
  static const double sm = 12;

  /// Cards, inputs, list tiles, snack bars.
  static const double md = 16;

  /// Sheets and dialogs.
  static const double lg = 24;

  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgAll = BorderRadius.all(Radius.circular(lg));

  /// Fully rounded ends, for shapes that need an [OutlinedBorder].
  static const StadiumBorder pill = StadiumBorder();
}

/// App-specific colours that [ColorScheme] has no role for. Registered on
/// both themes; read with [AppColors.of], which falls back to the defaults
/// for the ambient brightness when a test pumps a bare `MaterialApp`.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.inbox,
    required this.onInbox,
    required this.inboxContainer,
    required this.rating,
    required this.success,
  });

  static const AppColors light = AppColors(
    inbox: Color(0xFF2F6FDB),
    onInbox: Color(0xFFFFFFFF),
    inboxContainer: Color(0xFFE3EDFF),
    rating: Color(0xFFC98A00),
    success: Color(0xFF1E8E5A),
  );

  static const AppColors dark = AppColors(
    inbox: Color(0xFF7FA8FF),
    onInbox: Color(0xFF0B1A36),
    inboxContainer: Color(0xFF1E2A44),
    rating: Color(0xFFC98A00),
    success: Color(0xFF5ED39A),
  );

  /// Accent for the Inbox (unfiled finds): tags, badges, suggestion chips.
  final Color inbox;

  /// Text/icons on a solid [inbox] fill.
  final Color onInbox;

  /// Soft Inbox background (tag pill, Inbox card); text on it uses [inbox].
  final Color inboxContainer;

  /// Public (Google-style) star rating.
  final Color rating;

  /// Positive confirmation (saved, filed, location confirmed).
  final Color success;

  static AppColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppColors>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  AppColors copyWith({
    Color? inbox,
    Color? onInbox,
    Color? inboxContainer,
    Color? rating,
    Color? success,
  }) => AppColors(
    inbox: inbox ?? this.inbox,
    onInbox: onInbox ?? this.onInbox,
    inboxContainer: inboxContainer ?? this.inboxContainer,
    rating: rating ?? this.rating,
    success: success ?? this.success,
  );

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      inbox: Color.lerp(inbox, other.inbox, t)!,
      onInbox: Color.lerp(onInbox, other.onInbox, t)!,
      inboxContainer: Color.lerp(inboxContainer, other.inboxContainer, t)!,
      rating: Color.lerp(rating, other.rating, t)!,
      success: Color.lerp(success, other.success, t)!,
    );
  }
}
