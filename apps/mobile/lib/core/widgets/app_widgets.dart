import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

/// Large left-aligned page title used at the top of every tab.
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.overline, this.trailing, this.padding});

  final String title;
  final String? overline;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: padding ?? const EdgeInsetsDirectional.fromSTEB(20, 16, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (overline != null) ...[
                  Text(overline!, style: TextStyle(fontSize: 13, color: c.muted)),
                  const SizedBox(height: 2),
                ],
                Text(
                  title,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(color: c.text),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Surface card with a hairline border.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
    this.borderColor,
    this.radius = AppRadius.card,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: borderColor ?? c.border),
    );
    return Material(
      color: color ?? c.surface,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Small uppercase muted heading above a group.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.padding = const EdgeInsetsDirectional.fromSTEB(4, 8, 4, 8)});

  final String text;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Text(
        text.toUpperCase(),
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.8, color: context.colors.muted),
      ),
    );
  }
}

/// Rounded pill with an optional leading dot: "Live", "Market open", "Read only".
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.label, required this.color, this.dot = false, this.background});

  final String label;
  final Color color;
  final bool dot;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dot ? 10 : 8, vertical: dot ? 6 : 4),
      decoration: BoxDecoration(
        color: background ?? color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(color: color, fontSize: dot ? 12 : 11, fontWeight: FontWeight.w700, letterSpacing: dot ? 0 : 0.4),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tinted SELL / BUY price tile.
class PriceTile extends StatelessWidget {
  const PriceTile({
    super.key,
    required this.label,
    required this.value,
    required this.color,
    this.unit,
    this.large = false,
    this.dimmed = false,
  });

  final String label;
  final String value;

  /// What the price is in, opposite the label.
  final String? unit;
  final Color color;
  final bool large;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final tint = dimmed ? context.colors.muted : color;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 14 : 12, vertical: large ? 14 : 10),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(large ? AppRadius.control : AppRadius.tile),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: large ? 12 : 11, fontWeight: FontWeight.w600, letterSpacing: 0.6, color: tint),
                ),
              ),
              if (unit != null)
                Text(
                  unit!,
                  style: TextStyle(fontSize: large ? 11.5 : 10.5, fontWeight: FontWeight.w600, color: tint.withValues(alpha: 0.75)),
                ),
            ],
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontSize: large ? 24 : 18,
                fontWeight: FontWeight.w700,
                color: tint,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Square rounded badge for a symbol: "Au", "Ag", or an icon.
class SymbolAvatar extends StatelessWidget {
  const SymbolAvatar({super.key, this.text, this.icon, required this.color, this.size = 42});

  final String? text;
  final IconData? icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: icon != null
          ? Icon(icon, size: size * 0.45, color: color)
          : Text(
              text ?? '',
              style: TextStyle(color: color, fontSize: size * 0.32, fontWeight: FontWeight.w700),
            ),
    );
  }
}

/// A label above a field, as in the design (no floating labels).
class FieldLabel extends StatelessWidget {
  const FieldLabel({super.key, required this.label, required this.child, this.helper});

  final String label;
  final Widget child;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 2, bottom: 6),
          child: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: c.muted)),
        ),
        child,
        if (helper != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 2, top: 6),
            child: Text(helper!, style: TextStyle(fontSize: 12, color: c.muted)),
          ),
      ],
    );
  }
}

/// Password field with a show/hide toggle.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    this.validator,
    this.textInputAction,
    this.onFieldSubmitted,
    this.autofillHints,
    this.suffix,
    this.onChanged,
  });

  final TextEditingController controller;
  final FormFieldValidator<String>? validator;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onFieldSubmitted;
  final Iterable<String>? autofillHints;
  final Widget? suffix;
  final ValueChanged<String>? onChanged;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: widget.controller,
      obscureText: _obscure,
      validator: widget.validator,
      textInputAction: widget.textInputAction,
      onFieldSubmitted: widget.onFieldSubmitted,
      onChanged: widget.onChanged,
      autofillHints: widget.autofillHints,
      decoration: InputDecoration(
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.suffix != null) widget.suffix!,
            IconButton(
              tooltip: _obscure ? 'Show password' : 'Hide password',
              icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-width gold button with a busy state.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, required this.onPressed, this.busy = false, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: busy ? null : onPressed,
        child: busy
            ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: c.onGold))
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
                  Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
                ],
              ),
      ),
    );
  }
}

/// Two or three option toggle in a rounded track (Open / History, Male / Female).
class SegmentedToggle<T> extends StatelessWidget {
  const SegmentedToggle({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.height = 46,
    this.goldSelection = false,
  });

  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  final double height;

