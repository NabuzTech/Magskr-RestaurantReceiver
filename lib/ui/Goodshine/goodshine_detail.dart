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

  /// +/- popup: asks for an amount (always positive) and a reason (3-200 characters).
  /// Returns the signed cents and the reason.
  Future<(int, String)?> _ask({required bool add}) {
    final amount = TextEditingController();
    final reason = TextEditingController();
    return showDialog<(int, String)>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(add ? 'add_balance'.tr : 'remove_balance'.tr, style: offerTitleStyle),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OfferTextField('vc_amount_eur'.tr, amount),
                OfferTextField('reason'.tr, reason, maxLength: 200),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text('vc_cancel'.tr)),
          TextButton(
            onPressed: () {
              final minor = toMinor(amount.text)?.abs();
              final text = reason.text.trim();
              if (minor == null || minor == 0) {
                return offerError('enter_an_amount_other_than_0'.tr);
              }
              Navigator.pop(context, (add ? minor : -minor, text));
            },
            child: Text('vc_save'.tr, style: TextStyle(color: add ? const Color(0xFF15803D) : offerRed)),
          ),
        ],
      ),
    );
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

  Future<void> _adjust(bool add) async {
    final input = await _ask(add: add);
    if (input == null) return;
    final (minor, reason) = input;
    await _book('adjust $minor $reason',
        (key) => _api.adjustGiftCard(widget.storeId, widget.cardId, minor, reason, key));
  }

  Widget _signButton(IconData icon, Color color, bool add) => Material(
        color: color,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: _busy ? null : () => _adjust(add),
          child: SizedBox(width: 44, height: 44, child: Icon(icon, color: Colors.white)),
        ),
      );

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
      actions: [
        // The "Void" action, shown to the owner as "Deactivate".
        if (card != null && !widget.readOnly && card.status != 'voided')
          OfferButton('void'.tr, icon: Icons.block, color: offerRed, onTap: _busy ? null : _void),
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
          if (!widget.readOnly && card.status != 'voided') ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _signButton(Icons.remove, offerRed, false),
                const SizedBox(width: 24),
                _signButton(Icons.add, const Color(0xFF15803D), true),
              ],
            ),
            const SizedBox(height: 4),
          ],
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
