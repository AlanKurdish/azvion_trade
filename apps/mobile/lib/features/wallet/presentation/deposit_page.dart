import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/di/injection.dart';
import '../../../core/network/api_errors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../l10n/app_localizations.dart';
import '../data/wallet_datasource.dart';
import '../data/wallet_models.dart';
import 'wallet_ui.dart';

const _maxReceiptBytes = 8 * 1024 * 1024;
const _minAmount = 1.0;
const _maxAmount = 1000000.0;

/// Picks the receipt picture. Swapped out in tests.
typedef ReceiptPicker = Future<({Uint8List bytes, String name})?> Function(ImageSource source);

Future<({Uint8List bytes, String name})?> _pickWithImagePicker(ImageSource source) async {
  // A size and quality make iOS hand back a JPEG instead of HEIC.
  final file = await ImagePicker().pickImage(source: source, imageQuality: 85, maxWidth: 2200, maxHeight: 2200);
  if (file == null) return null;
  return (bytes: await file.readAsBytes(), name: file.name);
}

/// A deposit in two steps: first only the FIB number to pay, then, once the
/// user says the payment is sent, its number, amount and screenshot.
class DepositPage extends StatefulWidget {
  const DepositPage({super.key, required this.fib, this.picker = _pickWithImagePicker, this.datasource});

  final FibInfo fib;
  final ReceiptPicker picker;
  final WalletDatasource? datasource;

  @override
  State<DepositPage> createState() => _DepositPageState();
}

class _DepositPageState extends State<DepositPage> {
  final _paymentNumber = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _paymentNumberKey = GlobalKey();
  final _amountKey = GlobalKey();
  final _receiptKey = GlobalKey();
  Uint8List? _receipt;
  String _receiptName = 'receipt.jpg';
  bool _busy = false;

  /// The user sent the payment and is on the second step.
  bool _paid = false;
  String? _paymentNumberError;
  String? _amountError;
  String? _receiptError;
  String? _error;

  bool get _open => widget.fib.depositsOpen && widget.fib.account.isNotEmpty;

  @override
  void dispose() {
    _paymentNumber.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final t = AppLocalizations.of(context);
    final source = kIsWeb
        ? ImageSource.gallery
        : await showModalBottomSheet<ImageSource>(
            context: context,
            showDragHandle: true,
            backgroundColor: context.colors.surface,
            builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: const Icon(Icons.photo_library_outlined),
                    title: Text(t.tr('walletFromGallery')),
                    onTap: () => Navigator.pop(ctx, ImageSource.gallery),
                  ),
                  ListTile(
                    leading: const Icon(Icons.photo_camera_outlined),
                    title: Text(t.tr('walletTakePhoto')),
                    onTap: () => Navigator.pop(ctx, ImageSource.camera),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
    if (source == null) return;
    try {
      final picked = await widget.picker(source);
      if (picked == null || !mounted) return;
      if (picked.bytes.length > _maxReceiptBytes) {
        setState(() => _receiptError = t.tr('err_file_too_big'));
        return;
      }
      setState(() {
        _receipt = picked.bytes;
        _receiptName = picked.name.isEmpty ? 'receipt.jpg' : picked.name;
        _receiptError = null;
      });
    } catch (_) {
      if (mounted) setState(() => _receiptError = t.tr('walletPickFailed'));
    }
  }

  Future<void> _submit() async {
    final t = AppLocalizations.of(context);
    final amount = parseAmount(_amount.text);
    setState(() {
      _error = null;
      _paymentNumberError = _paymentNumber.text.trim().isEmpty ? t.tr('walletPaymentNumberRequired') : null;
      _amountError = amount == null
          ? t.tr('walletAmountRequired')
          : amount < _minAmount
          ? t.tr('walletAmountMin', args: {'min': money(_minAmount)})
          : amount > _maxAmount
          ? t.tr('walletAmountMax', args: {'max': money(_maxAmount)})
          : null;
      _receiptError = _receipt == null ? t.tr('err_receipt_required') : null;
    });
    final firstWrong = _paymentNumberError != null
        ? _paymentNumberKey
        : _amountError != null
        ? _amountKey
        : _receiptError != null
        ? _receiptKey
        : null;
    if (firstWrong != null) {
      // The field may be above the screen: the button is at the bottom.
      final field = firstWrong.currentContext;
      if (field != null) {
        Scrollable.ensureVisible(field, alignment: 0.1, duration: const Duration(milliseconds: 250));
      }
      return;
    }
    setState(() => _busy = true);
    try {
      await (widget.datasource ?? sl<WalletDatasource>()).deposit(
        amount: amount!,
        paymentNumber: _paymentNumber.text,
        receipt: _receipt!,
        filename: _receiptName,
        note: _note.text,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(t, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return PopScope(
      // From the second step, back returns to the number; nothing typed is lost.
      canPop: !_paid,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) setState(() => _paid = false);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(t.tr('deposit'))),
        body: !_open
            ? EmptyState(
                icon: Icons.lock_clock_outlined,
                title: t.tr('walletDepositsClosed'),
                message: t.tr('walletDepositsClosedHint'),
              )
            : GestureDetector(
                onTap: () => FocusScope.of(context).unfocus(),
                child: SingleChildScrollView(
                  // Each step starts at its top.
                  key: ValueKey(_paid),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _paid ? _detailsStep(t) : _payStep(t),
                  ),
                ),
              ),
      ),
    );
  }

