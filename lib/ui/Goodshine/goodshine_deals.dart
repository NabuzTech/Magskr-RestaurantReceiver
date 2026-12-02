import 'package:flutter/material.dart';
import 'package:get/get.dart' hide FormData, MultipartFile;
import 'package:intl/intl.dart';

import '../../api/repository/api_repository.dart';
import '../../models/goodshine_model.dart';
import '../../models/offers_model.dart';
import '../Offers/offers_widgets.dart';

Color dealColor(String status) => switch (status) {
      'active' => const Color(0xFF15803D),
      'scheduled' => const Color(0xFFB45309),
      'sold_out' => offerRed,
      _ => Colors.grey,
    };

final _dateFormat = DateFormat('dd.MM.yyyy HH:mm');

String _eur(double v) => '€${v.toStringAsFixed(2)}';

/// Create (deal == null) or edit a deal. Pops `true` after a save.
class GoodshineDealForm extends StatefulWidget {
  final String storeId;
  final GiftDeal? deal;

  const GoodshineDealForm({super.key, required this.storeId, this.deal});

  @override
  State<GoodshineDealForm> createState() => _GoodshineDealFormState();
}

class _GoodshineDealFormState extends State<GoodshineDealForm> {
  late final _price = TextEditingController(text: _num(widget.deal?.price));
  late final _value = TextEditingController(text: _num(widget.deal?.value));
  late final _label = TextEditingController(text: widget.deal?.label ?? '');
  late final _maxSold = TextEditingController(text: '${widget.deal?.maxSold ?? ''}');
  late DateTime? _starts = widget.deal?.startsAt;
  late DateTime? _ends = widget.deal?.endsAt;
  late bool _active = widget.deal?.isActive ?? true;
  bool _saving = false;

  static String _num(double? v) =>
      v == null ? '' : (v == v.roundToDouble() ? '${v.toInt()}' : '$v');

  @override
  void dispose() {
    for (final c in [_price, _value, _label, _maxSold]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<DateTime?> _pick(DateTime? current) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: current ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (date == null || !mounted) return null;
    final time = await showTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(current ?? now));
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  Widget _dateField(String label, DateTime? value, void Function(DateTime?) set) => OfferField(
        label,
        child: InkWell(
          onTap: () async {
            final picked = await _pick(value);
            if (picked != null) setState(() => set(picked));
          },
          child: InputDecorator(
            decoration: offerDecoration().copyWith(
              suffixIcon: value == null
                  ? const Icon(Icons.event, size: 18)
                  : IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () => setState(() => set(null))),
            ),
            child: Text(value == null ? '–' : _dateFormat.format(value),
                style: const TextStyle(fontSize: 13)),
          ),
        ),
      );

