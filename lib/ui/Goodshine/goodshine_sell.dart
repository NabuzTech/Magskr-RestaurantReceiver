import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart' hide FormData, MultipartFile;

import '../../api/repository/api_repository.dart';
import '../../models/goodshine_model.dart';
import '../../models/offers_model.dart';
import '../Offers/offers_widgets.dart';
import 'goodshine_pdf.dart';

/// Cash sale at the counter.
class GoodshineSell extends StatefulWidget {
  final String storeId;

  const GoodshineSell({super.key, required this.storeId});

  @override
  State<GoodshineSell> createState() => _GoodshineSellState();
}

class _GoodshineSellState extends State<GoodshineSell> {
  final _amount = TextEditingController();
  final _buyerName = TextEditingController();
  final _buyerEmail = TextEditingController();
  final _recipient = TextEditingController();
  final _message = TextEditingController();
  bool _saving = false;
  GiftCardSale? _sale;
  List<GiftDeal> _deals = []; // deals that can be sold right now
  GiftDeal? _deal; // chosen deal; replaces the amount

  @override
  void initState() {
    super.initState();
    _loadDeals();
  }

  Future<void> _loadDeals() async {
    try {
      final deals = await CallService().getGiftDeals(widget.storeId);
      if (mounted) setState(() => _deals = [for (final d in deals) if (d.status == 'active') d]);
    } catch (e) {
      debugPrint('Goodshine deals failed: $e'); // selling without a deal still works
    }
  }

  @override
  void dispose() {
    for (final c in [_amount, _buyerName, _buyerEmail, _recipient, _message]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _sell() async {
    if (_saving) return;
    final minor = toMinor(_amount.text);
    if (_deal == null && (minor == null || minor < 500 || minor > 50000)) {
      return offerError('amount_must_be_eur_5_to'.tr);
    }
    final email = _buyerEmail.text.trim();
    if (email.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return offerError('buyer_email_is_not_valid'.tr);
    }
    setState(() => _saving = true);
    final text = {
      'buyer_name': _buyerName.text.trim(),
      'buyer_email': email,
      'recipient_name': _recipient.text.trim(),
      'message': _message.text.trim(),
    }..removeWhere((_, v) => v.isEmpty);
    try {
      final sale = await CallService().sellGiftCard(widget.storeId, {
        // A deal replaces the amount (never both, never a price). Euros as typed: 30 stays 30.
        if (_deal != null) 'deal_id': _deal!.dealId else 'amount': euroNum(minor!),
        ...text,
      });
      if (mounted) setState(() => _sale = sale);
    } catch (e) {
      if (_deal != null) unawaited(_loadDeals()); // sold out / ended: refresh the choices
      offerError('$e\n${'check_the_sales_list_before_selling'.tr}');
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final sale = _sale;
    if (sale != null) return _done(sale);
    return OfferSheet(
      title: 'sell_gutschein'.tr,
      centerActions: true,
      actions: [
        Expanded(
            child: OfferButton('vc_cancel'.tr, large: true, onTap: () => Navigator.pop(context))),
        const SizedBox(width: 12),
        Expanded(
            child: OfferButton(_saving ? 'selling'.tr : 'sell_cash'.tr,
                large: true, color: offerOrange, onTap: _saving ? null : _sell)),
      ],
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final amount in [25, 50, 100])
              OfferButton('€$amount', onTap: () {
                _amount.text = '$amount';
                setState(() => _deal = null);
              }),
            for (final d in _deals)
              ChoiceChip(
                label: Text('deal_value_for_price'.trParams(
                    {'value': '€${d.value.toStringAsFixed(0)}', 'price': '€${d.price.toStringAsFixed(0)}'})),
                selected: _deal?.dealId == d.dealId,
                onSelected: (on) => setState(() {
                  _deal = on ? d : null;
                  _amount.text = on ? '${d.value}' : '';
                }),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (_deal != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('deal_cash_to_take'.trParams({'price': signedEuro(_deal!.price)}),
                style: offerTitleStyle),
          ),
        OfferTextField('amount_eur'.tr, _amount,
            help: 'eur_5_to_eur_500_take'.tr, enabled: _deal == null),
        OfferTextField('buyer_name'.tr, _buyerName, maxLength: 100),
        OfferTextField('buyer_email'.tr, _buyerEmail, help: 'if_set_the_gutschein_is_emailed'.tr),
        OfferTextField('recipient_name'.tr, _recipient, help: 'printed_on_the_pdf'.tr, maxLength: 100),
        OfferTextField('message'.tr, _message,
            help: 'printed_on_the_pdf'.tr, maxLines: 3, maxLength: 300),
      ],
    );
  }

  Widget _done(GiftCardSale sale) => OfferSheet(
        title: 'gutschein_sold'.tr,
        actions: [
          if (sale.status == 'issued')
            OfferButton('print_pdf'.tr, icon: Icons.picture_as_pdf_outlined, onTap: () async {
              try {
                await openGutscheinPdf(widget.storeId, sale.saleId, sale.code);
              } catch (e) {
                offerError(e);
              }
            }),
          const SizedBox(width: 8),
          OfferButton('done'.tr, color: offerOrange, onTap: () => Navigator.pop(context)),
        ],
        children: [
          Center(
            child: Column(
              children: [
                Text(signedEuro(sale.amount), style: offerTitleStyle.copyWith(fontSize: 28)),
                if (sale.price != sale.amount)
                  Text('deal_cash_to_take'.trParams({'price': signedEuro(sale.price)}),
                      style: offerTitleStyle),
                const SizedBox(height: 12),
                if (sale.status == 'issued' && sale.code != null)
                  SelectableText(sale.code!, style: offerTitleStyle.copyWith(fontSize: 22))
                else
                 Text(
                      'being_created_it_is_created_automatically'.tr,
                      textAlign: TextAlign.center),
              ],
            ),
          ),
        ],
      );
}
