import 'dart:io';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_config.dart';
import 'draft.dart';
import 'l10n/app_localizations.dart';
import 'library.dart';
import 'pdf_view.dart';
import 'pdf_engine.dart';
import 'ui_shared.dart';
import 'pro.dart';
import 'upgrade/pro_store.dart';
import 'ads/ad_config.dart';
import 'ads/ads_init.dart';
import 'ads/app_open_ad.dart';
import 'ads/banner_ad_bar.dart';
import 'ads/native_ad_card.dart';
import 'ads/interstitial_ad.dart';
import 'ads/rewarded_ad.dart';
import 'free_tier.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Consent and the ads SDK run beside the first frame, never in front of it.
  // start() does not throw: a build that cannot initialise ads runs with them
  // off instead of taking the app down.
  unawaited(AdsInit.start());
  // Read the store beside the first frame: a slow or missing store never holds
  // the app back, and converting and exporting stay free without one.
  unawaited(ProStore.instance.start());
  runApp(const ProviderScope(child: ScannerApp()));
}

class ScannerApp extends ConsumerStatefulWidget {
  const ScannerApp({super.key});
  @override
  ConsumerState<ScannerApp> createState() => _ScannerState();
}

class _ScannerState extends ConsumerState<ScannerApp>
    with WidgetsBindingObserver {
  late final GoRouter router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const ScanHome()),
      GoRoute(
        path: '/pick',
        builder: (_, s) =>
            PickPage(adding: s.uri.queryParameters['add'] == 'yes'),
      ),
      GoRoute(path: '/order', builder: (_, _) => const OrderPage()),
      GoRoute(
        path: '/view/:index',
        builder: (_, state) =>
            PageViewPage(index: int.parse(state.pathParameters['index']!)),
      ),
      GoRoute(
        path: '/edit/:index',
        builder: (_, s) => PageEditorPage(
          index: int.tryParse(s.pathParameters['index'] ?? '') ?? 0,
        ),
      ),
      GoRoute(path: '/cap', builder: (_, _) => const LimitPage()),
      GoRoute(
        path: '/preview',
        builder: (_, s) => s.extra is PreviewValue
            ? PreviewPage(value: s.extra! as PreviewValue)
            : const PickPage(),
      ),
      GoRoute(
        path: '/export',
        builder: (_, s) => s.extra is PreviewValue
            ? ExportPage(value: s.extra! as PreviewValue)
            : const PickPage(),
      ),

      GoRoute(path: '/library', builder: (_, _) => const LibraryPage()),
      GoRoute(
        path: '/document',
        builder: (_, state) =>
            DocumentViewPage(doc: state.extra! as SavedDocument),
      ),
      GoRoute(path: '/settings', builder: (_, _) => const SettingsPage()),
      GoRoute(path: '/pro', builder: (_, _) => const ProRoutePage()),
      GoRoute(
        path: '/privacy',
        builder: (_, _) => const PolicyPage(terms: false),
      ),
      GoRoute(path: '/terms', builder: (_, _) => const PolicyPage(terms: true)),
      GoRoute(path: '/guides', builder: (_, _) => const GuidesPage()),
      GoRoute(
        path: '/guide/:id',
        builder: (_, s) => GuidesPage(id: s.pathParameters['id']),
      ),
    ],
  );
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AdsInit.whenReady().then((_) {
      AppOpenAds.preload();
      InterstitialAds.preload();
      RewardedAds.preload();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      ref.read(languageProvider.notifier).restore();
      await recoverDraft();
      await seedCaptureDraft();
    });
  }

  /// Capture builds only: a store frame may not open on an empty draft.
  ///
  /// Loads the app's own sample pages, the same path the paperwork guides use,
  /// so the home screen shows a real draft with pages in it and the order,
  /// preview and export screens are reachable. Gated on CAPTURE_MODE, the flag
  /// the screenshot job builds with; a shipped build never calls it.
  Future<void> seedCaptureDraft() async {
    if (!AdConfig.captureMode) return;
    try {
      if (ref.read(draftProvider).isNotEmpty) return;
      final guides = await ref.read(guidesProvider.future);
      for (final g in guides) {
        if (g.pages.length >= 3) {
          await ref.read(draftProvider.notifier).replaceWith(g);
          return;
        }
      }
    } catch (_) {
      // A frame without a draft is better than a launch that fails.
    }
  }

  Future<void> recoverDraft() async {
    // Recover selections when Android temporarily killed the activity for Camera.
    try {
      final draft = ref.read(draftProvider.notifier);
      // Only prune on startup, never when the user opens another route.
      await draft.clearPriorSessions();
      if (!mounted || !Platform.isAndroid) return;
      final picker = ref.read(pickProvider);
      final lost = await picker.retrieveLostData();
      if (!mounted ||
          lost.files == null ||
          lost.files!.isEmpty ||
          ref.read(draftProvider).isNotEmpty) {
        return;
      }
      await draft.add(lost.files!);
      if (mounted &&
          ref.read(draftProvider).isNotEmpty &&
          router.state.uri.path == '/') {
        router.push('/order');
      }
    } catch (_) {
      /* A clean start is still available. */
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    router.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      AppOpenAds.noteBackgrounded();
    } else if (state == AppLifecycleState.resumed) {
      // App-open only on return from background, only from home, never Pro.
      AppOpenAds.maybeShowOnResume(
        pro: ProStore.instance.pro,
        allowed: router.state.uri.path == '/',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(languageProvider);
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      locale: Locale(locale),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildTheme(Brightness.light, arabic: locale == 'ar'),
      darkTheme: buildTheme(Brightness.dark, arabic: locale == 'ar'),
      routerConfig: router,
    );
  }
}

/// The banner the paid tier removes. It watches the store itself so a
/// purchase clears it on the screen that is already open.
class _AdBarUnlessPro extends StatelessWidget {
  const _AdBarUnlessPro();
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: ProStore.instance,
    builder: (context, _) =>
        ProStore.instance.pro ? const SizedBox.shrink() : const BannerAdBar(),
  );
}

void notice(BuildContext c, String text) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(text)));

