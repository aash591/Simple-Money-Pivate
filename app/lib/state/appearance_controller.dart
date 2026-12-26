import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/aurora_wallpaper.dart';
import '../data/backup/wallpaper_sync_local.dart';
import '../ui/theme/app_theme.dart';
import 'pro_controller.dart';

/// The saved style, accent (null when none was picked), light or dark, and
/// whether dark is the true-black one.
typedef SavedLook = ({
  AppStyle style,
  Color? accent,
  ThemeMode mode,
  bool black,
});

class AppearanceController extends ValueNotifier<ThemeMode> {
  AppearanceController() : super(ThemeMode.system) {
    _lastUnlocked = ProController.instance.featuresUnlocked;
    ProController.instance.addListener(_entitlementChanged);
  }
  late bool _lastUnlocked;
  static const _previewStyleKey = 'pro_preview_saved_style';
  static const _previewAccentKey = 'pro_preview_saved_accent';
  static const _previewWallpaperKey = 'pro_preview_saved_wallpaper';
  static const _freeAccentKey = 'free_accent_color';
  static const _freeColors = [
    accent,
    Color(0xff087cff),
    Color(0xffce397e),
    Color(0xffd63e42),
  ];

  bool get _savingPreview =>
      ProController.instance.previewActive &&
      !ProController.instance.isPro &&
      ProController.instance.featureLimitsEnabled;

  void _entitlementChanged() {
    final unlocked = ProController.instance.featuresUnlocked;
    if (unlocked == _lastUnlocked) return;
    _lastUnlocked = unlocked;
    // The shared Pro preview owns the expiry. Reload the saved look on an
    // entitlement transition; tagged preview choices remain saved but hidden.
    if (!_disposed) unawaited(restore());
  }

  Color _accentColor = accent;
  Color? _accentPreview;
  Object? _accentPreviewSession;

  /// A picker can temporarily tint the entire app without writing preferences,
  /// starting a trial, changing the saved free color or notifying Drive.
  Color get accentColor => _accentPreview ?? _accentColor;
  bool get isPreviewingAccent => _accentPreview != null;

  Object beginAccentPreview() {
    final session = Object();
    _accentPreviewSession = session;
    return session;
  }

  void previewAccent(Object session, Color color) {
    if (_disposed ||
        _accentPreviewSession != session ||
        _accentPreview == color) {
      return;
    }
    _accentPreview = color;
    notifyListeners();
  }

  void endAccentPreview(Object session) {
    if (_disposed || _accentPreviewSession != session) return;
    _accentPreviewSession = null;
    if (_accentPreview == null) return;
    _accentPreview = null;
    notifyListeners();
  }

  AppStyle style = freeStyle;

  /// Dark with true-black cards; only ever on while the mode is dark.
  bool black = false;

  /// A picture shown behind the Aurora style instead of its glow, and how
  /// much it is dimmed (0 to 1) so text stays easy to read.
  String? wallpaperPath;
  Future<String?> Function()? wallpaperSyncOwner;
  VoidCallback? onWallpaperSelected;
  double wallpaperDim = defaultWallpaperDim;
  static const defaultWallpaperDim = .45;

  bool _disposed = false;
  int _revision = 0;

  // Preserve the user's previous free accent during the shared Pro preview.
  Color _freeAccent = accent;
  static const freeStyle = AppStyle.simple;

  Future<void> _persistStyle(
    SharedPreferences prefs,
    AppStyle style, {
    required bool sample,
  }) async {
    final tagged = sample && style != freeStyle;
    await prefs.setBool(_previewStyleKey, tagged);
    await prefs.setString('ui_style', style.name);
  }

  Future<void> _persistAccent(
    SharedPreferences prefs,
    Color color, {
    required bool sample,
  }) async {
    final tagged = sample && !_freeColors.contains(color);
    if (!tagged) _freeAccent = color;
    await prefs.setInt(_freeAccentKey, _freeAccent.toARGB32());
    await prefs.setBool(_previewAccentKey, tagged);
    await prefs.setInt('accent_color', color.toARGB32());
  }

  Future<void> _persistWallpaper(
    SharedPreferences prefs,
    String? path, {
    required bool sample,
  }) async {
    await prefs.setBool(_previewWallpaperKey, sample && path != null);
    if (path == null) {
      if (!await prefs.remove('aurora_wallpaper'))
        throw StateError('Could not save wallpaper preference.');
    } else {
      if (!await prefs.setString('aurora_wallpaper', path))
        throw StateError('Could not save wallpaper preference.');
    }
  }

  static String? _effectiveWallpaper(SharedPreferences prefs) {
    if (prefs.getBool(_previewWallpaperKey) == true &&
        !ProController.instance.featuresUnlocked)
      return null;
    final wallpaper = prefs.getString('aurora_wallpaper');
    return wallpaper != null && AuroraWallpaper.exists(wallpaper, prefs)
        ? wallpaper
        : null;
  }

  /// Settings read before the app starts, so the first frame already has
  /// the saved look instead of switching to it a moment after launch.
  static SharedPreferences? _preloaded;

  /// Reads the saved look ahead of `runApp`.
  static Future<void> preload() async {
    try {
      _preloaded = await SharedPreferences.getInstance();
    } catch (_) {
      // [restore] reads them later instead.
    }
  }

