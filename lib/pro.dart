import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// What the paid tier actually contains: the six guides in assets/guides.json
/// and the banner ads this app otherwise shows.
const _benefits = <StoreBenefit>[
  StoreBenefit(
    en: 'All six paperwork guides, with their checklists and samples',
    ar: 'أدلة الأوراق الستة كلها، بقوائمها ونماذجها',
  ),
  StoreBenefit(en: 'No banner ads', ar: 'بلا إعلانات'),
  StoreBenefit(
    en: 'One payment, kept for good. No subscription.',
    ar: 'دفعة واحدة تبقى لك. بلا اشتراك.',
  ),
];

/// The real store. It answers with a price the store formatted and nothing
/// else: with no SDK key, no product or no network the list stays empty and no
/// paywall can open.
final proOffersProvider = FutureProvider<List<StoreOffer>>((ref) async {
  final store = ProStore.instance;
  await store.start();
  if (!store.configured) return const [];
  final price = await store.priceFor(IAPConfig.productId);
  if (price == null || price.trim().isEmpty) return const [];
  return [
    StoreOffer(
      id: IAPConfig.productId,
      price: price,
      benefits: _benefits,
      openPurchase: () async {
        await store.buy(IAPConfig.productId);
      },
    ),
  ];
});

/// True when the paid tier is active. Screens that hold content back listen to
/// this so a purchase shows up everywhere at once.
bool proActive() => ProStore.instance.pro;

/// Opens the paywall for a locked feature. Nothing happens when the store has
/// no price to show, so a build without a store never blocks the free app.
Future<void> openProOffer(BuildContext context, WidgetRef ref) async {
  final offer =
      purchasableOffer(ref.read(proOffersProvider).asData?.value) ??
      purchasableOffer(await ref.read(proOffersProvider.future));
  if (offer == null || !context.mounted) return;
  await _openOffer(context, offer);
}

StoreOffer? purchasableOffer(List<StoreOffer>? offers) => offers
    ?.where(
      (o) =>
          o.id == IAPConfig.productId &&
          o.price.trim().isNotEmpty &&
          o.benefits.isNotEmpty &&
          o.benefits.every(
            (b) =>
                b.en.trim().isNotEmpty &&
                b.ar.trim().isNotEmpty &&
                !RegExp(r'[A-Za-z]').hasMatch(b.ar),
          ),
    )
    .firstOrNull;

final purchaseIntroProvider = Provider<PurchaseIntro>(
  (ref) => PurchaseIntro(
    () => ref.read(proOffersProvider).asData?.value,
    () => ref.read(prefsProvider),
  ),
);

class PurchaseIntro {
  PurchaseIntro(this.offers, this.preferences);
  final List<StoreOffer>? Function() offers;
  final SharedPreferencesAsync Function() preferences;
  static const seenKey = 'roidnet.store_intro_seen.v1';
  bool shownThisSession = false;

  Future<void> finish(BuildContext context) async {
    if (shownThisSession) return;
    final offer = purchasableOffer(offers());
    if (offer == null) return;
    try {
      final prefs = preferences();
      if (await prefs.getBool(seenKey) == true ||
          shownThisSession ||
          !context.mounted) {
        return;
      }
      shownThisSession = true;
      await prefs.setBool(seenKey, true);
    } catch (_) {
      // If the one-time state cannot be saved, don't interrupt a free flow.
      return;
    }
    if (context.mounted) await _openOffer(context, offer);
  }
}

Future<void> _openOffer(BuildContext context, StoreOffer offer) async {
  ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
  await Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => _ProPage(offer: offer)));
}

// Only render this tile after a real paid feature is implemented. Ready access
// continues into the feature; a locked tap opens the full-version route.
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
    final offer = purchasableOffer(ref.watch(proOffersProvider).asData?.value);
    if (offer == null) return const SizedBox.shrink();
    return ListTile(
      title: Text(title),
      leading: const Icon(Icons.lock_outline),
      onTap: () => _openOffer(context, offer),
    );
  }
}

class _ProPage extends StatefulWidget {
  const _ProPage({required this.offer});
  final StoreOffer offer;
  @override
  State<_ProPage> createState() => _ProPageState();
}

class _ProPageState extends State<_ProPage> {
  bool opening = false;
  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return FocusPage(
      title: l.proTitle,
      icon: Icons.workspace_premium_outlined,
      description: l.proBilling,
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.continueFree),
        ),
      ],
      children: [
        for (final b in widget.offer.benefits)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.check),
            title: Text(ar ? b.ar : b.en),
          ),
        const SizedBox(height: 12),
        Text(widget.offer.price, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: opening
              ? null
              : () async {
                  setState(() => opening = true);
                  try {
                    await widget.offer.openPurchase();
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(l.proError)));
                    }
                  } finally {
                    if (mounted) setState(() => opening = false);
                  }
                },
          child: Text(l.proBuy),
        ),
      ],
    );
  }
}