class ScanHome extends ConsumerWidget {
  const ScanHome({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    final theme = Theme.of(context);
    final color = theme.colorScheme;
    final paths = ref.watch(draftProvider);
    final draft = ref.read(draftProvider.notifier);
    return Scaffold(
      // Banner sits ABOVE the bottom bar, never under or behind it
      // (fleet rule). It collapses until an ad has loaded.
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _AdBarUnlessPro(),
          NavigationBar(
            selectedIndex: 0,
            onDestinationSelected: (i) {
              if (i == 1) context.push('/guides');
              if (i == 2) context.push('/library');
              if (i == 3) context.push('/settings');
            },
            destinations: [
              NavigationDestination(
                icon: const Icon(Icons.home_outlined),
                label: l.homeLabel,
              ),
              NavigationDestination(
                icon: const Icon(Icons.article_outlined),
                label: l.guidesShort,
              ),
              NavigationDestination(
                icon: const Icon(Icons.folder_open_outlined),
                label: l.library,
              ),
              NavigationDestination(
                icon: const Icon(Icons.settings_outlined),
                label: l.settings,
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 610),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.document_scanner_outlined,
                      size: 21,
                      color: color.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(l.brand, style: theme.textTheme.labelLarge),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1),
                const SizedBox(height: 26),
                Text(l.homeTitle, style: theme.textTheme.headlineMedium),
                const SizedBox(height: 10),
                Text(
                  l.privateLine,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: color.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 28),
                Semantics(
                  button: true,
                  excludeSemantics: true,
                  label: l.begin,
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(20),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => context.push('/pick'),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 220),
                        child: Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topRight,
                              end: Alignment.bottomLeft,
                              colors: [
                                Color(0xFF0E3A5D),
                                Color(0xFF14666B),
                                Color(0xFF1B8A6B),
                              ],
                            ),
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _ScanGrid(Colors.white),
                                ),
                              ),
                              const Positioned.fill(child: _ScanLine()),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 24,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SizedBox(height: 4),
                                  Icon(
                                    Icons.add_a_photo_outlined,
                                    size: 47,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(height: 17),
                                  Text(
                                    l.begin,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 22,
                                        ),
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final chip in [
                      (Icons.phone_android_outlined, l.chipLocal),
                      (Icons.person_off_outlined, l.chipNoAccount),
                      (Icons.verified_outlined, l.chipNoWatermark),
                    ])
                      Chip(
                        avatar: Icon(chip.$1, size: 18),
                        label: Text(chip.$2),
                      ),
                  ],
                ),
                const _HomeRewardedCard(),
                const SizedBox(height: 29),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l.draftStrip,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      l.pageCount(context.num(paths.length)),
                      style: theme.textTheme.labelMedium,
                    ),
                  ],
                ),
                const SizedBox(height: 11),
                if (paths.isEmpty)
                  // A filled panel, not an outlined one: a bordered box reads as a
                  // button, and this is only the empty state of the draft.
                  Container(
                    height: 104,
                    alignment: AlignmentDirectional.centerStart,
                    decoration: BoxDecoration(
                      color: color.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    child: Row(
                      children: [
                        Icon(
                          Icons.insert_drive_file_outlined,
                          size: 29,
                          color: color.onSurfaceVariant,
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            l.draftEmpty,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  SizedBox(
                    height: 113,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: paths.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 9),
                      itemBuilder: (_, i) {
                        final thumb = draft.thumb(paths[i]);
                        return Container(
                          width: 72,
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: color.surfaceContainerLowest,
                            border: Border.all(color: color.outlineVariant),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Column(
                            children: [
                              Expanded(
                                child: thumb == null
                                    ? const Icon(Icons.description_outlined)
                                    : Image.memory(
                                        thumb,
                                        fit: BoxFit.contain,
                                        cacheWidth: 110,
                                      ),
                              ),
                              Text(
                                l.page(context.num(i + 1)),
                                style: theme.textTheme.labelSmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => context.push('/library'),
                      icon: const Icon(Icons.folder_open_outlined, size: 18),
                      label: Text(l.library),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        switch (ref.watch(libraryProvider)) {
                          AsyncData(:final value) => l.documentCount(
                            value.length,
                          ),
                          _ => '',
                        },
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: color.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  l.draftLocal,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: color.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScanGrid extends CustomPainter {
  const _ScanGrid(this.ink);
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final faint = Paint()
      ..color = ink.withValues(alpha: 0.11)
      ..strokeWidth = 1;
    for (var x = 14.0; x < size.width; x += 16) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), faint);
    }
    for (var y = 14.0; y < size.height; y += 16) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), faint);
    }
    final mark = Paint()
      ..color = ink.withValues(alpha: 0.74)
      ..strokeWidth = 2;
    for (final (x, y, dx, dy) in [
      (24.0, 24.0, 1, 1),
      (size.width - 24, 24.0, -1, 1),
      (24.0, size.height - 24, 1, -1),
      (size.width - 24, size.height - 24, -1, -1),
    ]) {
      canvas.drawLine(Offset(x + 28 * dx, y), Offset(x, y), mark);
      canvas.drawLine(Offset(x, y), Offset(x, y + 28 * dy), mark);
    }
  }

  @override
  bool shouldRepaint(_ScanGrid oldDelegate) => oldDelegate.ink != ink;
}

/// A soft scan line sweeping the hero down and back up, slowly and
/// without stopping (Muhammad, 2026-12-15): lively, never in the way.
class _ScanLine extends StatefulWidget {
  const _ScanLine();
  @override
  State<_ScanLine> createState() => _ScanLineState();
}

class _ScanLineState extends State<_ScanLine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Respect reduced-motion: the line rests instead of sweeping.
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) => Align(
      alignment: Alignment(0, -0.85 + 1.7 * _c.value),
      child: Container(
        height: 3,
        margin: const EdgeInsets.symmetric(horizontal: 28),
        decoration: BoxDecoration(
          color: const Color(0xFFFFC24B).withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(2),
          boxShadow: const [
            BoxShadow(color: Color(0x66FFC24B), blurRadius: 14),
          ],
        ),
      ),
    ),
  );
}

/// Rewarded entry on home, visible BEFORE the free pages run out
/// (fleet rule). Hidden for Pro, who sees no ads at all.
class _HomeRewardedCard extends ConsumerWidget {
  const _HomeRewardedCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    return AnimatedBuilder(
      animation: ProStore.instance,
      builder: (context, _) {
        if (ProStore.instance.pro) return const SizedBox.shrink();
        return Card(
          margin: const EdgeInsets.only(top: 16),
          child: ListTile(
            leading: const Icon(Icons.ondemand_video_outlined, size: 32),
            title: Text(
              l.homeRewardedTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            subtitle: Text(l.homeRewardedBody),
            trailing: forwardChevron(context),
            onTap: () async {
              final earned = await ref.read(rewardedAdRunnerProvider)();
              if (!context.mounted) return;
              if (earned) {
                ref.read(pageAllowanceProvider.notifier).grantRewarded();
                if (context.mounted) notice(context, l.adUnlockedPages);
              } else {
                notice(context, l.adUnlockFailed);
              }
            },
          ),
        );
      },
    );
  }
}

class PickPage extends ConsumerStatefulWidget {
  const PickPage({super.key, this.adding = false});
  final bool adding;
  @override
  ConsumerState<PickPage> createState() => _PickState();
}

class _PickState extends ConsumerState<PickPage> {
  bool busy = false;
  Future<void> pick(bool camera) async {
    final draft = ref.read(draftProvider.notifier);
    final remain = PdfSettings.maxPages - ref.read(draftProvider).length;
    if (remain <= 0) {
      notice(
        context,
        context.l.pageLimit(
          context.num(PdfSettings.maxPages),
          context.l.unitPages(PdfSettings.maxPages),
        ),
      );
      return;
    }
    final l = context.l;
    setState(() => busy = true);
    try {
      final picker = ref.read(pickProvider);
      final maxEdge = PdfSettings.sourceMaxEdge.toDouble();
      final List<XFile> files;
      if (camera) {
        final x = await picker.pickImage(
          source: ImageSource.camera,
          maxWidth: maxEdge,
          maxHeight: maxEdge,
          imageQuality: 96,
          requestFullMetadata: false,
        );
        files = [?x];
      } else {
        files = await picker.pickMultiImage(
          limit: remain,
          maxWidth: maxEdge,
          maxHeight: maxEdge,
          imageQuality: 96,
          requestFullMetadata: false,
        );
      }
      if (!mounted || files.isEmpty) return;
      final invalid = await draft.add(files);
      if (!mounted) return;
      if (invalid > 0) notice(context, l.badPhotos);
      if (ref.read(draftProvider).isNotEmpty) {
        if (widget.adding) {
          context.pop();
        } else {
          context.push('/order');
        }
      }
    } catch (_) {
      if (mounted) notice(context, l.pickError);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final pages = ref.watch(draftProvider);
    return FocusPage(
      title: l.sourceQuestion,
      icon: Icons.image_search_outlined,
      eyebrow: l.step(context.num(1), context.num(onboardingSteps)),
      children: [
        if (busy) const LinearProgressIndicator(),
        if (!widget.adding && pages.isNotEmpty) ...[
          FilledButton(
            onPressed: busy ? null : () => context.push('/order'),
            child: Text(l.reorder),
          ),
          const SizedBox(height: 10),
        ],
        FilledButton.tonalIcon(
          onPressed: busy || pages.length >= PdfSettings.maxPages
              ? null
              : () => pick(false),
          icon: const Icon(Icons.photo_library_outlined),
          label: Text(l.start),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: busy || pages.length >= PdfSettings.maxPages
              ? null
              : () => pick(true),
          icon: const Icon(Icons.photo_camera_outlined),
          label: Text(l.camera),
        ),
        const SizedBox(height: 20),
        if (!widget.adding && pages.isEmpty)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.article_outlined),
            title: Text(l.guides),
            trailing: forwardChevron(context),
            onTap: busy ? null : () => context.push('/guides'),
          ),
      ],
    );
  }
}