  Future<void> _save() async {
    if (_saving) return;
    final price = toMinor(_price.text), value = toMinor(_value.text);
    if (price == null || value == null || price < 500 || value < 500 || price > 50000 || value > 50000) {
      return offerError('deal_amount_range'.tr);
    }
    if (price >= value) return offerError('deal_price_below_value'.tr);
    if (_starts != null && _ends != null && !_starts!.isBefore(_ends!)) {
      return offerError('deal_dates_order'.tr);
    }
    final maxText = _maxSold.text.trim();
    final max = maxText.isEmpty ? null : int.tryParse(maxText);
    if (maxText.isNotEmpty && (max == null || max < 1)) return offerError('deal_max_sold_invalid'.tr);

    // Berlin wall time as typed, no zone.
    String? iso(DateTime? d) => d == null ? null : DateFormat("yyyy-MM-dd'T'HH:mm:ss").format(d);
    final body = {
      'price': euroNum(price),
      'value': euroNum(value),
      if (_label.text.trim().isNotEmpty) 'label': _label.text.trim(),
      'starts_at': iso(_starts),
      'ends_at': iso(_ends),
      'max_sold': max,
      'is_active': _active,
    };
    setState(() => _saving = true);
    try {
      final api = CallService();
      widget.deal == null
          ? await api.createGiftDeal(widget.storeId, body)
          : await api.updateGiftDeal(widget.storeId, widget.deal!.dealId, body);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      offerError(e);
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final locked = widget.deal?.locked ?? false;
    return OfferSheet(
      title: widget.deal == null ? 'add_deal'.tr : 'edit_deal'.tr,
      centerActions: true,
      actions: [
        Expanded(
            child: OfferButton('vc_cancel'.tr, large: true, onTap: () => Navigator.pop(context))),
        const SizedBox(width: 12),
        Expanded(
            child: OfferButton('vc_save'.tr,
                large: true, color: offerOrange, onTap: _saving ? null : _save)),
      ],
      children: [
        OfferTextField('deal_price'.tr, _price,
            help: locked ? 'deal_locked_hint'.tr : 'deal_price_help'.tr, enabled: !locked),
        OfferTextField('deal_value'.tr, _value, enabled: !locked),
        OfferTextField('deal_label'.tr, _label, maxLength: 60),
        _dateField('deal_starts_at'.tr, _starts, (d) => _starts = d),
        _dateField('deal_ends_at'.tr, _ends, (d) => _ends = d),
        OfferTextField('deal_max_sold'.tr, _maxSold, help: 'deal_max_sold_help'.tr),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          activeThumbColor: offerOrange,
          title: Text('deal_active'.tr, style: const TextStyle(fontSize: 13)),
          value: _active,
          onChanged: (v) => setState(() => _active = v),
        ),
      ],
    );
  }
}

/// One deal in the list: "€50.00 Goodshine for €40.00", status, stock and dates.
class GoodshineDealCard extends StatelessWidget {
  final GiftDeal deal;
  final bool readOnly;
  final VoidCallback onEdit;
  final VoidCallback onStop;

  const GoodshineDealCard(
      {super.key,
      required this.deal,
      required this.readOnly,
      required this.onEdit,
      required this.onStop});

  @override
  Widget build(BuildContext context) {
    final detail = [
      if (deal.startsAt != null && deal.status == 'scheduled')
        'deal_starts_on'.trParams({'date': _dateFormat.format(deal.startsAt!)}),
      if (deal.endsAt != null) 'deal_until'.trParams({'date': _dateFormat.format(deal.endsAt!)}),
      deal.maxSold == null
          ? 'deal_unlimited'.tr
          : 'deal_left'.trParams({'left': '${deal.left ?? 0}', 'max': '${deal.maxSold}'}),
      'deal_sold_pending'.trParams({'sold': '${deal.sold}', 'pending': '${deal.pending}'}),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: Colors.grey.shade200),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: readOnly ? null : onEdit,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                        child: Text('deal_value_for_price'.trParams(
                                {'value': _eur(deal.value), 'price': _eur(deal.price)}),
                            style: offerLabelStyle.copyWith(fontSize: 14))),
                    OfferChip('dstatus_${deal.status}'.tr, color: dealColor(deal.status)),
                  ],
                ),
                if (deal.label.isNotEmpty) Text(deal.label, style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 4),
                Text(detail, style: offerHintStyle),
                if (!readOnly && deal.isActive && deal.status != 'ended') ...[
                  const SizedBox(height: 8),
                  OfferButton('stop_deal'.tr, icon: Icons.stop_circle_outlined, onTap: onStop),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// PUT body of [deal] with everything unchanged except [isActive] (stopping = all fields + off).
Map<String, dynamic> dealBody(GiftDeal deal, {required bool isActive}) {
  String? iso(DateTime? d) => d == null ? null : DateFormat("yyyy-MM-dd'T'HH:mm:ss").format(d);
  num n(double v) => v == v.roundToDouble() ? v.toInt() : v;
  return {
    'price': n(deal.price),
    'value': n(deal.value),
    if (deal.label.isNotEmpty) 'label': deal.label,
    'starts_at': iso(deal.startsAt),
    'ends_at': iso(deal.endsAt),
    'max_sold': deal.maxSold,
    'is_active': isActive,
  };
}