  /// Applies the saved look at once when [preload] has run; otherwise reads
  /// it in the background like [restore].
  void restoreNow() {
    final prefs = _preloaded;
    if (prefs == null) {
      restore();
    } else {
      _apply(prefs);
    }
  }

  Future<void> restore() async {
    final revision = _revision;
    final prefs = await SharedPreferences.getInstance();
    if (_disposed || revision != _revision) return;
    _apply(prefs);
  }

  /// The look as saved, read without a controller: the home screen widgets
  /// use this too, so they always match the app. An accent never picked, or
  /// not a solid colour, is null.
  static SavedLook savedLook(SharedPreferences prefs) {
    final mode = ThemeMode.values.firstWhere(
      (mode) => mode.name == prefs.getString('theme_mode'),
      orElse: () => ThemeMode.system,
    );
    final unlocked = ProController.instance.featuresUnlocked;
    final savedColor = prefs.getInt('accent_color');
    final color = !unlocked && prefs.getBool(_previewAccentKey) == true
        ? prefs.getInt(_freeAccentKey) ?? accent.toARGB32()
        : savedColor;
    return (
      style: !unlocked && prefs.getBool(_previewStyleKey) == true
          ? freeStyle
          : AppStyle.values.firstWhere(
              (style) => style.name == prefs.getString('ui_style'),
              // An upgrade or preview grants choices, not a new look.
              orElse: () => freeStyle,
            ),
      accent: color != null && color >= 0xff000000 && color <= 0xffffffff
          ? Color(color)
          : null,
      mode: mode,
      black: mode == ThemeMode.dark && (prefs.getBool('black_theme') ?? false),
    );
  }

  void _apply(SharedPreferences prefs) {
    final look = savedLook(prefs);
    style = look.style;
    _accentColor = look.accent ?? accent;
    final free = prefs.getInt(_freeAccentKey);
    _freeAccent = free != null && free >= 0xff000000 && free <= 0xffffffff
        ? Color(free)
        : _accentColor;
    wallpaperPath = _effectiveWallpaper(prefs);
    wallpaperDim =
        (prefs.getDouble('aurora_wallpaper_dim') ?? defaultWallpaperDim).clamp(
          0.0,
          .85,
        );
    // Left behind by the removed Home glow switch; the glow is always on now.
    prefs.remove('home_glow');
    value = look.mode;
    black = look.black;
    notifyListeners();
  }

  /// [black] picks the true-black style of dark; any other mode drops it.
  Future<void> setMode(ThemeMode mode, {bool black = false}) async {
    _revision++;
    final modeChanged = value != mode;
    this.black = mode == ThemeMode.dark && black;
    value = mode; // Notifies when the mode changed.
    if (!modeChanged) notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('theme_mode', mode.name);
    await prefs.setBool('black_theme', this.black);
  }

  /// User selection from either appearance picker. A glass style starts in
  /// dark when it is selected from a light look. Keep a dark system choice
  /// unchanged for Glassy; Aurora has its existing explicit dark default.
  Future<void> chooseStyle(
    AppStyle next, {
    required Brightness currentBrightness,
  }) async {
    if (next != freeStyle && !ProController.instance.featuresUnlocked) return;
    if ((next == AppStyle.glassy && currentBrightness == Brightness.light) ||
        (next == AppStyle.aurora && (value != ThemeMode.dark || black))) {
      await setMode(ThemeMode.dark);
    }
    if (style != next &&
        (next == freeStyle || ProController.instance.featuresUnlocked)) {
      await setStyle(next);
    }
  }

  /// Saves the choice, including a tagged choice made during the 48-hour preview.
  Future<void> setStyle(AppStyle style) async {
    _revision++;
    this.style = style;
    final sample = _savingPreview;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await _persistStyle(prefs, style, sample: sample);
  }

  /// Shows [path] behind the Aurora style, or the glow again when null.
  Future<void> setWallpaper(String? path, {bool syncOrigin = false}) async {
    _revision++;
    wallpaperPath = path;
    notifyListeners();
    final sample = _savingPreview;
    final prefs = await SharedPreferences.getInstance();
    await _persistWallpaper(prefs, path, sample: sample);
    if (!syncOrigin) {
      String? owner;
      try {
        owner = await wallpaperSyncOwner?.call();
      } catch (_) {
        owner = 'unverified';
      }
      await WallpaperSyncLocal.select(prefs, path, owner);
      onWallpaperSelected?.call();
    }
  }

  Future<void> setWallpaperDim(double dim) async {
    _revision++;
    wallpaperDim = dim.clamp(0.0, .85);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('aurora_wallpaper_dim', wallpaperDim);
  }

  Future<void> setAccent(Color color) async {
    _revision++;
    _accentColor = color;
    final sample = _savingPreview;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await _persistAccent(prefs, color, sample: sample);
  }

  @override
  void dispose() {
    _disposed = true;
    ProController.instance.removeListener(_entitlementChanged);
    super.dispose();
  }
}

class AppearanceScope extends InheritedNotifier<AppearanceController> {
  const AppearanceScope({
    super.key,
    required AppearanceController controller,
    required super.child,
  }) : super(notifier: controller);

  static AppearanceController of(BuildContext context) => maybeOf(context)!;

  static AppearanceController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppearanceScope>()?.notifier;
}