class OrderPage extends ConsumerWidget {
  const OrderPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    final pages = ref.watch(draftProvider);
    final draft = ref.read(draftProvider.notifier);
    final rewardedExtra = ref.watch(pageAllowanceProvider);
    return FocusPage(
      title: l.reorder,
      eyebrow: l.step(context.num(2), context.num(onboardingSteps)),
      description: pages.isEmpty ? l.empty : l.reorderIntro,
      icon: Icons.reorder,
      actions: [
        TextButton.icon(
          onPressed: pages.length >= PdfSettings.maxPages
              ? null
              : () => context.push('/pick?add=yes'),
          icon: const Icon(Icons.add),
          label: Text(l.add),
        ),
        FilledButton(
          onPressed: pages.isEmpty ? null : () => context.push('/cap'),
          child: Text(l.next),
        ),
      ],
      children: [
        if (pages.isNotEmpty)
          AnimatedBuilder(
            animation: ProStore.instance,
            builder: (context, _) {
              final allowed = FreeTier.allowedPages(
                pro: proActive(),
                rewardedExtra: rewardedExtra,
              );
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  proActive()
                      ? l.proPagesCounter(
                          context.num(pages.length),
                          context.num(PdfSettings.maxPages),
                        )
                      : l.freePagesCounter(
                          context.num(pages.length),
                          context.num(allowed),
                        ),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              );
            },
          ),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: pages.length,
          onReorderItem: draft.move,
          itemBuilder: (context, index) {
            final path = pages[index];
            final thumbnail = draft.thumb(path);
            return Card(
              key: ValueKey(path),
              elevation: 0,
              child: ListTile(
                // A page row that does nothing when tapped is a dead
                // affordance; tapping it shows the page full size.
                onTap: () => context.push('/view/$index'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                leading: thumbnail == null
                    ? const Icon(Icons.description_outlined)
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.memory(
                          thumbnail,
                          width: 39,
                          height: 49,
                          cacheWidth: 110,
                          fit: BoxFit.cover,
                        ),
                      ),
                title: Text(
                  l.page(context.num(index + 1)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 40,
                        height: 40,
                      ),
                      padding: EdgeInsets.zero,
                      tooltip: l.moveUp,
                      onPressed: index == 0
                          ? null
                          : () => draft.move(index, index - 1),
                      icon: const Icon(Icons.arrow_upward, size: 18),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 40,
                        height: 40,
                      ),
                      padding: EdgeInsets.zero,
                      tooltip: l.moveDown,
                      onPressed: index == pages.length - 1
                          ? null
                          : () => draft.move(index, index + 1),
                      icon: const Icon(Icons.arrow_downward, size: 18),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 40,
                        height: 40,
                      ),
                      padding: EdgeInsets.zero,
                      tooltip: l.pageActions,
                      onPressed: () => showModalBottomSheet<void>(
                        context: context,
                        showDragHandle: true,
                        builder: (sheet) => SafeArea(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ListTile(
                                leading: const Icon(Icons.edit_outlined),
                                title: Text(l.edit),
                                onTap: () {
                                  Navigator.pop(sheet);
                                  context.push('/edit/$index');
                                },
                              ),
                              ListTile(
                                leading: const Icon(Icons.delete_outline),
                                title: Text(l.removePage),
                                onTap: () async {
                                  Navigator.pop(sheet);
                                  try {
                                    await draft.remove(index);
                                  } catch (_) {
                                    if (context.mounted) {
                                      notice(context, l.clearError);
                                    }
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.more_vert, size: 19),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        if (pages.isNotEmpty) ...[
          // The page menu holds the edit, rotate and delete actions, and a
          // reviewer of the big scanners complains that features there are
          // impossible to find. Name them once, here.
          Text(
            l.pageActionsHint,
            key: const Key('pages-hint'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall!.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.45,
            ),
          ),
          // Twice the gap the hint has above it, so the red control stands on
          // its own instead of reading as the last line of the hint.
          const SizedBox(height: 16),
          // A destructive action has to look like one: an icon and the error
          // colour, so it is findable and its weight matches what it does.
          TextButton.icon(
            key: const Key('pages-clear-draft'),
            onPressed: () async {
              if (!await confirmClear(context)) return;
              try {
                await draft.clear();
              } catch (_) {
                if (context.mounted) notice(context, l.clearError);
              }
            },
            icon: const Icon(Icons.delete_sweep_outlined, size: 18),
            label: Text(l.clearDraft),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
          ),
        ],
      ],
    );
  }
}

/// One page at full size. A dialog would leave the page's own action bar
/// dimmed under a barrier, which reads as a live control behind a modal; a
/// screen of its own has nothing behind it to misread, and more room for the
/// small print the reader came to check.
class PageViewPage extends ConsumerStatefulWidget {
  const PageViewPage({super.key, required this.index});
  final int index;

  @override
  ConsumerState<PageViewPage> createState() => _PageViewPageState();
}

class _PageViewPageState extends ConsumerState<PageViewPage> {
  String? _readPath;
  Future<Uint8List>? _bytes;

  /// The page is read once per path, not once per build.
  ///
  /// A future made inside build() is a new future on every rebuild - a theme
  /// change, a rotation, a keyboard opening - and each one re-reads the page
  /// file from disk. On a photographed page that is a few hundred kilobytes;
  /// on a long PDF it is the difference between a still screen and a stutter.
  /// The path is the identity of the bytes, so it is also what says when to
  /// read again.
  Future<Uint8List> _bytesFor(String path) {
    if (_readPath == path && _bytes != null) return _bytes!;
    _readPath = path;
    _bytes = Future<Uint8List>.sync(() => File(path).readAsBytesSync());
    return _bytes!;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final pages = ref.watch(draftProvider);
    final index = widget.index;
    final path = index < pages.length ? pages[index] : null;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        // The dismiss control sits where the reader's back arrow sits: the
        // leading edge. Two screens in one app must not disagree about it.
        leading: IconButton(
          tooltip: l.close,
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.close),
        ),
        title: Text(l.page(context.num(index + 1))),
      ),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: path == null
              ? Center(child: Text(l.pageViewError))
              : FutureBuilder<Uint8List>(
                  // Reads once per path: _bytesFor keeps the future it made, so a
                  // rebuild re-uses it instead of re-reading the file.
                  future: _bytesFor(path), // futurebuilder-ok: memoised by path
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return Center(child: Text(l.pageViewError));
                    }
                    if (!snap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    // The page takes the height it has: a page shape is
                    // narrower than a phone, so filling the height pushes the
                    // sides past the screen, where they can be dragged into
                    // view. Pinching out shows the whole sheet at once.
                    return _PageCanvas(bytes: snap.data!);
                  },
                ),
        ),
      ),
    );
  }
}

