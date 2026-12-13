import 'package:cupertino_ui/cupertino_ui.dart';
import 'adaptive_scaffold.dart';

/// How the native bar draws an [AdaptiveTabBarProminentAction].
enum AdaptiveTabBarProminentActionStyle {
  /// The icon drawn in its own colours, clipped to a disc filled with
  /// [AdaptiveTabBarProminentAction.color] (an `.alwaysOriginal` image).
  disc,

  /// The system's prominent glass, tinted with
  /// [AdaptiveTabBarProminentAction.color]; the icon's light parts become a
  /// template glyph the system colours.
  glass,
}

/// A detached round button at the trailing end of the native iOS 27+ tab
/// bar, like Apple Music's. It is an action, not a tab: tapping it never
/// changes the selected tab, it calls [onPressed].
///
/// Drawn only by the native bar on iOS 27 and later
/// (`UITabBarController.prominentTabIdentifier`). Everywhere else it is
/// ignored and the bar is drawn exactly as without it.
@immutable
class AdaptiveTabBarProminentAction {
  const AdaptiveTabBarProminentAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.style = AdaptiveTabBarProminentActionStyle.glass,
    this.color,
  });

  /// A Flutter asset path (`assets/images/mark.png`) or an SF Symbol name.
  final String icon;

  /// What assistive technology announces for the button.
  final String label;

  /// Called when the button is tapped.
  final VoidCallback onPressed;

  /// Disc or tinted glass ([AdaptiveTabBarProminentActionStyle]).
  final AdaptiveTabBarProminentActionStyle style;

  /// The disc's fill or the glass tint. Null leaves the system's.
  final Color? color;
}

/// Configuration for an adaptive bottom navigation bar
///
/// This class holds the configuration for the bottom navigation bar in [AdaptiveScaffold].
/// The actual rendering is platform-specific:
/// - iOS 26+ with useNativeBottomBar: Native UITabBar with Liquid Glass effects
/// - iOS 26+ without useNativeBottomBar: CupertinoTabBar (custom or auto-generated)
/// - iOS <26: CupertinoTabBar (custom or auto-generated)
/// - Android: NavigationBar (custom or auto-generated)
///
/// You can provide custom bottom navigation bars using [cupertinoTabBar] or [bottomNavigationBar]:
/// - If [cupertinoTabBar] is provided: Uses custom CupertinoTabBar on iOS (when useNativeBottomBar is false or iOS <26)
/// - If [bottomNavigationBar] is provided: Uses custom NavigationBar/BottomNavigationBar on Android
/// - Otherwise: Builds bottom navigation bar from [items]
class AdaptiveBottomNavigationBar {
  /// Creates an adaptive bottom navigation bar configuration
  const AdaptiveBottomNavigationBar({
    this.items,
    this.selectedIndex,
    this.onTap,
    this.useNativeBottomBar = true,
    this.cupertinoTabBar,
    this.bottomNavigationBar,
    this.selectedItemColor,
    this.unselectedItemColor,
    this.prominentAction,
  });

  /// Navigation items for bottom navigation bar
  /// These will be used to build the platform-specific navigation items if custom
  /// bars are not provided.
  final List<AdaptiveNavigationDestination>? items;

  /// Currently selected item index
  /// If null, no item will be selected
  final int? selectedIndex;

  /// Called when a navigation item is tapped
  /// If null, navigation will not be interactive
  final ValueChanged<int>? onTap;

  /// Use native iOS 26 bottom bar (iOS 26+ only)
  /// - When true (default): Uses native iOS 26 UITabBar with Liquid Glass effect
  /// - When false: Uses CupertinoTabBar (custom if provided, otherwise auto-generated)
  ///
  /// For iOS <26, this parameter is ignored and CupertinoTabBar is always used.
  ///
  /// If true, [cupertinoTabBar] will be ignored on iOS 26+ and native tab bar will be shown.
  /// For iOS <26, if [cupertinoTabBar] is provided, it will be used regardless of this setting.
  final bool useNativeBottomBar;

  /// Custom CupertinoTabBar for iOS
  ///
  /// When provided:
  /// - iOS 26+ with useNativeBottomBar=false: Uses this custom tab bar
  /// - iOS 26+ with useNativeBottomBar=true: Ignored, native tab bar is shown
  /// - iOS <26: Always uses this custom tab bar
  ///
  /// If not provided, a tab bar will be auto-generated from [items].
  ///
  /// Ignored on Android platforms.
  final CupertinoTabBar? cupertinoTabBar;

  /// Custom NavigationBar or BottomNavigationBar for Android
  ///
  /// When provided, this custom navigation bar will be used instead of building one
  /// from [items].
  ///
  /// Ignored on iOS platforms.
  final Widget? bottomNavigationBar;

  /// Color for the selected navigation item
  ///
  /// When provided:
  /// - iOS (native/CupertinoTabBar): Sets activeColor
  /// - Android (NavigationBar): Sets indicatorColor
  ///
  /// If null, uses platform defaults.
  final Color? selectedItemColor;

  /// Color for unselected navigation items
  ///
  /// When provided:
  /// - iOS (native/CupertinoTabBar): Sets inactiveColor
  /// - Android (NavigationBar): Not directly supported, but can affect icon colors
  ///
  /// If null, uses platform defaults.
  final Color? unselectedItemColor;

  /// A detached round button at the bar's trailing end, drawn by the native
  /// bar on iOS 27+ only ([AdaptiveTabBarProminentAction]).
  final AdaptiveTabBarProminentAction? prominentAction;

  /// Creates a copy of this bottom navigation bar with the given fields replaced
  AdaptiveBottomNavigationBar copyWith({
    List<AdaptiveNavigationDestination>? items,
    int? selectedIndex,
    ValueChanged<int>? onTap,
    bool? useNativeBottomBar,
    CupertinoTabBar? cupertinoTabBar,
    Widget? bottomNavigationBar,
    Color? selectedItemColor,
    Color? unselectedItemColor,
    AdaptiveTabBarProminentAction? prominentAction,
  }) {
    return AdaptiveBottomNavigationBar(
      items: items ?? this.items,
      selectedIndex: selectedIndex ?? this.selectedIndex,
      onTap: onTap ?? this.onTap,
      useNativeBottomBar: useNativeBottomBar ?? this.useNativeBottomBar,
      cupertinoTabBar: cupertinoTabBar ?? this.cupertinoTabBar,
      bottomNavigationBar: bottomNavigationBar ?? this.bottomNavigationBar,
      selectedItemColor: selectedItemColor ?? this.selectedItemColor,
      unselectedItemColor: unselectedItemColor ?? this.unselectedItemColor,
      prominentAction: prominentAction ?? this.prominentAction,
    );
  }
}
