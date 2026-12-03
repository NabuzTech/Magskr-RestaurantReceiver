import 'package:flutter/material.dart';
import 'package:get/get.dart' hide FormData, MultipartFile;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../api/repository/api_repository.dart';
import '../../constants/constant.dart';
import '../../models/goodshine_model.dart';
import '../../models/offers_model.dart';
import '../Offers/offers_widgets.dart';
import '../Order/OrderDetailEnglish.dart';
import 'goodshine.dart';

/// One Goodshine: history, correction, void.
class GoodshineDetail extends StatefulWidget {
  final String storeId;
  final String cardId;
  final bool readOnly;

  const GoodshineDetail(
      {super.key, required this.storeId, required this.cardId, required this.readOnly});

  @override
  State<GoodshineDetail> createState() => _GoodshineDetailState();
}

class _GoodshineDetailState extends State<GoodshineDetail> {
  final _api = CallService();
  GiftCard? _card;
  String? _error;
  bool _busy = false;
  String? _lastAction;
  String _idempotencyKey = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final card = await _api.getGiftCard(widget.storeId, widget.cardId);
      if (mounted) setState(() => _card = card);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  /// Same action again (retry) keeps its key, so nothing is booked twice.
  Future<void> _book(String action, Future<void> Function(String key) call) async {
    if (action != _lastAction) {
      _lastAction = action;
      _idempotencyKey = const Uuid().v4();
    }
    setState(() => _busy = true);
    try {
      await call(_idempotencyKey);
      _lastAction = null; // booked: the next tap is a new one
      await _load();
    } catch (e) {
      offerError(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Asks for a reason and a confirmation, then ends the card for good.
  Future<void> _void() async {
    final reason = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text('void'.tr, style: offerTitleStyle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OfferTextField('reason'.tr, reason, maxLength: 200),
            Text('really_this_cannot_be_undone_the'.tr,
                style: TextStyle(color: offerRed, fontSize: 12)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text('vc_cancel'.tr)),
          TextButton(
              onPressed: () => Navigator.pop(context, reason.text.trim()),
              child: Text('void'.tr, style: TextStyle(color: offerRed))),
        ],
      ),
    );
    if (text == null) return;
    await _book('void $text', (key) => _api.voidGiftCard(widget.storeId, widget.cardId, text, key));
  }

  /// Edit Balance sheet: an amount (typed or from a chip), - or +, and a reason.
  Future<void> _edit() async {
    final card = _card;
    if (card == null) return;
    final input = await showModalBottomSheet<(int, String)>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const _BalanceSheet(),
    );
    if (input == null) return;
    final (minor, reason) = input;
    await _book('adjust $minor $reason',
        (key) => _api.adjustGiftCard(widget.storeId, widget.cardId, minor, reason, key));
  }

