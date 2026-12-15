import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_config.dart';
import 'l10n/app_localizations.dart';
import 'upgrade/pro_store.dart';

final prefsProvider = Provider<SharedPreferencesAsync>(
  (ref) => SharedPreferencesAsync(),
);
final languageProvider = NotifierProvider<AppLanguage, String>(AppLanguage.new);

class AppLanguage extends Notifier<String> {
  @override
  String build() =>
      WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'en'
      ? 'en'
      : 'ar';

  Future<void> restore() async {
    try {
      final code = await ref.read(prefsProvider).getString(AppConfig.localeKey);
      if (ref.mounted && (code == 'ar' || code == 'en')) state = code!;
    } catch (_) {
      // The current session remains usable without persistent settings.
    }
  }

  Future<void> select(String code) async {
    state = code;
    try {
      await ref.read(prefsProvider).setString(AppConfig.localeKey, code);
    } catch (_) {
      // Keep the user's language for this session.
    }
  }
}

extension Digits on BuildContext {
  bool get isArabic => Localizations.localeOf(this).languageCode == 'ar';

  /// Latin digits (0-9) in every language, Arabic included (Muhammad's
  /// fleet rule, 2026-12-15). Never Arabic-Indic digits, and never a
  /// locale number formatter that could convert them.
  String num(int value) => '$value';

  /// Up to three decimals, Latin digits and a Latin decimal mark always.
  String amount(double value) =>
      value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
}

extension L10n on BuildContext {
  AppLocalizations get l => AppLocalizations.of(this)!;
}

/// The status bar sits on the app's own surface, so its icons must be chosen
/// from that colour rather than from the app bar's. Guessing from a transparent
/// or theme-default bar colour is how light icons end up on a cream background.
SystemUiOverlayStyle overlayStyleFor(Color surface) {
  final dark = surface.computeLuminance() > 0.5;
  final icons = dark ? Brightness.dark : Brightness.light;
  return SystemUiOverlayStyle(
    statusBarColor: surface,
    statusBarIconBrightness: icons,
    // iOS reports the opposite: the brightness of the bar itself.
    statusBarBrightness: dark ? Brightness.light : Brightness.dark,
    systemNavigationBarColor: surface,
    systemNavigationBarIconBrightness: icons,
  );
}

ThemeData buildTheme(Brightness brightness, {bool arabic = false}) {
  final dark = brightness == Brightness.dark;
  final colors =
      ColorScheme.fromSeed(
        seedColor: AppConfig.seed,
        brightness: brightness,
      ).copyWith(
        primary: dark ? const Color(0xFFBACBE5) : const Color(0xFF182D4C),
        onPrimary: dark ? const Color(0xFF182D4C) : Colors.white,
        surface: dark ? const Color(0xFF131C28) : const Color(0xFFF2F5F8),
        onSurface: dark ? const Color(0xFFF0F3F8) : const Color(0xFF1A2637),
        surfaceContainerLow: dark
            ? const Color(0xFF192634)
            : const Color(0xFFE8EEF5),
        outlineVariant: dark
            ? const Color(0xFF53657B)
            : const Color(0xFFBBC9D8),
      );
  final base = ThemeData(
    useMaterial3: true,
    // English is named too, not left to the device. A null family means the
    // platform picks, so a capture (or a phone) would stand in a system face
    // and hide whatever the app actually draws.
    fontFamily: arabic ? 'Almarai' : 'NotoLatin',
    fontFamilyFallback: arabic ? const ['NotoLatin'] : const ['Almarai'],
    colorScheme: colors,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(7));
  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontSize: 30,
        fontWeight: FontWeight.w800,
        height: 1.27,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontSize: 19,
        fontWeight: FontWeight.w700,
      ),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(
        fontSize: 16,
        height: 1.5,
      ),
    ),
    scaffoldBackgroundColor: colors.surface,
    cardTheme: CardThemeData(shape: shape, elevation: 0),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      scrolledUnderElevation: 0,
      systemOverlayStyle: overlayStyleFor(colors.surface),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 52),
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 52),
        shape: shape,
      ),
    ),
  );
}

/// A "goes somewhere" chevron that points the way the language reads: left in
/// Arabic, right in English. A hardcoded one is wrong in exactly one language.
Widget forwardChevron(BuildContext context) => Icon(
  Directionality.of(context) == TextDirection.rtl
      ? Icons.chevron_left
      : Icons.chevron_right,
);

