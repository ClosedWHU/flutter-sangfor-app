import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/sangfor/models.dart';
import 'package:fl_clash/sangfor/providers.dart';
import 'package:fl_clash/views/accounts/accounts.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/preferences.dart';
import '../helpers/test_app.dart';

void main() {
  setUp(() async => mockPreferences());

  testWidgets(
    'an aTrust account can clear its login domain and remain connectable',
    (tester) async {
      const size = Size(1200, 1000);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = ProviderContainer(
        overrides: [viewSizeProvider.overrideWithBuild((_, _) => size)],
      );
      addTearDown(container.dispose);
      const account = SangforAccount(
        id: 'account',
        label: 'Work',
        type: SangforAccountType.atrust,
        server: 'https://vpn.example.com',
        username: 'user',
        password: 'secret',
        loginDomain: 'incorrect-domain',
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            child: Builder(
              builder: (context) => FilledButton(
                onPressed: () => showFormSheet<void>(
                  context: context,
                  builder: (_) => const AccountForm(account: account),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final domainField = find.descendant(
        of: find.widgetWithText(FormRow, 'Login domain'),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(domainField, '   ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.byType(AccountForm), findsNothing);
      final saved = container.read(sangforAccountsProvider).currentAccount!;
      expect(saved.loginDomain, isEmpty);
      expect(saved.canConnect, isTrue);
      expect(
        await preferences.getSangforAccountsJson(),
        contains('"loginDomain":""'),
      );
    },
  );
}
