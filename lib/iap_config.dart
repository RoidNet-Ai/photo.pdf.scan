/// Store products for the Pro tier. Prices live in Google Play / App Store
/// and are read back through RevenueCat; the app never invents a price.
/// Planned US prices: weekly $2.99, monthly $4.99, yearly $24.99,
/// lifetime $39.99 (competitor study, 2026-12-15).
abstract final class IAPConfig {
  static const weekly = 'pro_weekly';
  static const monthly = 'pro_monthly';
  static const yearly = 'pro_yearly';
  static const lifetime = 'pro_lifetime';

  /// Paywall order: shortest period first, lifetime last.
  static const productIds = [weekly, monthly, yearly, lifetime];

  static const entitlementId = 'pro';
  static const offeringId = 'default';

  static bool isSubscription(String productId) => productId != lifetime;
}
