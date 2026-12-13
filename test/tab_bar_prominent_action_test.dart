import 'package:adaptive_platform_ui/adaptive_platform_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  var pressed = 0;
  final action = AdaptiveTabBarProminentAction(
    icon: 'assets/images/mark.png',
    label: 'Home',
    onPressed: () => pressed++,
    style: AdaptiveTabBarProminentActionStyle.disc,
    color: const Color(0xFF0A0A0A),
  );

  Widget scaffold() => MaterialApp(
    home: AdaptiveScaffold(
      body: const SizedBox.expand(),
      bottomNavigationBar: AdaptiveBottomNavigationBar(
        selectedIndex: 0,
        onTap: (_) {},
        prominentAction: action,
        items: const [
          AdaptiveNavigationDestination(icon: 'house', label: 'Home'),
          AdaptiveNavigationDestination(icon: 'person', label: 'Profile'),
        ],
      ),
    ),
  );

  void onIOS(int version) {
    PlatformInfo.debugIsIOSOverride = true;
    PlatformInfo.debugIOSVersionOverride = version;
    addTearDown(() {
      PlatformInfo.debugIsIOSOverride = null;
      PlatformInfo.debugIOSVersionOverride = null;
    });
  }

  setUp(() => pressed = 0);

  testWidgets('iOS 27 hands the prominent action to the native bar', (
    tester,
  ) async {
    onIOS(27);
    expect(PlatformInfo.isIOS27OrHigher(), isTrue);
    await tester.pumpWidget(scaffold());

    final bar = tester.widget<IOS26NativeTabBar>(
      find.byType(IOS26NativeTabBar),
    );
    expect(bar.prominentAction, same(action));
    bar.prominentAction!.onPressed();
    expect(pressed, 1);
  });

  testWidgets('iOS 26 builds the plain bar without it', (tester) async {
    onIOS(26);
    expect(PlatformInfo.isIOS27OrHigher(), isFalse);
    await tester.pumpWidget(scaffold());

    final bar = tester.widget<IOS26NativeTabBar>(
      find.byType(IOS26NativeTabBar),
    );
    expect(bar.prominentAction, isNull);
  });

  test('copyWith keeps the prominent action', () {
    final bar = AdaptiveBottomNavigationBar(prominentAction: action);
    expect(bar.copyWith(selectedIndex: 1).prominentAction, same(action));
  });
}