  /// order_ref "order-78360" -> order 78360
  Future<void> _openOrder(int id) async {
    setState(() => _busy = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final order =
          await ApiRepo().getNewOrderData(prefs.getString(valueShared_BEARER_KEY) ?? '', id);
      if (order.id == null) throw order.mess ?? 'order_not_found'.tr;
      Get.to(() => OrderDetailEnglish(order));
    } catch (e) {
      offerError(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final card = _card;
    return OfferSheet(
      title: card?.code ?? 'gutschein'.tr,
      centerActions: true,
      actions: [
        if (card != null && !widget.readOnly && card.status != 'voided') ...[
          Expanded(
              child: OfferButton('vc_edit'.tr,
                  icon: Icons.edit_outlined, large: true, onTap: _busy ? null : _edit)),
          const SizedBox(width: 12),
          // The "Void" action, shown to the owner as "Deactivate".
          Expanded(
              child: OfferButton('void'.tr,
                  icon: Icons.block,
                  large: true,
                  color: offerRed,
                  onTap: _busy ? null : _void)),
        ],
      ],
      children: [
        if (_busy || (card == null && _error == null))
          const Center(child: CircularProgressIndicator(color: offerOrange)),
        if (_error != null && card == null) Text(_error!, style: offerHintStyle),
        if (card != null) ...[
          Row(
            children: [
              Expanded(child: Text(euro(card.balanceMinor), style: offerTitleStyle)),
              OfferChip('vstatus_${card.status}'.tr, color: gutscheinColor(card.status)),
            ],
          ),
          Text(
            '${'bought_amount_usable_now_available'.trParams({'amount': euro(card.initialMinor), 'available': euro(card.availableMinor)})}'
            '${card.reservedMinor > 0 ? ' · ${'reserved_amount'.trParams({'amount': euro(card.reservedMinor)})}' : ''}',
            style: offerHintStyle,
          ),
          if (card.expiresAt != null)
            Text('vc_valid_until_date'.trParams({'date': DateFormat('dd.MM.yyyy').format(card.expiresAt!)}),
                style: offerHintStyle),
          if (card.recipientName?.isNotEmpty == true)
            Text('for_name'.trParams({'name': '${card.recipientName}'}), style: offerHintStyle),
          if (card.message?.isNotEmpty == true) Text(card.message!, style: offerHintStyle),
          const Divider(height: 24),
          Text('history'.tr, style: offerLabelStyle),
          for (final entry in card.ledger) _entry(entry),
        ],
      ],
    );
  }

  Widget _entry(LedgerEntry entry) {
    final orderId = int.tryParse(entry.orderRef?.replaceFirst('order-', '') ?? '');
    final label = switch (entry.type) {
      'issue' => 'bought'.tr,
      'redeem' => 'spent'.tr,
      'refund' => 'refund'.tr,
      'adjust' => 'correction'.tr,
      'void' => 'voided'.tr,
      _ => entry.type,
    };
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      onTap: orderId == null || _busy ? null : () => _openOrder(orderId),
      title: Text(orderId == null ? label : '$label · ${'vc_order_label'.tr} $orderId ›', style: offerLabelStyle),
      subtitle: Text(
        [
          if (entry.createdAt != null) DateFormat('dd.MM.yyyy HH:mm').format(entry.createdAt!),
          if (entry.reason != null) entry.reason!,
        ].join(' · '),
        style: offerHintStyle,
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text('${entry.amountMinor > 0 ? '+' : ''}${euro(entry.amountMinor)}',
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: entry.amountMinor < 0 ? offerRed : const Color(0xFF15803D))),
          Text(euro(entry.balanceAfterMinor), style: offerHintStyle),
        ],
      ),
    );
  }
}

/// Bottom sheet of the Edit button: pick - or + (default +), type an amount (default 5) or
/// tap a chip to put its value in the field. Pops (signed cents, reason).
class _BalanceSheet extends StatefulWidget {
  const _BalanceSheet();

  @override
  State<_BalanceSheet> createState() => _BalanceSheetState();
}

class _BalanceSheetState extends State<_BalanceSheet> {
  final _amount = TextEditingController(text: '5');
  final _reason = TextEditingController();
  bool _add = true;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _save() {
    final minor = toMinor(_amount.text)?.abs();
    if (minor == null || minor == 0) return offerError('enter_an_amount_other_than_0'.tr);
    Navigator.pop(context, (_add ? minor : -minor, _reason.text.trim()));
  }

  /// The chosen sign is filled, the other one is faded.
  Widget _round(IconData icon, Color color, bool add) {
    final on = _add == add;
    return Material(
      color: on ? color : color.withValues(alpha: 0.12),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => setState(() => _add = add),
        child: SizedBox(width: 44, height: 44, child: Icon(icon, color: on ? Colors.white : color)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                      color: Colors.grey.shade400, borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 12),
              Row(
                children: [
                  const SizedBox(width: 48),
                  Expanded(
                      child: Column(
                    children: [
                      Text('edit_balance'.tr, style: offerTitleStyle.copyWith(fontSize: 18)),
                      const SizedBox(height: 4),
                      Text('adjust_balance_hint'.tr, style: offerHintStyle),
                    ],
                  )),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    _round(Icons.remove, offerRed, false),
                    Expanded(
                      child: TextField(
                        key: const Key('balance-field'),
                        controller: _amount,
                        textAlign: TextAlign.center,
                        keyboardType: TextInputType.text,
                        style: offerTitleStyle.copyWith(fontSize: 26),
                        decoration: const InputDecoration(
                            prefixText: '€', border: InputBorder.none, isDense: true),
                      ),
                    ),
                    _round(Icons.add, const Color(0xFF15803D), true),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final v in [5, 10, 25, 50, 100])
                    ActionChip(
                        label: Text('${_add ? '+' : '-'}€$v'),
                        onPressed: () => setState(() => _amount.text = '$v')),
                ],
              ),
              const SizedBox(height: 12),
              OfferTextField('reason'.tr, _reason, maxLength: 200),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                      child: OfferButton('vc_cancel'.tr,
                          large: true, onTap: () => Navigator.pop(context))),
                  const SizedBox(width: 12),
                  Expanded(
                      child: OfferButton('vc_save'.tr,
                          large: true, color: offerOrange, onTap: _save)),
                ],
              ),
            ],
          ),
        ),
      );
}