  /// Gold fill for the selected option (forms); otherwise a raised tile.
  final bool goldSelection;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      height: height,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: goldSelection ? c.raised : c.surface,
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: [
          for (final entry in options.entries)
            Expanded(
              child: Semantics(
                selected: entry.key == value,
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(entry.key),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: entry.key == value ? (goldSelection ? c.gold : c.raised) : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      entry.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: entry.key == value ? FontWeight.w600 : FontWeight.w500,
                        color: entry.key == value ? (goldSelection ? c.onGold : c.text) : c.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Grouped settings list: rows separated by hairlines inside one card.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: c.border),
            children[i],
          ],
        ],
      ),
    );
  }
}

class SettingsRow extends StatelessWidget {
  const SettingsRow({super.key, required this.icon, required this.title, this.value, this.trailing, this.onTap, this.color});

  final IconData icon;
  final String title;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 20, color: color ?? c.muted),
              const SizedBox(width: 14),
              Expanded(child: Text(title, style: TextStyle(fontSize: 15, color: color ?? c.text))),
              if (value != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 8),
                  child: Text(value!, style: TextStyle(fontSize: 14, color: c.muted)),
                ),
              if (trailing != null) trailing!,
              if (onTap != null && trailing == null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 6),
                  child: Icon(Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left : Icons.chevron_right,
                      size: 20, color: c.muted),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Icon, title, message and an optional action, for empty and error states.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action});

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(20)),
              child: Icon(icon, size: 28, color: c.muted),
            ),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.text)),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(message!, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.45, color: c.muted)),
            ],
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

/// Inline message box under a form (errors in red, notes in muted).
class InlineNote extends StatelessWidget {
  const InlineNote({super.key, required this.text, this.error = false, this.icon});

  final String text;
  final bool error;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = error ? c.sell : c.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: error ? c.sellSoft : c.raised,
        borderRadius: BorderRadius.circular(AppRadius.control),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon ?? (error ? Icons.error_outline : Icons.info_outline), size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13, height: 1.45, color: error ? c.sell : c.muted))),
        ],
      ),
    );
  }
}

/// The AZNE wordmark. The artwork is white, so light mode puts it on a
/// graphite tile.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 120});

  final double size;

  @override
  Widget build(BuildContext context) {
    final image = Image.asset('assets/logo.png', width: size, height: size, fit: BoxFit.contain);
    if (context.isDark) return image;
    return Container(
      padding: EdgeInsets.all(size * 0.08),
      decoration: BoxDecoration(color: const Color(0xFF14161B), borderRadius: BorderRadius.circular(size * 0.22)),
      child: image,
    );
  }
}

/// Six boxes over one hidden field, so paste and SMS autofill work.
class OtpCodeField extends StatefulWidget {
  const OtpCodeField({
    super.key,
    required this.controller,
    this.length = 6,
    this.onCompleted,
    this.hasError = false,
    this.enabled = true,
    this.autofocus = true,
  });

  final TextEditingController controller;
  final int length;
  final ValueChanged<String>? onCompleted;
  final bool hasError;
  final bool enabled;
  final bool autofocus;

  @override
  State<OtpCodeField> createState() => _OtpCodeFieldState();
}

class _OtpCodeFieldState extends State<OtpCodeField> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    _focus.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final code = widget.controller.text;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: [
          // The real input sits under the boxes, invisible but focusable.
          Positioned.fill(
            child: Opacity(
              opacity: 0,
              child: TextField(
                controller: widget.controller,
                focusNode: _focus,
                autofocus: widget.autofocus,
                enabled: widget.enabled,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                maxLength: widget.length,
                showCursor: false,
                enableInteractiveSelection: false,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(widget.length)],
                decoration: const InputDecoration(counterText: '', border: InputBorder.none, filled: false),
                onChanged: (v) {
                  if (v.length == widget.length) widget.onCompleted?.call(v);
                },
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              _focus.requestFocus();
              SystemChannels.textInput.invokeMethod('TextInput.show');
            },
            child: Row(
              children: [
                for (var i = 0; i < widget.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(child: _box(c, i, code)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _box(AppColors c, int i, String code) {
    final filled = i < code.length;
    final active = _focus.hasFocus && (i == code.length || (i == widget.length - 1 && code.length == widget.length));
    final borderColor = widget.hasError ? c.sell : (active ? c.gold : c.border);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      height: 58,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: borderColor, width: active || widget.hasError ? 1.5 : 1),
      ),
      child: filled
          ? Text(code[i], style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: c.text))
          : (active ? Container(width: 2, height: 26, color: c.gold) : null),
    );
  }
}
