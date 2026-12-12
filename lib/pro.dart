import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'iap_config.dart';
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

// Supply a verified billing adapter only after the store product and its paid
// benefits, restore path and privacy details are all ready.
final proOffersProvider = FutureProvider<List<StoreOffer>>(
  (_) async => const [],
);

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
