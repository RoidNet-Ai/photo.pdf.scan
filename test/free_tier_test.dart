import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_pdf_scan/free_tier.dart';
import 'package:photo_pdf_scan/pdf_engine.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  test('free pages: 10 per document, rewarded adds 10, capped at 30', () {
    expect(FreeTier.freePagesPerDocument, 10);
    expect(FreeTier.allowedPages(pro: false, rewardedExtra: 0), 10);
    expect(FreeTier.allowedPages(pro: false, rewardedExtra: 10), 20);
    expect(FreeTier.allowedPages(pro: false, rewardedExtra: 99), 30);
    expect(FreeTier.allowedPages(pro: true, rewardedExtra: 0), 30);
    expect(
      FreeTier.canExportPages(pro: false, rewardedExtra: 0, pages: 10),
      isTrue,
    );
    expect(
      FreeTier.canExportPages(pro: false, rewardedExtra: 0, pages: 11),
      isFalse,
    );
    expect(
      FreeTier.canExportPages(pro: false, rewardedExtra: 10, pages: 20),
      isTrue,
    );
    expect(
      FreeTier.canExportPages(pro: true, rewardedExtra: 0, pages: 30),
      isTrue,
    );
    expect(PdfSettings.maxPages, 30);
  });

  test('page allowance grants stack to the cap and reset per document', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final allowance = container.read(pageAllowanceProvider.notifier);
    expect(container.read(pageAllowanceProvider), 0);
    allowance.grantRewarded();
    expect(container.read(pageAllowanceProvider), 10);
    allowance.grantRewarded();
    allowance.grantRewarded();
    expect(container.read(pageAllowanceProvider), 20);
    allowance.reset();
    expect(container.read(pageAllowanceProvider), 0);
  });

  test('rewarded guide unlocks are capped per day', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final unlocks = container.read(guideUnlocksProvider.notifier);
    await unlocks.unlock('visa');
    await unlocks.unlock('employer');
    expect(container.read(guideUnlocksProvider), {'visa', 'employer'});
    expect(unlocks.canUnlockMore, isFalse);
    await unlocks.unlock('expense');
    expect(container.read(guideUnlocksProvider), {'visa', 'employer'});
  });
}
