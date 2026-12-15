import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_config.dart';
import 'iap_config.dart';
import 'upgrade/pro_store.dart';
import 'ui_shared.dart';

class StoreBenefit {
  const StoreBenefit({required this.en, required this.ar});
  final String en, ar;
}

class StoreOffer {
  const StoreOffer({
    required this.id,
    required this.price,
    required this.benefits,
    required this.openPurchase,
  });
  final String id, price;
  final List<StoreBenefit> benefits;
  final Future<void> Function() openPurchase;
}

/// What the paid tier actually contains: all six paperwork guides, the
/// full page limit, and no ads. Nothing else is promised.
const proBenefits = <StoreBenefit>[
  StoreBenefit(
    en: 'All six paperwork guides, with their checklists and samples',
    ar: 'أدلة الأوراق الستة كلها، بقوائمها ونماذجها',
  ),
  StoreBenefit(
    en: 'The full page limit in every document',
    ar: 'حد الصفحات الكامل في كل مستند',
  ),
  StoreBenefit(en: 'No ads', ar: 'بلا إعلانات'),
];

/// The real store plans, in paywall order. Prices are the store's own
/// formatted strings; a plan the store does not return is simply absent,
/// and with no SDK key, no product or no network the list stays empty and
/// the free app keeps working. No price is ever invented here.
final proOffersProvider = FutureProvider<List<StoreOffer>>((ref) async {
  final store = ProStore.instance;
  await store.start();
  if (!store.configured) return const [];
  final offers = <StoreOffer>[];
  for (final id in IAPConfig.allProductIds) {
    final price = await store.priceFor(id);
    if (price == null || price.trim().isEmpty) continue;
    offers.add(
      StoreOffer(
        id: id,
        price: price,
        benefits: proBenefits,
        openPurchase: () async {
          await store.buy(id);
        },
      ),
    );
  }
  return offers;
});

/// True when the paid tier is active (live entitlement or cached one).
bool proActive() => ProStore.instance.pro;

bool _validOffer(StoreOffer o) =>
    IAPConfig.allProductIds.contains(o.id) &&
    o.price.trim().isNotEmpty &&
    o.benefits.isNotEmpty &&
    o.benefits.every(
      (b) =>
          b.en.trim().isNotEmpty &&
          b.ar.trim().isNotEmpty &&
          !RegExp(r'[A-Za-z]').hasMatch(b.ar),
    );

/// The first purchasable plan, or null when the store returned none.
StoreOffer? purchasableOffer(List<StoreOffer>? offers) =>
    offers?.where(_validOffer).firstOrNull;

List<StoreOffer> purchasableOffers(List<StoreOffer>? offers) =>
    offers
        ?.where((o) => _validOffer(o) && IAPConfig.productIds.contains(o.id))
        .toList() ??
    const [];

/// The real discount plans, or empty when the store returned none.
List<StoreOffer> discountOffers(List<StoreOffer>? offers) =>
    offers
        ?.where(
          (o) => _validOffer(o) && IAPConfig.discountProductIds.contains(o.id),
        )
        .toList() ??
    const [];

/// Opens the paywall from a locked element or settings. The page always
/// opens so the user sees the benefits, restore and legal links; when the
/// store returned no plans it says so instead of showing invented prices.
Future<void> openProOffer(BuildContext context, WidgetRef ref) async {
  if (proActive()) return;
  List<StoreOffer> offers = purchasableOffers(
    ref.read(proOffersProvider).asData?.value,
  );
  if (offers.isEmpty) {
    try {
      offers = purchasableOffers(await ref.read(proOffersProvider.future));
    } catch (_) {
      offers = const [];
    }
  }
  if (!context.mounted) return;
  await _openPaywall(
    context,
    offers,
    discountOffers(ref.read(proOffersProvider).asData?.value),
  );
}

final purchaseIntroProvider = Provider<PurchaseIntro>(
  (ref) => PurchaseIntro(
    () => ref.read(proOffersProvider).asData?.value,
    () => ref.read(prefsProvider),
    loadOffers: () => ref.read(proOffersProvider.future),
  ),
);

/// The one paywall shown after the first successful export. Never during
/// onboarding, never to a Pro user, and only when the store returned a
/// real plan to show; the seen flag is written before it opens so it can
/// never repeat.
class PurchaseIntro {
  PurchaseIntro(this.offers, this.preferences, {this.loadOffers});
  final List<StoreOffer>? Function() offers;
  final SharedPreferencesAsync Function() preferences;
  final Future<List<StoreOffer>> Function()? loadOffers;
  static const seenKey = 'roidnet.store_intro_seen.v1';
  bool shownThisSession = false;

  /// Returns true when the paywall was shown.
  Future<bool> finish(BuildContext context) async {
    if (shownThisSession || proActive()) return false;
    var plans = purchasableOffers(offers());
    if (plans.isEmpty && loadOffers != null) {
      try {
        plans = purchasableOffers(await loadOffers!());
      } catch (_) {
        plans = const [];
      }
    }
    if (plans.isEmpty || !context.mounted) return false;
    try {
      final prefs = preferences();
      if (await prefs.getBool(seenKey) == true ||
          shownThisSession ||
          !context.mounted) {
        return false;
      }
      shownThisSession = true;
      await prefs.setBool(seenKey, true);
    } catch (_) {
      // If the one-time state cannot be saved, don't interrupt a free flow.
      return false;
    }
    if (!context.mounted) return false;
    await _openPaywall(context, plans, discountOffers(offers()));
    return true;
  }
}