class FocusPage extends StatelessWidget {
  const FocusPage({
    super.key,
    required this.title,
    required this.children,
    this.eyebrow,
    this.description,
    this.actions,
    this.headerActions,
    this.icon,
    this.back,
  });
  final String title;
  final String? eyebrow, description;
  final IconData? icon;
  final List<Widget> children;
  final List<Widget>? actions, headerActions;
  final VoidCallback? back;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: back == null ? null : BackButton(onPressed: back),
        title: Text(context.l.brand, style: theme.textTheme.labelLarge),
        actions: headerActions,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: AppConfig.pageWidth),
            child: Column(
              children: [
                // The content takes the height it needs and no more, so a
                // short page does not leave a dead band between its last line
                // and the action bar. When the content is taller than the
                // screen the list fills it and scrolls, and the bar stays put.
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(
                      AppConfig.pagePadding,
                      16,
                      AppConfig.pagePadding,
                      24,
                    ),
                    children: [
                      if (icon != null)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: IconBadge(icon!),
                        ),
                      if (eyebrow != null) ...[
                        const SizedBox(height: 16),
                        Text(
                          eyebrow!,
                          style: theme.textTheme.labelLarge!.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        title,
                        style: theme.textTheme.headlineMedium!.copyWith(
                          fontWeight: FontWeight.w800,
                          height: 1.22,
                        ),
                      ),
                      if (description != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          description!,
                          style: theme.textTheme.bodyLarge!.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            height: 1.48,
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      ...children,
                    ],
                  ),
                ),
                if (actions != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppConfig.pagePadding,
                      8,
                      AppConfig.pagePadding,
                      12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: actions!,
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

class IconBadge extends StatelessWidget {
  const IconBadge(this.icon, {super.key});
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(17),
      ),
      child: Icon(icon, color: colors.onPrimaryContainer, size: 26),
    );
  }
}

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    return FocusPage(
      title: l.settings,
      icon: Icons.settings_outlined,
      children: [
        Text(l.language, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in [('ar', l.arabic), ('en', l.english)])
              ChoiceChip(
                label: Text(item.$2),
                selected: ref.watch(languageProvider) == item.$1,
                onSelected: (_) =>
                    ref.read(languageProvider.notifier).select(item.$1),
              ),
          ],
        ),
        const SizedBox(height: 22),
        AnimatedBuilder(
          animation: ProStore.instance,
          builder: (context, _) => ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.workspace_premium_outlined),
            title: Text(
              ProStore.instance.pro ? l.proActiveLabel : l.upgradePro,
            ),
            trailing: forwardChevron(context),
            onTap: ProStore.instance.pro
                ? null
                : () => context.push('/pro'),
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.restore_outlined),
          title: Text(l.restorePurchases),
          onTap: () async {
            final restored = await ProStore.instance.restore();
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(restored ? l.restored : l.restoreNone),
                ),
              );
            }
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.lock_outline),
          title: Text(l.privacy),
          trailing: forwardChevron(context),
          onTap: () => context.push('/privacy'),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.description_outlined),
          title: Text(l.terms),
          trailing: forwardChevron(context),
          onTap: () => context.push('/terms'),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.chat_outlined),
          title: Text(l.whatsappSupport),
          onTap: () async {
            var opened = false;
            try {
              opened = await launchUrl(AppConfig.whatsappUri, mode: LaunchMode.externalApplication);
            } catch (_) {
              // The button is the contact; no number is shown as text.
            }
            if (!opened && context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(l.cannotOpen)));
            }
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.language_outlined),
          title: Text(l.website),
          subtitle: Text(l.websiteBody),
          trailing: const Icon(Icons.open_in_new),
          onTap: () async {
            var opened = false;
            try {
              opened = await launchUrl(
                AppConfig.website,
                mode: LaunchMode.externalApplication,
              );
            } catch (_) {
              // Fall through to the plain message below.
            }
            if (!opened && context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(l.cannotOpen)));
            }
          },
        ),
        const SizedBox(height: 12),
        Text(l.developer, style: Theme.of(context).textTheme.labelLarge),
      ],
    );
  }
}

class PolicyPage extends StatelessWidget {
  const PolicyPage({super.key, required this.terms});
  final bool terms;
  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return FocusPage(
      title: terms ? l.terms : l.privacy,
      icon: terms ? Icons.description_outlined : Icons.lock_outline,
      children: [
        Text(
          terms ? l.termsBody : l.privacyBody,
          style: Theme.of(context).textTheme.bodyLarge!.copyWith(height: 1.58),
        ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: () async {
            final uri = terms ? AppConfig.terms : AppConfig.portfolioPrivacy;
            bool opened = false;
            try {
              opened = await launchUrl(
                uri,
                mode: LaunchMode.externalApplication,
              );
            } catch (_) {
              /* Leave the in-app copy available. */
            }
            if (!opened && context.mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(l.cannotOpen)));
            }
          },
          icon: const Icon(Icons.open_in_new),
          label: Text(terms ? l.fullTerms : l.portfolioPrivacy),
        ),
      ],
    );
  }
}

/// A file size with its unit, both read from the same byte count. Under a
/// megabyte it is whole kilobytes, so the size and the cap can be shown in one
/// unit with no decimal mark to reorder in Arabic.
class FileSize {
  const FileSize(this.number, this.unit);
  final String number, unit;
  String get label => '$number $unit';
}

/// A page count as it is written inside a sentence. Arabic does not put a
/// numeral on the singular: one page is صفحة واحدة, not ١ صفحة. Every other
/// count takes the numeral and the ICU form the string table already carries.
String pagesLabel(BuildContext context, int pages) {
  if (pages == 1) return context.l.onePage;
  return '${context.num(pages)} ${context.l.unitPages(pages)}';
}

FileSize fileSize(BuildContext context, int bytes) {
  final l = context.l;
  final String number;
  final String unit;
  if (bytes < 1000000) {
    number = context.num((bytes / 1000).round());
    unit = l.unitKb;
  } else {
    number = context.amount((bytes / 1000000 * 10).round() / 10);
    unit = l.unitMb;
  }
  // Left-to-right isolate: the digits keep their order inside Arabic text.
  return FileSize('\u2066$number\u2069', unit);
}
