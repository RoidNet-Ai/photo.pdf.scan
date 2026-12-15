import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'pdf_engine.dart';
import 'ui_shared.dart';

/// The free tier, in one place so the UI counters and the gates cannot
/// drift apart.
///
/// Guides: 2 of the 6 paperwork guides are open (about 35%). A rewarded ad
/// opens 1 more guide, at most [maxRewardedGuidesPerDay] per day, so ads
/// alone never open the whole set; the rest is Pro.
/// Pages: a free document may hold [freePagesPerDocument] pages (35% of
/// the 30-page maximum, rounded). A rewarded ad adds [rewardedPages] more
/// pages to the current document, repeatable until the 30-page maximum.
/// Pro removes both limits and all ads.
abstract final class FreeTier {
  static const freeGuideCount = 2;
  static const totalGuideCount = 6;
  static const maxRewardedGuidesPerDay = 2;
  static const freePagesPerDocument = 10;
  static const rewardedPages = 10;

  /// Guides open without Pro or a rewarded unlock: the first
  /// [freeGuideCount] in the shipped order.
  static bool isGuideFree(int index) => index < freeGuideCount;

  /// Pages this user may put in one document right now.
  static int allowedPages({required bool pro, required int rewardedExtra}) {
    if (pro) return PdfSettings.maxPages;
    final allowed = freePagesPerDocument + rewardedExtra;
    return allowed > PdfSettings.maxPages ? PdfSettings.maxPages : allowed;
  }

  static bool canExportPages({
    required bool pro,
    required int rewardedExtra,
    required int pages,
  }) =>
      pages <= allowedPages(pro: pro, rewardedExtra: rewardedExtra);
}

/// Rewarded guide unlocks for today, persisted so closing the app does not
/// reset the daily cap. A new day starts empty.
class GuideUnlocks extends Notifier<Set<String>> {
  static const _dateKey = 'free_tier.guide_unlock_date';
  static const _idsKey = 'free_tier.guide_unlock_ids';

  Future<void>? _restoring;

  @override
  Set<String> build() {
    _restoring = Future.microtask(_restore);
    return const {};
  }

  String get _today {
    final now = DateTime.now();
    return '${now.year}-${now.month}-${now.day}';
  }

  Future<void> _restore() async {
    try {
      final prefs = ref.read(prefsProvider);
      if (await prefs.getString(_dateKey) != _today) return;
      final ids = await prefs.getString(_idsKey);
      if (ids == null || ids.isEmpty || !ref.mounted) return;
      state = {
        ...state,
        ...ids.split(',').where((id) => id.isNotEmpty),
      };
    } catch (_) {
      // No stored unlocks is a safe free state.
    }
  }

  bool get canUnlockMore =>
      state.length < FreeTier.maxRewardedGuidesPerDay;

  Future<void> unlock(String guideId) async {
    await _restoring;
    if (state.contains(guideId) || !canUnlockMore) return;
    state = {...state, guideId};
    try {
      final prefs = ref.read(prefsProvider);
      await prefs.setString(_dateKey, _today);
      await prefs.setString(_idsKey, state.join(','));
    } catch (_) {
      // The unlock still holds for this session.
    }
  }
}

final guideUnlocksProvider = NotifierProvider<GuideUnlocks, Set<String>>(
  GuideUnlocks.new,
);

/// Extra pages a rewarded ad granted the current document. Reset when the
/// draft is cleared or replaced, so the grant belongs to one document.
class PageAllowance extends Notifier<int> {
  @override
  int build() => 0;

  void grantRewarded() {
    final next = state + FreeTier.rewardedPages;
    final cap = PdfSettings.maxPages - FreeTier.freePagesPerDocument;
    state = next > cap ? cap : next;
  }

  void reset() => state = 0;
}

final pageAllowanceProvider = NotifierProvider<PageAllowance, int>(
  PageAllowance.new,
);