Future<void> _openPaywall(
  BuildContext context,
  List<StoreOffer> offers,
  List<StoreOffer> discounts,
) async {
  ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ProPage(offers: offers, discountOffers: discounts),
    ),
  );
}

/// A locked feature row. Tapping it opens the paywall; an unlocked row
/// goes straight to the feature.
class PaidFeatureTile extends ConsumerWidget {
  const PaidFeatureTile({
    super.key,
    required this.title,
    required this.unlocked,
    required this.onOpen,
  });
  final String title;
  final bool unlocked;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (unlocked) return ListTile(title: Text(title), onTap: onOpen);
    return ListTile(
      title: Text(title),
      leading: const Icon(Icons.lock_outline),
      onTap: () => openProOffer(context, ref),
    );
  }
}

String planLabel(BuildContext context, String productId) {
  final l = context.l;
  return switch (productId) {
    IAPConfig.weekly => l.planWeekly,
    IAPConfig.monthly => l.planMonthly,
    IAPConfig.yearly => l.planYearly,
    IAPConfig.yearlyDiscount => l.planYearlyDiscount,
    IAPConfig.lifetimeDiscount => l.planLifetimeDiscount,
    _ => l.planLifetime,
  };
}

class ProPage extends StatefulWidget {
  const ProPage({
    super.key,
    required this.offers,
    this.discountOffers = const [],
    this.isDiscount = false,
  });
  final List<StoreOffer> offers;
  final List<StoreOffer> discountOffers;

  /// True on the discount offer shown when the first paywall is closed.
  final bool isDiscount;
  @override
  State<ProPage> createState() => _ProPageState();
}

class _ProPageState extends State<ProPage> {
  bool opening = false;
  bool restoring = false;
  String? selectedId;

  StoreOffer? get selected {
    for (final offer in widget.offers) {
      if (offer.id == selectedId) return offer;
    }
    // Default to yearly when present, else the first plan.
    for (final offer in widget.offers) {
      if (offer.id == IAPConfig.yearly ||
          offer.id == IAPConfig.yearlyDiscount) {
        return offer;
      }
    }
    return widget.offers.firstOrNull;
  }

  Future<void> _openLink(Uri uri) async {
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // The in-app policy pages remain available from settings.
    }
    if (!opened && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l.cannotOpen)));
    }
  }

  Future<void> _buy(StoreOffer offer) async {
    final l = context.l;
    setState(() => opening = true);
    try {
      await offer.openPurchase();
      if (mounted && ProStore.instance.pro) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l.proError)));
      }
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Future<void> _restore() async {
    final l = context.l;
    setState(() => restoring = true);
    final restored = await ProStore.instance.restore();
    if (!mounted) return;
    setState(() => restoring = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(restored ? l.restored : l.restoreNone)),
    );
  }

  /// Closing the first paywall immediately shows the discount offer with
  /// real discount products; closing that goes home (fleet rule).
  void _close() {
    if (!widget.isDiscount &&
        !ProStore.instance.pro &&
        widget.discountOffers.isNotEmpty) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => ProPage(
            offers: widget.discountOffers,
            isDiscount: true,
          ),
        ),
      );
      return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final offer = selected;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: AnimatedBuilder(
        animation: ProStore.instance,
        builder: (inner, _) => FocusPage(
          title: widget.isDiscount ? l.discountTitle : l.proTitle,
          icon: Icons.workspace_premium_outlined,
          description: widget.isDiscount ? l.discountBody : l.proBilling,
          back: _close,
          actions: [
            OutlinedButton(
              onPressed: _close,
              child: Text(l.continueFree),
            ),
          ],
        children: [
          for (final b in proBenefits)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.check),
              title: Text(ar ? b.ar : b.en),
            ),
          const SizedBox(height: 12),
          if (ProStore.instance.pro)
            Text(l.proActiveLabel)
          else if (widget.offers.isEmpty)
            Text(l.storeUnavailable)
          else ...[
            Text(l.choosePlan, style: Theme.of(inner).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final plan in widget.offers)
              Card(
                elevation: 0,
                child: ListTile(
                  leading: Icon(
                    plan.id == offer?.id
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
                  title: Text(planLabel(inner, plan.id)),
                  trailing: Text(
                    plan.price,
                    style: Theme.of(inner).textTheme.titleMedium,
                  ),
                  onTap: opening
                      ? null
                      : () => setState(() => selectedId = plan.id),
                ),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: opening || offer == null ? null : () => _buy(offer),
              child: Text(l.proBuy),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            l.proSubscriptionTerms,
            style: Theme.of(inner).textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          Text(
            l.proLifetimeTerms,
            style: Theme.of(inner).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: restoring ? null : _restore,
                child: Text(l.restorePurchases),
              ),
              TextButton(
                onPressed: () => _openLink(AppConfig.terms),
                child: Text(l.terms),
              ),
              TextButton(
                onPressed: () => _openLink(AppConfig.privacy),
                child: Text(l.privacy),
              ),
            ],
          ),
          ],
        ),
      ),
    );
  }
}

/// Route wrapper so settings and locked rows can reach the paywall by
/// path, with plans loaded from the store.
class ProRoutePage extends ConsumerWidget {
  const ProRoutePage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(proOffersProvider)
        .when(
          loading: () =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (_, _) => const ProPage(offers: []),
          data: (offers) => ProPage(
            offers: purchasableOffers(offers),
            discountOffers: discountOffers(offers),
          ),
        );
  }
}
