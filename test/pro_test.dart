import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_pdf_scan/iap_config.dart';
import 'package:photo_pdf_scan/pro.dart';
import 'package:photo_pdf_scan/upgrade/pro_store.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:photo_pdf_scan/l10n/app_localizations.dart';

import 'l10n_guard.dart';

void main() {
  setUp(() => ProStore.instance.debugReset());
  tearDown(() => ProStore.instance.debugReset());
  test('the paywall needs a real SKU, price and localized benefits', () {
    final good = StoreOffer(
      id: IAPConfig.yearly,
      price: '12',
      benefits: const [StoreBenefit(en: 'Benefit', ar: 'ميزة')],
      openPurchase: () async {},
    );
    final empty = StoreOffer(
      id: IAPConfig.yearly,
      price: '12',
      benefits: const [],
      openPurchase: () async {},
    );
    final wrong = StoreOffer(
      id: 'other',
      price: '12',
      benefits: good.benefits,
      openPurchase: () async {},
    );
    final noPrice = StoreOffer(
      id: IAPConfig.yearly,
      price: '',
      benefits: good.benefits,
      openPurchase: () async {},
    );
    expect(purchasableOffer(null), isNull);
    expect(purchasableOffer([]), isNull);
    expect(purchasableOffer([empty, wrong, noPrice]), isNull);
    expect(purchasableOffer([empty, good]), good);
  });
  test('Arabic app strings contain no Latin words', () {
    final map = jsonDecode(
      File('lib/l10n/app_ar.arb').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(
      map,
      isNotEmpty,
      reason: 'the subject of this test must not be empty, or it passes over nothing',
    );
    for (final item in map.entries.where((e) => !e.key.startsWith('@'))) {
      final text = userVisibleText(item.value as String);
      expect(RegExp(r'[A-Za-z]').hasMatch(text), isFalse, reason: item.key);
    }
  });

  testWidgets(
    'eligible intro shows once, but locked taps may open the same offer later',
    (tester) async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final valid = StoreOffer(
        id: IAPConfig.yearly,
        price: '12',
        benefits: const [
          StoreBenefit(en: 'Keep a private history', ar: 'الاحتفاظ بسجل خاص'),
        ],
        openPurchase: () async {},
      );
      final container = ProviderContainer(
        overrides: [
          proOffersProvider.overrideWith((_) async => [valid]),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => Column(
                  children: [
                    TextButton(
                      onPressed: () =>
                          container.read(purchaseIntroProvider).finish(context),
                      child: const Text('Finish first result'),
                    ),
                    PaidFeatureTile(
                      title: 'Private history',
                      unlocked: false,
                      onOpen: () => fail('Feature must be locked'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final title = find.text('Explore the full version');
      expect(title, findsNothing);
      await tester.tap(find.text('Finish first result'));
      await tester.pumpAndSettle();
      expect(title, findsOneWidget);
      expect(find.text('All six paperwork guides, with their checklists and samples'), findsOneWidget);
      await tester.tap(find.text('Continue for free'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish first result'));
      await tester.pumpAndSettle();
      expect(title, findsNothing);
      await tester.tap(find.text('Private history'));
      await tester.pumpAndSettle();
      expect(title, findsOneWidget);
    },
  );

  testWidgets('paywall lists the four plans with store prices only', (
    tester,
  ) async {
    StoreOffer plan(String id, String price) => StoreOffer(
      id: id,
      price: price,
      benefits: const [StoreBenefit(en: 'Benefit', ar: 'ميزة')],
      openPurchase: () async {},
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ProPage(
          offers: [
            plan(IAPConfig.weekly, 'w-price'),
            plan(IAPConfig.monthly, 'm-price'),
            plan(IAPConfig.yearly, 'y-price'),
            plan(IAPConfig.lifetime, 'l-price'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final label in ['Weekly', 'Monthly', 'Yearly', 'Lifetime']) {
      await tester.scrollUntilVisible(
        find.text(label),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(label), findsOneWidget, reason: label);
    }
    for (final price in ['w-price', 'm-price', 'y-price', 'l-price']) {
      await tester.scrollUntilVisible(
        find.text(price),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(price), findsOneWidget, reason: price);
    }
    await tester.scrollUntilVisible(
      find.text('Restore purchases'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Restore purchases'), findsOneWidget);
    expect(find.text('Terms and disclaimer'), findsOneWidget);
    expect(find.text('App privacy'), findsOneWidget);
  });
}
