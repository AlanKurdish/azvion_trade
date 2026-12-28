import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../di/injection.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import 'currency_prefs.dart';

/// Two joined buttons: prices in dollars or in dinars. Nothing while there is no rate to convert with.
class CurrencySwitch extends StatelessWidget {
  const CurrencySwitch({super.key, this.prefs, this.marked, this.margin = EdgeInsets.zero});

  /// The app's own when left out.
  final CurrencyPrefs? prefs;

  /// The currency to mark, null for neither, where that is not simply the one that is shown.
  final PriceCurrency? Function()? marked;

  /// Around the switch, and gone with it.
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final currency = prefs ?? sl<CurrencyPrefs>();
    final t = AppLocalizations.of(context);
    final c = context.colors;
    return ListenableBuilder(
      listenable: currency,
      builder: (context, _) {
        if (!currency.available) return const SizedBox.shrink();
        final marked = this.marked == null ? currency.shown : this.marked!();
        return Padding(
          padding: margin,
          child: Material(
            color: c.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.tile),
              side: BorderSide(color: c.border),
            ),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                textDirection: TextDirection.ltr,
                children: [
                  for (final option in PriceCurrency.values)
                    Tooltip(
                      message: t.tr(option == PriceCurrency.usd ? 'pricesInDollars' : 'pricesInDinars'),
                      child: Semantics(
                        button: true,
                        selected: option == marked,
                        child: InkWell(
                          key: ValueKey('currency_${option.name}'),
                          borderRadius: BorderRadius.circular(AppRadius.tile - 3),
                          onTap: () => currency.choose(option),
                          child: Ink(
                            width: 44,
                            height: 40,
                            decoration: BoxDecoration(
                              color: option == marked ? c.goldSoft : Colors.transparent,
                              borderRadius: BorderRadius.circular(AppRadius.tile - 3),
                            ),
                            child: Center(
                              child: Text(
                                option.code,
                                textScaler: TextScaler.noScaling,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: option == marked ? c.goldText : c.muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The settings with the switch as a row of its own after [before], once there is a rate.
class SettingsGroupWithCurrency extends StatelessWidget {
  const SettingsGroupWithCurrency({super.key, required this.before, required this.after});

  final List<Widget> before;
  final List<Widget> after;

  @override
  Widget build(BuildContext context) {
    final currency = sl<CurrencyPrefs>();
    return ListenableBuilder(
      listenable: currency,
      builder: (context, _) => SettingsGroup(
        children: [
          ...before,
          if (currency.available)
            SettingsRow(
              icon: Icons.currency_exchange_rounded,
              title: AppLocalizations.of(context).tr('pricesIn'),
              trailing: const CurrencySwitch(),
            ),
          ...after,
        ],
      ),
    );
  }
}