  /// Step 1: where to send the payment, and nothing to fill in.
  List<Widget> _payStep(AppLocalizations t) => [
    _Step(number: 1, title: t.tr('walletStepSend')),
    _FibCard(fib: widget.fib),
    const SizedBox(height: 16),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        t.tr('walletStepSendHint'),
        style: TextStyle(fontSize: 14, height: 1.5, color: context.colors.muted),
      ),
    ),
    const SizedBox(height: 24),
    PrimaryButton(
      key: const Key('depositPaid'),
      label: t.tr('walletPaidButton'),
      icon: Icons.check_rounded,
      onPressed: () => setState(() => _paid = true),
    ),
  ];

  /// Step 2: proof of the payment.
  List<Widget> _detailsStep(AppLocalizations t) => [
    _Step(number: 2, title: t.tr('walletStepDetails')),
    const SizedBox(height: 4),
    FieldLabel(
      key: _paymentNumberKey,
      label: t.tr('walletPaymentNumber'),
      helper: t.tr('walletPaymentNumberHint'),
      child: TextField(
        key: const Key('depositPaymentNumber'),
        controller: _paymentNumber,
        maxLength: 50,
        textDirection: TextDirection.ltr,
        textInputAction: TextInputAction.next,
        autocorrect: false,
        enableSuggestions: false,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        decoration: InputDecoration(errorText: _paymentNumberError, counterText: ''),
        onChanged: (_) {
          if (_paymentNumberError != null) setState(() => _paymentNumberError = null);
        },
      ),
    ),
    const SizedBox(height: 18),
    FieldLabel(
      key: _amountKey,
      label: t.tr('walletAmountYouSent'),
      helper: t.tr('walletAmountHint'),
      child: Directionality(
        // Amounts read left to right in every language: "$ 250.00".
        textDirection: TextDirection.ltr,
        child: TextField(
          key: const Key('depositAmount'),
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: amountInputFormatters,
          textDirection: TextDirection.ltr,
          textInputAction: TextInputAction.done,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          decoration: InputDecoration(prefixText: '\$ ', hintText: '0.00', errorText: _amountError),
          onChanged: (_) {
            if (_amountError != null) setState(() => _amountError = null);
          },
        ),
      ),
    ),
    const SizedBox(height: 18),
    FieldLabel(
      key: _receiptKey,
      label: t.tr('walletStepReceipt'),
      child: _ReceiptBox(
        bytes: _receipt,
        error: _receiptError,
        onPick: _busy ? null : _pick,
        onRemove: _busy ? null : () => setState(() => _receipt = null),
      ),
    ),
    const SizedBox(height: 18),
    FieldLabel(
      label: t.tr('walletNoteOptional'),
      child: TextField(
        controller: _note,
        maxLength: 500,
        maxLines: 3,
        minLines: 1,
        decoration: InputDecoration(hintText: t.tr('walletNoteHint'), counterText: ''),
      ),
    ),
    if (_error != null) ...[const SizedBox(height: 16), InlineNote(text: _error!, error: true)],
    const SizedBox(height: 20),
    PrimaryButton(
      key: const Key('depositSubmit'),
      label: t.tr('walletSubmitDeposit'),
      icon: Icons.send_rounded,
      busy: _busy,
      onPressed: _submit,
    ),
    const SizedBox(height: 12),
    InlineNote(text: t.tr('walletDepositReviewNote')),
  ];
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.title});

  final int number;
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 2, bottom: 10),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.goldSoft, shape: BoxShape.circle),
            child: Text(
              '$number',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: c.goldText),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.text),
            ),
          ),
        ],
      ),
    );
  }
}