/// The page, whole, by default. Zoom is the deliberate act: pinch in to read
/// the small print, and once the page is bigger than the screen the screen
/// says the rest is a drag away. Filling the height instead cut the sides off
/// a page someone opened in order to read it.
class _PageCanvas extends StatefulWidget {
  const _PageCanvas({required this.bytes});
  final Uint8List bytes;
  @override
  State<_PageCanvas> createState() => _PageCanvasState();
}

class _PageCanvasState extends State<_PageCanvas> {
  final _zoom = TransformationController();
  bool _past = false;

  @override
  void initState() {
    super.initState();
    AdsInit.whenReady().then((_) => AppOpenAds.preload());
    _zoom.addListener(_onZoom);
  }

  @override
  void dispose() {
    _zoom.removeListener(_onZoom);
    _zoom.dispose();
    super.dispose();
  }

  void _onZoom() {
    // 1.0 is the whole page fitting; anything above it means the page now
    // runs past the screen and the note becomes true.
    final past = _zoom.value.getMaxScaleOnAxis() > 1.05;
    if (past != _past) setState(() => _past = past);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return Column(
      children: [
        Expanded(
          child: ClipRect(
            child: InteractiveViewer(
              transformationController: _zoom,
              maxScale: 5,
              child: SizedBox.expand(
                child: Image.memory(
                  widget.bytes,
                  fit: BoxFit.contain,
                  alignment: Alignment.center,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
          ),
        ),
        if (_past)
          // A solid strip, not text floating over the page: a photograph of
          // a receipt is dark, and a note printed on it would vanish.
          Container(
            width: double.infinity,
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Text(
              l.viewerPanHint,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall!.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

Future<bool> confirmClear(BuildContext context) async {
  final l = context.l;
  return await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(l.startOverTitle),
          content: Text(l.startOverBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(l.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(l.clear),
            ),
          ],
        ),
      ) ??
      false;
}

class PageEditorPage extends ConsumerStatefulWidget {
  const PageEditorPage({super.key, required this.index});
  final int index;
  @override
  ConsumerState<PageEditorPage> createState() => _EditorState();
}

class _EditorState extends ConsumerState<PageEditorPage> {
  Uint8List? _original;
  Uint8List? _bytes;
  int _width = 1, _height = 1;
  final _ops = <EditOp>[];
  // Marks a transform had to drop, kept with the step that dropped them so
  // undoing that step brings them back. Page and marks are one state.
  final _dropped = <int, (List<double>, List<double>)>{};
  final _segments = <double>[];
  final _bands = <double>[];
  double? _lastX, _lastY;
  bool _busy = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    AdsInit.whenReady().then((_) => AppOpenAds.preload());
    final pages = ref.read(draftProvider);
    if (widget.index < 0 || widget.index >= pages.length) return;
    try {
      final bytes = File(pages[widget.index]).readAsBytesSync();
      final (w, h) = pageSize(bytes);
      _original = bytes;
      _bytes = bytes;
      _width = w;
      _height = h;
    } catch (_) {
      /* A page that cannot be read leaves the editor closed. */
    }
  }

  /// Rebuilds what is on screen from the page as it was opened, applying every
  /// edit in order. The file is written the same way, once, so a page that has
  /// been rotated, cropped and straightened is not three re-encodes away from
  /// the capture.
  Future<void> _replay() async {
    final original = _original;
    if (original == null) return;
    final next = _ops.isEmpty
        ? original
        : await compute(applyEdits, (original, List<EditOp>.of(_ops)));
    if (!mounted) return;
    final (w, h) = pageSize(next);
    setState(() {
      _bytes = next;
      _width = w;
      _height = h;
      _dirty = _ops.isNotEmpty || _segments.isNotEmpty || _bands.isNotEmpty;
      _busy = false;
    });
  }

  void _stashMarks() {
    if (_segments.isEmpty && _bands.isEmpty) return;
    _dropped[_ops.length] = (
      List<double>.of(_segments),
      List<double>.of(_bands),
    );
    _segments.clear();
    _bands.clear();
  }

  Future<void> _rotate() async {
    final bytes = _bytes;
    if (bytes == null || _busy) return;
    final hadMarks = _segments.isNotEmpty || _bands.isNotEmpty;
    setState(() {
      _busy = true;
      _stashMarks();
      _ops.add(const EditOp(editRotate));
    });
    await _replay();
    if (hadMarks && mounted) notice(context, context.l.marksCleared);
  }

  Future<void> _enhance() async {
    final bytes = _bytes;
    if (bytes == null || _busy) return;
    setState(() {
      _busy = true;
      _stashMarks();
      _ops.add(const EditOp(editEnhance));
    });
    await _replay();
  }

  Future<void> _crop() async {
    final bytes = _bytes;
    if (bytes == null || _busy) return;
    final hadMarks = _segments.isNotEmpty || _bands.isNotEmpty;
    setState(() {
      _busy = true;
      _stashMarks();
      _ops.add(const EditOp(editCrop));
    });
    await _replay();
    if (hadMarks && mounted) notice(context, context.l.marksCleared);
  }

  Future<void> _blackAndWhite() async {
    final bytes = _bytes;
    if (bytes == null || _busy) return;
    final hadMarks = _segments.isNotEmpty || _bands.isNotEmpty;
    setState(() {
      _busy = true;
      _stashMarks();
      _ops.add(const EditOp(editBlackWhite));
    });
    await _replay();
    if (hadMarks && mounted) notice(context, context.l.marksCleared);
  }

  Future<void> _straighten() async {
    final bytes = _bytes;
    if (bytes == null || _busy) return;
    final hadMarks = _segments.isNotEmpty || _bands.isNotEmpty;
    setState(() => _busy = true);
    final angle = await compute(detectSkewDegrees, bytes);
    if (!mounted) return;
    if (angle.abs() < 0.5) {
      setState(() => _busy = false);
      notice(context, context.l.alreadyLevel);
      return;
    }
    setState(() {
      _stashMarks();
      _ops.add(EditOp(editStraighten, [angle]));
    });
    await _replay();
    if (hadMarks && mounted) notice(context, context.l.marksCleared);
  }

  /// One tap covers the whole line under the finger. This is the drawing tool's
  /// replacement for the case people actually use it for: hiding a line of text.
  Future<void> _hideBandAt(Offset local, Size box) async {
    final bytes = _bytes;
    if (_busy || bytes == null || box.height <= 0) return;
    final y = (local.dy / box.height).clamp(0.0, 1.0);
    // Cover the whole line under the finger, not a band of a fixed height:
    // a band that leaves the tops of the letters showing has not redacted
    // anything.
    final row = await compute(inkRowAt, (bytes, y));
    if (!mounted) return;
    setState(() {
      _bands.addAll(row);
      _dirty = true;
    });
  }

  Future<void> _undo() async {
    if (_busy) return;
    if (_bands.length >= 4) {
      setState(() {
        for (var i = 0; i < 4; i++) {
          _bands.removeLast();
        }
      });
      return;
    }
    if (_segments.isNotEmpty) {
      setState(_segments.clear);
      return;
    }
    if (_ops.isEmpty) return;
    final dropped = _dropped.remove(_ops.length - 1);
    setState(() {
      _ops.removeLast();
      if (dropped != null) {
        _segments
          ..clear()
          ..addAll(dropped.$1);
        _bands
          ..clear()
          ..addAll(dropped.$2);
      }
      _busy = true;
    });
    await _replay();
  }

  Future<void> _done() async {
    final bytes = _bytes;
    if (bytes == null || _busy) return;
    if (!_dirty) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() => _busy = true);
    try {
      // One encode: every edit, then the marks, applied to the page as it was
      // opened.
      final original = _original ?? bytes;
      final finalOps = [
        ..._ops,
        if (_segments.isNotEmpty)
          EditOp(editStrokes, List<double>.of(_segments)),
        if (_bands.isNotEmpty) EditOp(editBands, List<double>.of(_bands)),
      ];
      final next = finalOps.isEmpty
          ? original
          : await compute(applyEdits, (original, finalOps));
      await ref.read(draftProvider.notifier).replacePage(widget.index, next);
      if (mounted) Navigator.of(context).maybePop();
    } catch (_) {
      if (mounted) {
        notice(context, context.l.exportError);
        setState(() => _busy = false);
      }
    }
  }

  void _track(Offset local, Size box) {
    final x = (local.dx / box.width).clamp(0.0, 1.0);
    final y = (local.dy / box.height).clamp(0.0, 1.0);
    setState(() {
      if (_lastX != null) _segments.addAll([_lastX!, _lastY!, x, y]);
      _lastX = x;
      _lastY = y;
      _dirty = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final bytes = _bytes;
    return Scaffold(
      appBar: AppBar(title: Text(l.editPage)),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: bytes == null
                    ? const Center(child: CircularProgressIndicator())
                    : Center(
                        child: AspectRatio(
                          aspectRatio: _width / _height,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: LayoutBuilder(
                              builder: (context, box) => GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onPanStart: (d) {
                                  _lastX = null;
                                  _track(d.localPosition, box.biggest);
                                },
                                onPanUpdate: (d) =>
                                    _track(d.localPosition, box.biggest),
                                onPanEnd: (_) => setState(() {
                                  _lastX = null;
                                  _lastY = null;
                                }),
                                onTapUp: (d) =>
                                    _hideBandAt(d.localPosition, box.biggest),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Image.memory(bytes, fit: BoxFit.fill),
                                    CustomPaint(
                                      painter: _WhiteOutPainter(
                                        _segments,
                                        _bands,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // The tools carry their names. A scanner's whole value is
                  // the picture it produces, so the control that improves the
                  // picture must be findable without knowing the icons.
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final tool in [
                        (l.enhance, Icons.auto_fix_high_outlined, _enhance),
                        (
                          l.rotate,
                          Icons.rotate_90_degrees_cw_outlined,
                          _rotate,
                        ),
                        (l.cropToPage, Icons.crop_outlined, _crop),
                        (l.straighten, Icons.straighten_outlined, _straighten),
                        (l.blackWhite, Icons.contrast, _blackAndWhite),
                        (l.undo, Icons.undo, _undo),
                      ])
                        OutlinedButton.icon(
                          onPressed: bytes == null || _busy ? null : tool.$3,
                          icon: Icon(tool.$2, size: 18),
                          label: Text(tool.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l.editPageHint,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: bytes == null || _busy ? null : _done,
                    child: Text(l.done),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WhiteOutPainter extends CustomPainter {
  const _WhiteOutPainter(this.segments, this.bands);
  final List<double> segments;
  final List<double> bands;

  @override
  void paint(Canvas canvas, Size size) {
    final bandPaint = Paint()..color = Colors.white;
    for (var i = 0; i + 3 < bands.length; i += 4) {
      final top = bands[i] * size.height;
      final bottom = bands[i + 1] * size.height;
      final left = bands[i + 2] * size.width;
      final right = bands[i + 3] * size.width;
      canvas.drawRect(Rect.fromLTRB(left, top, right, bottom), bandPaint);
    }
    if (segments.length < 4) return;
    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = (size.width * 0.055).clamp(6.0, 80.0)
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (var i = 0; i + 3 < segments.length; i += 4) {
      canvas.drawLine(
        Offset(segments[i] * size.width, segments[i + 1] * size.height),
        Offset(segments[i + 2] * size.width, segments[i + 3] * size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WhiteOutPainter old) =>
      old.segments.length != segments.length ||
      old.bands.length != bands.length;
}

class PreviewValue {
  const PreviewValue(this.result, this.cap);
  final PdfResult result;
  final double cap;
}

class LimitPage extends ConsumerStatefulWidget {
  const LimitPage({super.key});
  @override
  ConsumerState<LimitPage> createState() => _LimitState();
}

class _LimitState extends ConsumerState<LimitPage> {
  // The field shows the number in the UI's own digits: Arabic-Indic in Arabic,
  // Western in English. parseLimit accepts either form, so a Latin keyboard works.
  final cap = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (cap.text.isEmpty) cap.text = context.num(2);
  }

  @override
  void dispose() {
    cap.dispose();
    super.dispose();
  }

  Future<void> create() async {
    final l = context.l;
    final target = parseLimit(cap.text);
    if (target == null) {
      setState(
        () => error = l.badCap(
          context.amount(PdfSettings.minMb),
          context.amount(PdfSettings.maxMb),
        ),
      );
      return;
    }
    final pages = ref.read(draftProvider);
    if (pages.isEmpty) {
      notice(context, l.empty);
      return;
    }
    // Free-tier page gate, checked before any PDF work so the free path
    // (capture, edit, reorder) is never blocked and no oversized free
    // document is built. Pro and rewarded grants raise the allowance.
    if (!FreeTier.canExportPages(
      pro: proActive(),
      rewardedExtra: ref.read(pageAllowanceProvider),
      pages: pages.length,
    )) {
      await _showPageLimitSheet(context, ref, pages.length);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      error = null;
      busy = true;
    });
    try {
      final limit = (target * PdfSettings.mbBytes).round();
      final result = await compute(makeCappedPdf, ScanInput(pages, limit));
      if (result.bytes.length > limit) {
        // The engine already refuses an oversized result; this is the guard that
        // keeps a promise the user can check on the next screen.
        if (mounted) setState(() => error = l.tooSmall);
        return;
      }
      if (mounted) {
        context.push('/preview', extra: PreviewValue(result, target));
      }
    } on PdfLimitException {
      if (mounted) setState(() => error = l.tooSmall);
    } catch (_) {
      if (mounted) setState(() => error = l.renderError);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return PopScope(
      canPop: !busy,
      child: FocusPage(
        title: l.chooseLimit,
        eyebrow: l.step(context.num(3), context.num(onboardingSteps)),
        description: l.capIntro,
        icon: Icons.data_usage_outlined,
        actions: [
          FilledButton(onPressed: busy ? null : create, child: Text(l.create)),
        ],
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final n in [1, 2, 5, 10])
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          cap.text = context.num(n);
                          error = null;
                        }),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(l.mb(context.num(n))),
                      const SizedBox(height: 2),
                      Text(
                        // Measured capacity, so the number is one the app keeps.
                        pagesLimitedByCount(n * PdfSettings.mbBytes)
                            ? '${context.num(PdfSettings.maxPages)} ${l.unitPages(PdfSettings.maxPages)} · ${l.capPagesLimitNote}'
                            : '${l.capPagesUpTo} ${context.num(pagesForCap(n * PdfSettings.mbBytes))} ${l.unitPages(pagesForCap(n * PdfSettings.mbBytes))}',
                        style: Theme.of(context).textTheme.bodySmall!.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            l.capHintNote,
            style: Theme.of(context).textTheme.bodySmall!.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: cap,
            enabled: !busy,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            maxLength: 7,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: l.capLabel,
              counterText: '',
            ),
            onChanged: (_) {
              if (error != null) setState(() => error = null);
            },
            onSubmitted: (_) {
              if (!busy) create();
            },
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ),
          if (busy) ...[
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(l.working),
          ],
        ],
      ),
    );
  }
}

class PreviewPage extends StatefulWidget {
  const PreviewPage({super.key, required this.value});
  final PreviewValue value;
  @override
  State<PreviewPage> createState() => _PreviewState();
}

class _PreviewState extends State<PreviewPage> {
  bool checked = false;
  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final result = widget.value.result;
    return FocusPage(
      title: l.preview,
      eyebrow: l.step(context.num(4), context.num(onboardingSteps)),
      description: l.previewIntro,
      icon: Icons.preview_outlined,
      actions: [
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(l.readable),
          value: checked,
          onChanged: (v) => setState(() => checked = v ?? false),
        ),
        FilledButton(
          onPressed: !checked
              ? null
              : () => context.push('/export', extra: widget.value),
          child: Text(l.export),
        ),
      ],
      children: [
        Text(
          l.ofCap(
            fileSize(context, result.bytes.length).label,
            fileSize(
              context,
              (widget.value.cap * PdfSettings.mbBytes).round(),
            ).label,
          ),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (result.heavyCompression)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(l.lowQuality),
          ),
        const SizedBox(height: 12),
        for (final (i, bytes) in result.pages.indexed)
          Card(
            elevation: 0,
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: Image.memory(
                bytes,
                width: 42,
                height: 52,
                fit: BoxFit.contain,
                cacheWidth: 134,
              ),
              title: Text(l.page(context.num(i + 1))),
              trailing: const Icon(Icons.zoom_in),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: Text(l.page(context.num(i + 1)))),
                    body: SafeArea(
                      child: SizedBox.expand(
                        child: InteractiveViewer(
                          maxScale: 6,
                          child: Center(
                            child: Image.memory(bytes, fit: BoxFit.contain),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class ExportPage extends ConsumerStatefulWidget {
  const ExportPage({super.key, required this.value});
  final PreviewValue value;
  @override
  ConsumerState<ExportPage> createState() => _ExportState();
}

class _ExportState extends ConsumerState<ExportPage> {
  bool busy = false;
  bool didExport = false;
  bool showingIntro = false;
  late final String name = pdfFileName(
    DateTime.now(),
    widget.value.result.pages.length,
  );
  Future<void> finishIntro() async {
    if (!didExport || showingIntro || !mounted) return;
    setState(() => showingIntro = true);
    try {
      // The one post-export paywall first; an interstitial only when that
      // paywall did not show, capped at once per session, never for Pro.
      final shown = await ref.read(purchaseIntroProvider).finish(context);
      if (!shown && mounted) {
        await InterstitialAds.maybeShowAfterExport(pro: proActive());
      }
    } finally {
      if (mounted) setState(() => showingIntro = false);
    }
  }

  Future<void> export({required bool share, Rect? anchor}) async {
    final l = context.l;
    setState(() => busy = true);
    try {
      final path = await ref
          .read(draftProvider.notifier)
          .cacheExport(name, widget.value.result.bytes);
      if (!mounted) return;
      if (share) {
        final shared = await SharePlus.instance.share(
          ShareParams(
            files: [XFile(path, mimeType: 'application/pdf')],
            sharePositionOrigin: anchor,
          ),
        );
        if (mounted && shared.status == ShareResultStatus.success) {
          setState(() => didExport = true);
        }
      } else {
        final result = await FlutterFileDialog.saveFile(
          params: SaveFileDialogParams(
            sourceFilePath: path,
            fileName: name,
            mimeTypesFilter: ['application/pdf'],
            localOnly: true,
          ),
        );
        if (result != null && mounted) {
          setState(() => didExport = true);
          notice(context, l.saved);
        }
      }
    } catch (_) {
      if (mounted) notice(context, l.exportError);
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (didExport && mounted) {
      // The file the user just saved or sent is kept in the app too, so the
      // same document can be sent again without rebuilding it.
      try {
        await ref
            .read(libraryProvider.notifier)
            .keep(
              source: File(
                await ref
                    .read(draftProvider.notifier)
                    .cacheExport(name, widget.value.result.bytes),
              ),
              name: name,
              pages: widget.value.result.pages.length,
              bytes: widget.value.result.bytes.length,
            );
      } catch (_) {
        // A full disk must not turn a successful export into a failure.
      }
    }
    await finishIntro();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final theme = Theme.of(context);
    ref.watch(proOffersProvider);
    return PopScope(
      canPop: !busy,
      child: FocusPage(
        title: l.export,
        description: l.exportIntro,
        icon: Icons.picture_as_pdf_outlined,
        headerActions: [
          IconButton(
            tooltip: l.settings,
            onPressed: busy ? null : () => context.push('/settings'),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
        children: [
          ExportSummary(result: widget.value.result),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: busy ? null : () => export(share: false),
            icon: const Icon(Icons.save_alt),
            label: Text(l.save),
          ),
          const SizedBox(height: 10),
          Builder(
            builder: (button) => OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () {
                      final render = button.findRenderObject();
                      final anchor = render is RenderBox && render.hasSize
                          ? render.localToGlobal(Offset.zero) & render.size
                          : null;
                      export(share: true, anchor: anchor);
                    },
              icon: const Icon(Icons.share_outlined),
              label: Text(l.share),
            ),
          ),
          const SizedBox(height: 22),
          for (final (icon, hint) in [
            (Icons.save_alt, l.saveHint),
            (Icons.share_outlined, l.shareHint),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    icon,
                    size: 17,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      hint,
                      style: theme.textTheme.bodySmall!.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),

          TextButton(
            onPressed: busy
                ? null
                : () async {
                    if (!await confirmClear(context) || !context.mounted) {
                      return;
                    }
                    setState(() => busy = true);
                    try {
                      await ref.read(draftProvider.notifier).clear();
                      if (context.mounted) context.go('/');
                    } catch (_) {
                      if (context.mounted) notice(context, l.clearError);
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
            child: Text(l.newDocument),
          ),
        ],
      ),
    );
  }
}

/// What the file is, before the user commits to saving or sharing it.
class ExportSummary extends StatelessWidget {
  const ExportSummary({super.key, required this.result});
  final PdfResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Widget stat(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: theme.textTheme.headlineSmall!.copyWith(
              fontWeight: FontWeight.w800,
              color: colors.primary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall!.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
    final pages = result.pages.length;
    final size = fileSize(context, result.bytes.length);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        children: [
          stat(context.num(pages), context.l.unitPages(pages)),
          stat(size.number, size.unit),
        ],
      ),
    );
  }
}

/// A kept document, opened. One page is rasterised at a time and only the
/// current page and its neighbours are held, so a twenty-page file does not
/// cost twenty bitmaps; the share action is here because opening a document is
/// usually the step before sending it again.
class DocumentViewPage extends ConsumerStatefulWidget {
  const DocumentViewPage({super.key, required this.doc});
  final SavedDocument doc;

  @override
  ConsumerState<DocumentViewPage> createState() => _DocumentViewState();
}

class _DocumentViewState extends ConsumerState<DocumentViewPage> {
  late PdfReaderState _reader;
  Uint8List? _bytes;
  String? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    AdsInit.whenReady().then((_) => AppOpenAds.preload());
    _reader = PdfReaderState(
      source: ref.read(pdfSourceProvider),
      file: File(widget.doc.path),
    );
    _open(0);
  }

  Future<void> _open(int page) async {
    setState(() => _busy = true);
    try {
      final bytes = await _reader.show(page);
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _error = null;
        _busy = false;
      });
    } catch (error, stack) {
      // The rasteriser is native, so a failure has to be readable somewhere:
      // the screen says it could not open the file, the log says why.
      debugPrint('document view failed on page $page: $error\n$stack');
      if (!mounted) return;
      setState(() {
        _error = context.l.openFailed;
        _busy = false;
      });
    }
  }

  /// A list of the pages, so a long document can be crossed in one tap. The
  /// page you are on is marked, because a list that does not say where you are
  /// is a list you have to guess from.
  Future<void> _pickPage(int count, int index) async {
    final l = context.l;
    final picked = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(l.jumpToPage),
        children: [
          SizedBox(
            width: 240,
            height: 320,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: count,
              itemBuilder: (_, i) => ListTile(
                selected: i == index,
                title: Text(l.pageOf(context.num(i + 1), context.num(count))),
                onTap: () => Navigator.of(c).pop(i),
              ),
            ),
          ),
        ],
      ),
    );
    if (picked != null && picked != index) await _open(picked);
  }

  Future<void> _share() async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(widget.doc.path, mimeType: 'application/pdf')],
          subject: widget.doc.name,
        ),
      );
    } catch (_) {
      if (mounted) notice(context, context.l.openFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final count = _reader.pageCount ?? 0;
    final index = _reader.page;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.doc.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: l.sendAgain,
            onPressed: _share,
            icon: const Icon(Icons.ios_share),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Center(
                  child: switch ((_error, _bytes)) {
                    (final String error, _) => Text(error),
                    (_, final Uint8List bytes) => InteractiveViewer(
                      maxScale: 5,
                      child: Image.memory(bytes, fit: BoxFit.contain),
                    ),
                    _ => const CircularProgressIndicator(),
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: l.previous,
                    onPressed: _busy || index <= 0
                        ? null
                        : () => _open(index - 1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                  Expanded(
                    // A twelve-page document used to be twelve taps to reach
                    // the last page. The counter is the control that gets you
                    // to a page you are not next to, and it stays plain text
                    // when there is only one page to be on.
                    child: count <= 1
                        ? Text(
                            count == 0
                                ? l.loadingPage
                                : l.pageOf(
                                    context.num(index + 1),
                                    context.num(count),
                                  ),
                            textAlign: TextAlign.center,
                          )
                        : InkWell(
                            onTap: _busy ? null : () => _pickPage(count, index),
                            borderRadius: BorderRadius.circular(7),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text(
                                l.pageOf(
                                  context.num(index + 1),
                                  context.num(count),
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                  ),
                  IconButton(
                    tooltip: l.next,
                    onPressed: _busy || index + 1 >= count
                        ? null
                        : () => _open(index + 1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The name field lives in its own stateful dialog so its controller is
/// disposed with the dialog, not while the route is still animating out.
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initial});
  final String initial;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _field = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return AlertDialog(
      title: Text(l.renameDocument),
      content: TextField(
        controller: _field,
        autofocus: true,
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(labelText: l.renameDocument),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_field.text),
          child: Text(l.renameSave),
        ),
      ],
    );
  }
}

/// The documents the app kept. A row opens the system share sheet for the
/// stored copy, which is what "send it again" means; the delete action removes
/// this app's copy and says so, because a copy already sent is not ours to
/// delete.
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryState();
}

class _LibraryState extends ConsumerState<LibraryPage> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final docs = ref.watch(libraryProvider);
    final needle = _query.text
        .trim()
        .toLowerCase()
        .replaceAllMapped(
          RegExp(r'[\u0660-\u0669\u06F0-\u06F9]'),
          (m) => '${m[0]!.codeUnitAt(0) - (m[0]!.codeUnitAt(0) >= 0x6F0 ? 0x6F0 : 0x660)}',
        );
    // The app names a kept file scan-<date>-<time>-<pages>p.pdf, so a search on
    // the name alone finds almost nothing: the date is the part a person
    // remembers, and it is matched in whichever digits they type.
    String searchable(SavedDocument doc) {
      final day = doc.savedAt.day;
      final month = doc.savedAt.month;
      final year = doc.savedAt.year;
      return '${doc.name} $day/$month/$year '
              '${context.num(day)}/${context.num(month)}/${context.num(year)}'
          .toLowerCase();
    }

    return FocusPage(
      title: l.library,
      description: l.libraryIntro,
      icon: Icons.folder_open_outlined,
      children: [
        docs.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 30),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, _) => Text(l.openFailed),
          data: (items) => items.isEmpty
              ? Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 26,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.folder_off_outlined,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          l.libraryEmpty,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                )
              : Column(
                  children: [
                    // A search field only once there is something to search:
                    // one document does not need a box above it.
                    if (items.length > 2) ...[
                      TextField(
                        controller: _query,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: l.searchDocuments,
                          prefixIcon: const Icon(Icons.search),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    for (final doc in items)
                      if (needle.isEmpty || searchable(doc).contains(needle))
                        _DocumentRow(key: ValueKey(doc.id), doc: doc),
                    if (needle.isNotEmpty &&
                        !items.any((d) => searchable(d).contains(needle)))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          l.searchEmpty,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _DocumentRow extends ConsumerWidget {
  const _DocumentRow({super.key, required this.doc});
  final SavedDocument doc;

  Future<void> _rename(BuildContext context, WidgetRef ref) async {
    final l = context.l;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(initial: doc.name),
    );
    if (name == null) return;
    if (name.trim().isEmpty) {
      if (context.mounted) notice(context, l.nameEmpty);
      return;
    }
    await ref.read(libraryProvider.notifier).rename(doc, name);
    if (context.mounted) notice(context, l.documentRenamed);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final l = context.l;
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.deleteCopy),
        content: Text(l.deleteCopyBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(l.deleteCopy),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await ref.read(libraryProvider.notifier).remove(doc);
    if (context.mounted) notice(context, l.documentDeleted);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final size = fileSize(context, doc.bytes);
    final day = context.num(doc.savedAt.day);
    final month = context.num(doc.savedAt.month);
    final year = context.num(doc.savedAt.year);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/document', extra: doc),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
            decoration: BoxDecoration(
              border: Border.all(color: colors.outlineVariant),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                Icon(Icons.picture_as_pdf_outlined, color: colors.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        doc.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        // A middle dot between two numbers reads as a decimal
                        // point at small sizes; a bullet cannot.
                        '${pagesLabel(context, doc.pages)}'
                        ' • ${size.number} ${size.unit}'
                        ' • \u2066$day/$month/$year\u2069',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: l.documentOptions,
                  onSelected: (choice) {
                    if (choice == 'rename') _rename(context, ref);
                    if (choice == 'delete') _delete(context, ref);
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'rename',
                      child: Text(l.renameDocument),
                    ),
                    PopupMenuItem(value: 'delete', child: Text(l.deleteCopy)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


/// Shown when a free document holds more pages than the allowance. The
/// counts are stated plainly, and every way forward is offered: a rewarded
/// ad for more pages in this document, removing pages, or Pro.
Future<void> _showPageLimitSheet(
  BuildContext context,
  WidgetRef ref,
  int pages,
) async {
  final l = context.l;
  final allowed = FreeTier.allowedPages(
    pro: proActive(),
    rewardedExtra: ref.read(pageAllowanceProvider),
  );
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 4, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l.unlockPagesTitle,
              style: Theme.of(sheet).textTheme.titleLarge,
            ),
            const SizedBox(height: 10),
            Text(
              l.pageLimitFree(
                context.num(allowed),
                context.num(pages),
                context.num(FreeTier.rewardedPages),
                context.num(PdfSettings.maxPages),
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              icon: const Icon(Icons.ondemand_video_outlined),
              label: Text(
                l.watchAdForPages(context.num(FreeTier.rewardedPages)),
              ),
              onPressed: () async {
                Navigator.pop(sheet);
                final earned = await ref.read(rewardedAdRunnerProvider)();
                if (!context.mounted) return;
                if (earned) {
                  ref.read(pageAllowanceProvider.notifier).grantRewarded();
                  notice(context, l.adUnlockedPages);
                } else {
                  notice(context, l.adUnlockFailed);
                }
              },
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () {
                Navigator.pop(sheet);
                context.go('/order');
              },
              child: Text(l.removePages),
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () {
                Navigator.pop(sheet);
                openProOffer(context, ref);
              },
              child: Text(l.proUnlockAll),
            ),
          ],
        ),
      ),
    ),
  );
}

class GuidesPage extends ConsumerStatefulWidget {
  const GuidesPage({super.key, this.id});
  final String? id;
  @override
  ConsumerState<GuidesPage> createState() => _GuidesState();
}

class _GuidesState extends ConsumerState<GuidesPage> {
  bool busy = false;

  Future<void> sample(Guide guide) async {
    final l = context.l;
    if (ref.read(draftProvider).isNotEmpty) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(l.sampleConfirm),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(l.useSample),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(l.replaceSample),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
    }
    setState(() => busy = true);
    try {
      await ref.read(draftProvider.notifier).replaceWith(guide);
      if (mounted) {
        context.go('/');
        context.push('/order');
      }
    } catch (_) {
      if (mounted) notice(context, l.badPhotos);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  bool _isOpen(int index, Guide guide, Set<String> unlocked) =>
      proActive() || FreeTier.isGuideFree(index) || unlocked.contains(guide.id);

  Future<void> _lockedTap(Guide guide) async {
    final l = context.l;
    final unlocks = ref.read(guideUnlocksProvider);
    final canReward =
        unlocks.length < FreeTier.maxRewardedGuidesPerDay &&
        !unlocks.contains(guide.id);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l.unlockGuideTitle,
                style: Theme.of(sheet).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              Text(canReward ? l.guidesBody : l.dailyUnlockLimit),
              const SizedBox(height: 18),
              if (canReward) ...[
                FilledButton.icon(
                  icon: const Icon(Icons.ondemand_video_outlined),
                  label: Text(l.watchAdUnlockGuide),
                  onPressed: () async {
                    Navigator.pop(sheet);
                    final earned = await ref.read(rewardedAdRunnerProvider)();
                    if (!mounted) return;
                    if (earned) {
                      await ref
                          .read(guideUnlocksProvider.notifier)
                          .unlock(guide.id);
                      if (mounted) notice(context, l.adUnlockedGuide);
                    } else if (mounted) {
                      notice(context, l.adUnlockFailed);
                    }
                  },
                ),
                const SizedBox(height: 10),
              ],
              OutlinedButton(
                onPressed: () {
                  Navigator.pop(sheet);
                  openProOffer(context, ref);
                },
                child: Text(l.proUnlockAll),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final key = ar ? 'ar' : 'en';
    final unlocked = ref.watch(guideUnlocksProvider);
    return AnimatedBuilder(
      animation: ProStore.instance,
      builder: (context, _) => ref
          .watch(guidesProvider)
          .when(
            loading: () => const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            ),
            error: (_, _) => FocusPage(
              title: l.guidesTitle,
              children: [
                TextButton(
                  onPressed: () => ref.invalidate(guidesProvider),
                  child: Text(l.tryAgain),
                ),
              ],
            ),
            data: (items) {
              final item = items.where((g) => g.id == widget.id).firstOrNull;
              // A locked guide reached by deep link shows the lock, never
              // its contents.
              if (item != null &&
                  !_isOpen(items.indexOf(item), item, unlocked)) {
                return FocusPage(
                  title: item.label(ar),
                  description: l.guidesBody,
                  icon: Icons.lock_outline,
                  headerActions: [
                    IconButton(
                      tooltip: l.settings,
                      onPressed: () => context.push('/settings'),
                      icon: const Icon(Icons.settings_outlined),
                    ),
                  ],
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.lock_outline),
                      title: Text(l.guideLocked),
                      onTap: () => _lockedTap(item),
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: () => openProOffer(context, ref),
                      child: Text(l.proBuy),
                    ),
                  ],
                );
              }
              if (item == null) {
                final openCount = items.indexed
                    .where((e) => _isOpen(e.$1, e.$2, unlocked))
                    .length;
                return FocusPage(
                  title: l.guidesTitle,
                  description: l.guidesBody,
                  icon: Icons.article_outlined,
                  headerActions: [
                    IconButton(
                      tooltip: l.settings,
                      onPressed: () => context.push('/settings'),
                      icon: const Icon(Icons.settings_outlined),
                    ),
                  ],
                  children: [
                    Text(
                      l.guidesFreeLocked(
                        context.num(openCount),
                        context.num(items.length - openCount),
                      ),
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 12),
                    for (final (index, g) in items.indexed)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          _isOpen(index, g, unlocked)
                              ? Icons.folder_open
                              : Icons.lock_outline,
                        ),
                        title: Text(g.label(ar)),
                        subtitle: Text(
                          FreeTier.isGuideFree(index)
                              ? l.guideFree
                              : proActive() || unlocked.contains(g.id)
                              ? l.guideUnlocked
                              : l.guideLocked,
                        ),
                        trailing: _isOpen(index, g, unlocked)
                            ? forwardChevron(context)
                            : null,
                        onTap: () => _isOpen(index, g, unlocked)
                            ? context.push('/guide/${g.id}')
                            : _lockedTap(g),
                      ),
                    if (!proActive()) const NativeAdCard(),
                    const SizedBox(height: 18),
                    Text(
                      l.scanTips,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(l.tipsBody),
                  ],
                );
              }
              return PopScope(
                canPop: !busy,
                child: FocusPage(
                  title: item.label(ar),
                  description: l.guidesBody,
                  icon: Icons.topic_outlined,
                  actions: [
                    FilledButton(
                      onPressed: busy ? null : () => sample(item),
                      child: Text(l.sample),
                    ),
                  ],
                  children: [
                    Text(
                      l.checklist,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final check in item.checks)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.check_circle_outline),
                        title: Text(check[key] as String),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      l.sampleOrder,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final (i, p) in item.pages.indexed)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(child: Text(context.num(i + 1))),
                        title: Text(p[key] as String),
                      ),
                    Text(l.sampleLabel),
                    if (item.url != null)
                      TextButton.icon(
                        onPressed: () async {
                          final base = Uri.parse(item.url!);
                          final uri = base.replace(
                            queryParameters: {
                              ...base.queryParameters,
                              'utm_source': AppConfig.packageSuffix,
                            },
                          );
                          bool opened = false;
                          try {
                            opened = await launchUrl(
                              uri,
                              mode: LaunchMode.externalApplication,
                            );
                          } catch (_) {
                            /* Link is optional. */
                          }
                          if (!opened && context.mounted) {
                            notice(context, l.cannotOpen);
                          }
                        },
                        icon: const Icon(Icons.open_in_new),
                        label: Text(l.official),
                      ),
                  ],
                ),
              );
            },
          ),
    );
  }
}
