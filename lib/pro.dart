import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'iap_config.dart';
import 'ui_shared.dart';

class StoreOffer {
  const StoreOffer({
    required this.id,
    required this.price,
    required this.openPurchase,
  });
  final String id, price;
  final Future<void> Function() openPurchase;
}

// Replaced with a verified store adapter only after the IDs, actual benefits,
// localized prices, restore path and privacy details have been reviewed.
final proOffersProvider = FutureProvider<List<StoreOffer>>(
  (_) async => const [],
);

class ProPage extends ConsumerStatefulWidget {
  const ProPage({super.key});
  @override
  ConsumerState<ProPage> createState() => _ProPageState();
}

class _ProPageState extends ConsumerState<ProPage> {
  bool opening = false;
  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final offers = ref.watch(proOffersProvider);
    final available = offers.asData?.value
        .where((o) => o.id == IAPConfig.productId && o.price.trim().isNotEmpty)
        .firstOrNull;
    return FocusPage(
      title: l.proTitle,
      icon: Icons.workspace_premium_outlined,
      description: offers.isLoading
          ? l.proLoading
          : available == null
          ? l.proUnavailable
          : l.proBilling,
      actions: [
        FilledButton(
          onPressed: () => context.pop(),
          child: Text(l.continueFree),
        ),
      ],
      children: [
        if (available != null)
          OutlinedButton(
            onPressed: opening
                ? null
                : () async {
                    setState(() => opening = true);
                    try {
                      await available.openPurchase();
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
            child: Text(l.proBuy(available.price)),
          ),
      ],
    );
  }
}

class PostValueOffer extends StatelessWidget {
  const PostValueOffer({super.key});
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () {
      ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
      context.push('/pro');
    },
    child: Text(context.l.proTitle),
  );
}