/// The FIB account to send to, with a copy button.
class _FibCard extends StatelessWidget {
  const _FibCard({required this.fib});

  final FibInfo fib;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    return AppCard(
      borderColor: c.gold.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: c.goldSoft, borderRadius: BorderRadius.circular(8)),
                child: Text(
                  'FIB',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: c.goldText, letterSpacing: 1),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(t.tr('walletSendTo'), style: TextStyle(fontSize: 13, color: c.muted)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  fib.account,
                  key: const Key('fibAccount'),
                  textDirection: TextDirection.ltr,
                  // Digits read left to right, but the number sits where the language starts.
                  textAlign: Directionality.of(context) == TextDirection.rtl ? TextAlign.right : TextAlign.left,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: c.text,
                    letterSpacing: 0.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              IconButton.filledTonal(
                tooltip: t.tr('copy'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: fib.account.replaceAll(' ', '')));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.tr('copied'))));
                  }
                },
                icon: const Icon(Icons.copy_rounded, size: 20),
              ),
            ],
          ),
          if (fib.name.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              fib.name,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.goldText),
            ),
          ],
          if (fib.note.isNotEmpty) ...[
            const SizedBox(height: 12),
            InlineNote(text: fib.note, icon: Icons.info_outline),
          ],
        ],
      ),
    );
  }
}

class _ReceiptBox extends StatelessWidget {
  const _ReceiptBox({required this.bytes, required this.error, required this.onPick, required this.onRemove});

  final Uint8List? bytes;
  final String? error;
  final VoidCallback? onPick;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final hasError = error != null;
    if (bytes != null) {
      return Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.card),
            child: Image.memory(bytes!, height: 220, width: double.infinity, fit: BoxFit.cover),
          ),
          PositionedDirectional(
            top: 8,
            end: 8,
            child: Row(
              children: [
                _RoundIcon(icon: Icons.swap_horiz_rounded, tooltip: t.tr('walletChangePhoto'), onTap: onPick),
                const SizedBox(width: 8),
                _RoundIcon(icon: Icons.delete_outline_rounded, tooltip: t.tr('walletRemovePhoto'), onTap: onRemove),
              ],
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: hasError ? c.sellSoft : c.raised,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
            side: BorderSide(color: hasError ? c.sell : c.border, width: hasError ? 1.2 : 1),
          ),
          child: InkWell(
            key: const Key('pickReceipt'),
            onTap: onPick,
            borderRadius: BorderRadius.circular(AppRadius.card),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
              child: Column(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(color: c.goldSoft, borderRadius: BorderRadius.circular(16)),
                    child: Icon(Icons.add_photo_alternate_outlined, color: c.goldText, size: 26),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    t.tr('walletUploadReceipt'),
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: c.text),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    t.tr('walletUploadReceiptHint'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: c.muted, height: 1.4),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (hasError)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, top: 6),
            child: Text(error!, style: TextStyle(color: c.sell, fontSize: 12.5)),
          ),
      ],
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.55),
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        icon: Icon(icon, color: Colors.white, size: 20),
      ),
    );
  }
}
