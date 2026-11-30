import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/views/navigation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('no navigation view carries a global key of its own', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (value) {
          context = value;
          return const SizedBox();
        },
      ),
    );

    final items = navigation.getItems(openLogs: true, hasProxies: true);

    for (final item in items) {
      expect(item.builder(context).key, isNot(isA<GlobalKey>()));
    }
  });

  List<PageLabel> labelsFor(
    NavigationItemMode mode, {
    bool capturing = false,
  }) => [
    for (final item in navigation.getItems(
      openLogs: true,
      hasProxies: true,
      capturing: capturing,
    ))
      if (item.modes.contains(mode)) item.label,
  ];

  test('the desktop and mobile bars expose only Sangfor pages', () {
    for (final mode in [
      NavigationItemMode.desktop,
      NavigationItemMode.mobile,
    ]) {
      expect(labelsFor(mode), [
        PageLabel.dashboard,
        PageLabel.profiles,
        PageLabel.tools,
      ]);
    }
    for (final label in [
      PageLabel.proxies,
      PageLabel.requests,
      PageLabel.resources,
      PageLabel.logs,
    ]) {
      expect(labelsFor(NavigationItemMode.desktop), isNot(contains(label)));
    }
  });
}
