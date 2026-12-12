import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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

class PostValueOffer extends ConsumerWidget {
  const PostValueOffer({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final available = purchasableOffer(
      ref.watch(proOffersProvider).asData?.value,
    );
    if (available == null) return const SizedBox.shrink();
    return TextButton(
      onPressed: () {
        ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => _ProPage(offer: available)),
        );
      },
      child: Text(context.l.proTitle),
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
