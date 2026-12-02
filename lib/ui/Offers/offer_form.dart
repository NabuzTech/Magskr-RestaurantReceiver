import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart' hide FormData, MultipartFile;
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../api/repository/api_repository.dart';
import '../../models/get_product_category_list_response_model.dart';
import '../../models/get_store_products_response_model.dart';
import '../../models/offers_model.dart';
import 'offers_widgets.dart';

const _days = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];

/// Store menu, used to name targets and to pick them.
class OfferMenu {
  List<GetProductCategoryList> categories = [];
  List<GetStoreProducts> products = [];

  Map<int, String> options(String type) => switch (type) {
        'category' => {
            for (final c in categories)
              if (c.id != null) c.id!: c.name ?? '${c.id}'
          },
        'product' => {
            for (final p in products)
              if (p.id != null) p.id!: p.name ?? '${p.id}'
          },
        _ => {
            for (final p in products)
              for (final v in p.variants ?? [])
                if (v.id != null) v.id!: '${p.name} — ${v.name}'
          },
      };

  String describe(OfferTarget t) {
    final type = switch (t.type) {
      'category' => 'category'.tr,
      'product' => 'product'.tr,
      _ => 'vc_variant'.tr,
    };
    final prefix = t.exclude ? '${'not'.tr} ' : (t.role == 'get' ? '${'get'.tr} ' : '');
    return '$prefix$type: ${options(t.type)[t.id] ?? '#${t.id}'}';
  }
}

/// New offer (offer == null) or edit offer. Pops true after saving.
class OfferForm extends StatefulWidget {
  final String storeId;
  final Offer? offer;
  final OfferMenu menu;

  const OfferForm({super.key, required this.storeId, this.offer, required this.menu});

  @override
  State<OfferForm> createState() => _OfferFormState();
}

class _OfferFormState extends State<OfferForm> {
  late final Offer _o;
  final _name = TextEditingController();
  final _label = TextEditingController();
  final _description = TextEditingController();
  final _value = TextEditingController();
  final _minSpend = TextEditingController();
  final _maxDiscount = TextEditingController();
  final _totalUses = TextEditingController();
  final _perCustomer = TextEditingController();
  final _priority = TextEditingController();
  final _buyQty = TextEditingController();
  final _getQty = TextEditingController();
  final _maxApplications = TextEditingController();

  bool _saving = false;
  String? _lastBody;
  String _idempotencyKey = '';

  bool get _isEdit => widget.offer != null;
  bool get _triggerLocked => (widget.offer?.usage?.codes ?? 0) > 0;

  @override
  void initState() {
    super.initState();
    // Copy, so closing the sheet changes nothing.
    final source = widget.offer;
    _o = source == null
        ? Offer()
        : Offer.fromJson({
            ...source.toJson(),
            'id': source.id,
            'starts_at': null,
            'ends_at': null,
          });
    _o.startsAt = source?.startsAt;
    _o.endsAt = source?.endsAt;

    _name.text = _o.name;
    _label.text = _o.label ?? '';
    _description.text = _o.description ?? '';
    _value.text = _isEdit ? fromMinor(_o.value) : '';
    _minSpend.text = _o.minSpendMinor == 0 ? '' : fromMinor(_o.minSpendMinor);
    _maxDiscount.text = fromMinor(_o.maxDiscountMinor);
    _totalUses.text = '${_o.maxUsesTotal ?? ''}';
    _perCustomer.text = '${_o.maxUsesPerCustomer ?? ''}';
    _priority.text = '${_o.priority}';
    _buyQty.text = '${_o.buyQty ?? 1}';
    _getQty.text = '${_o.getQty ?? 1}';
    _maxApplications.text = '${_o.maxApplications ?? ''}';
  }

  @override
  void dispose() {
    for (final c in [
      _name, _label, _description, _value, _minSpend, _maxDiscount, //
      _totalUses, _perCustomer, _priority, _buyQty, _getQty, _maxApplications,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> get _allowedAppliesTo => switch (_o.benefit) {
        'free_delivery' => ['delivery'],
        'fixed_price' || 'buy_x_get_y' => ['item'],
        _ => ['item', 'cart'],
      };

  void _setBenefit(String benefit) => setState(() {
        _o.benefit = benefit;
        if (!_allowedAppliesTo.contains(_o.appliesTo)) _o.appliesTo = _allowedAppliesTo.first;
        _value.text = benefit == 'buy_x_get_y' ? '100' : '';
      });

  /// Copies the form into [_o]; returns the first problem, or null.
  String? _collect() {
    int? number(TextEditingController c) => int.tryParse(c.text.trim());
    String? text(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

    final isCode = _o.trigger == 'code';
    final isItem = _o.appliesTo == 'item';
    final isBxgy = _o.benefit == 'buy_x_get_y';

    // A typo must not silently become "none" or "unlimited".
    for (final (label, controller, parse) in [
      ('discount_value'.tr, _value, toMinor),
      ('minimum_order_value'.tr, _minSpend, toMinor),
      if (_o.benefit == 'percent') ('maximum_discount'.tr, _maxDiscount, toMinor),
      if (isCode) ('total_uses'.tr, _totalUses, int.tryParse),
      if (isCode) ('uses_per_customer'.tr, _perCustomer, int.tryParse),
      ('priority'.tr, _priority, int.tryParse),
      if (isBxgy) ('max_times_per_order'.tr, _maxApplications, int.tryParse),
    ]) {
      if (controller.text.trim().isNotEmpty && parse(controller.text.trim()) == null) {
        return 'field_is_not_a_valid_number'.trParams({'field': label});
      }
    }

    _o.name = _name.text.trim();
    _o.label = text(_label);
    _o.description = text(_description);
    _o.value = _o.benefit == 'free_delivery' ? 0 : toMinor(_value.text) ?? 0;
    _o.minSpendMinor = toMinor(_minSpend.text) ?? 0;
    _o.maxDiscountMinor = _o.benefit == 'percent' ? toMinor(_maxDiscount.text) : null;
    _o.maxUsesTotal = isCode ? number(_totalUses) : null;
    _o.maxUsesPerCustomer = isCode ? number(_perCustomer) : null;
    _o.priority = number(_priority) ?? 0;
    _o.buyQty = isBxgy ? number(_buyQty) : null;
    _o.getQty = isBxgy ? number(_getQty) : null;
    _o.maxApplications = isBxgy ? number(_maxApplications) : null;
    final targets = !isItem
        ? <OfferTarget>[]
        : _o.targets.where((t) => isBxgy || t.role != 'get').toList();

    if (_o.name.isEmpty) return 'name_is_required'.tr;
    if (_o.benefit != 'free_delivery' && _o.value <= 0) return 'enter_the_discount_value'.tr;
    if ((_o.benefit == 'percent' || isBxgy) && _o.value > 10000) return 'percent_cannot_be_above_100'.tr;
    if (_o.benefit == 'percent' && _o.appliesTo == 'cart' && _o.maxDiscountMinor == null) {
      return 'a_cart_percentage_needs_a_maximum'.tr;
    }
    if (isBxgy && (_o.buyQty == null || _o.getQty == null)) return 'enter_buy_and_get_quantity'.tr;
    if (_o.benefit == 'fixed_price' && !targets.any((t) => !t.exclude)) {
      return 'a_fixed_price_needs_at_least'.tr;
    }
    if (_o.priority < -1000 || _o.priority > 1000) return 'priority_must_be_1000_to_1000'.tr;
    if (_o.startsAt != null && _o.endsAt != null && !_o.startsAt!.isBefore(_o.endsAt!)) {
      return 'start_must_be_before_end'.tr;
    }
    if (_o.schedules.any((s) => s.start == s.end)) return 'weekly_time_start_and_end_are'.tr;
    if (_o.dates.map((d) => d.date).toSet().length != _o.dates.length) {
      return 'each_special_date_can_only_be'.tr;
    }
    if (_o.dates.any((d) => (d.start == null) != (d.end == null))) {
      return 'special_date_set_both_times_or'.tr;
    }
    _o.targets = targets;
    return null;
  }

  Future<void> _save() async {
    final problem = _collect();
    if (problem != null) return offerError(problem);

    final body = _o.toJson();
    // Same body on retry keeps the key, so nothing is created twice.
    final encoded = jsonEncode(body);
    if (encoded != _lastBody) {
      _lastBody = encoded;
      _idempotencyKey = const Uuid().v4();
    }

    setState(() => _saving = true);
    try {
      _isEdit
          ? await CallService().updateOffer(widget.storeId, _o.id!, body)
          : await CallService().createOffer(widget.storeId, body, _idempotencyKey);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      offerError(e);
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCode = _o.trigger == 'code';
    final isBxgy = _o.benefit == 'buy_x_get_y';
    final valueLabel = switch (_o.benefit) {
      'percent' => 'percent_off'.tr,
      'fixed_off' => 'amount_off_eur'.tr,
      'fixed_price' => 'new_price_eur'.tr,
      _ => 'discount_on_get_items_percent'.tr,
    };

    return OfferSheet(
      title: _isEdit ? 'Edit offer' : 'new_offer'.tr,
      actions: [
        OfferButton('vc_cancel'.tr, onTap: () => Navigator.pop(context)),
        const SizedBox(width: 8),
        OfferButton(
          _saving ? 'saving'.tr : (_isEdit ? 'Save changes' : 'create_offer'.tr),
          color: offerOrange,
          onTap: _saving ? null : _save,
        ),
      ],
      children: [
        OfferTextField('vc_name'.tr, _name,
            hint: 'pizza_happy_hour'.tr,
            help: 'shown_on_receipts_and_in_the'.tr,
            maxLength: 120),
        OfferTextField('badge_label'.tr, _label,
            hint: '-20%', help: 'short_text_on_the_menu'.tr, maxLength: 40),
        OfferTextField('vc_description'.tr, _description,
            hint: 'buy_any_2_pizzas_the_cheapest'.tr,
            help: 'shown_to_customers_with_the_offer'.tr,
            maxLines: 3,
            maxLength: 500),
        OfferField(
          'how_it_applies'.tr,
          help: _triggerLocked ? 'cannot_change_this_offer_already_has'.tr : null,
          child: OfferDropdown<String>(
            value: _o.trigger,
            options: {'auto': 'automatically'.tr, 'code': 'only_with_a_code'.tr},
            onChanged: _triggerLocked ? null : (v) => setState(() => _o.trigger = v),
          ),
        ),
        OfferField(
          'benefit'.tr,
          child: OfferDropdown<String>(
            value: _o.benefit,
            options: {
              'percent': 'percentage_off'.tr,
              'fixed_off': 'amount_off'.tr,
              'fixed_price': 'fixed_price'.tr,
              'free_delivery': 'free_delivery'.tr,
              'buy_x_get_y': 'buy_x_get_y'.tr,
            },
            onChanged: _setBenefit,
          ),
        ),
        OfferField(
          'applies_to'.tr,
          child: OfferDropdown<String>(
            value: _o.appliesTo,
            options: {
              for (final a in _allowedAppliesTo)
                a: const {'item': 'menu_items', 'cart': 'vc_whole_cart', 'delivery': 'delivery_fee'}[a]!.tr
            },
            onChanged: (v) => setState(() => _o.appliesTo = v),
          ),
        ),
        if (isBxgy) ...[
          OfferTextField('buy_quantity'.tr, _buyQty),
          OfferTextField('get_quantity'.tr, _getQty),
        ],
        if (_o.benefit != 'free_delivery') OfferTextField(valueLabel, _value),
        if (isBxgy)
          OfferTextField('max_times_per_order'.tr, _maxApplications, help: 'empty_unlimited'.tr),
        OfferTextField('minimum_order_value_eur'.tr, _minSpend, help: 'empty_none'.tr),
        if (_o.benefit == 'percent')
          OfferTextField('maximum_discount_eur'.tr, _maxDiscount, help: 'required_for_a_whole_cart_percentage'.tr),
        if (isCode) ...[
          OfferTextField('total_uses'.tr, _totalUses, help: 'empty_unlimited'.tr),
          OfferTextField('uses_per_customer'.tr, _perCustomer, help: 'if_set_guests_cannot_use_this'.tr),
        ],
        _dateTimeField('starts'.tr, _o.startsAt, (v) => _o.startsAt = v),
        _dateTimeField('ends'.tr, _o.endsAt, (v) => _o.endsAt = v),
        OfferTextField('priority'.tr, _priority, help: '1000_to_1000_higher_wins_between'.tr),
        OfferField(
          'order_types'.tr,
          help: 'none_ticked_all_order_types'.tr,
          child: Wrap(
            spacing: 8,
            children: [
              for (final type in const {
                'delivery': 'delivery',
                'collection': 'vc_collection',
                'dine_in': 'vc_dine_in',
              }.entries)
                FilterChip(
                  label: Text(type.value.tr, style: const TextStyle(fontSize: 12)),
                  backgroundColor: Colors.white,
                  selectedColor: offerOrange.withValues(alpha: 0.15),
                  selected: _o.orderTypes?.contains(type.key) ?? false,
                  onSelected: (on) => setState(() {
                    final types = {...?_o.orderTypes};
                    on ? types.add(type.key) : types.remove(type.key);
                    _o.orderTypes = types.isEmpty ? null : types.toList();
                  }),
                ),
            ],
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          activeTrackColor: offerOrange,
          title: Text('can_be_combined_with_codes_and'.tr,
              style: TextStyle(fontSize: 12)),
          value: _o.combinable,
          onChanged: (v) => setState(() => _o.combinable = v),
        ),
        if (_o.appliesTo == 'item') ..._targetsSection(),
        ..._schedulesSection(),
        ..._datesSection(),
      ],
    );
  }

  // ---------------- pickers ----------------

  Future<DateTime?> _pickDate(DateTime? current) => showDatePicker(
        context: context,
        initialDate: current ?? DateTime.now(),
        firstDate: DateTime(2020),
        lastDate: DateTime(2100),
      );

  Future<TimeOfDay?> _pickTime(String? current) {
    final parts = (current ?? '12:00').split(':').map(int.parse).toList();
    return showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: parts[0] % 24, minute: parts[1]),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
  }

  Widget _timeButton(String? value, String empty, bool isEnd, ValueChanged<String> onPicked) =>
      OfferButton(value ?? empty, icon: Icons.schedule, onTap: () async {
        final t = await _pickTime(value);
        if (t == null || !mounted) return;
        var text = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
        if (isEnd && text == '00:00') text = '24:00';
        setState(() => onPicked(text));
      });

  Widget _dateTimeField(String label, DateTime? value, ValueChanged<DateTime?> set) => OfferField(
        label,
        help: 'restaurant_time_optional'.tr,
        child: Row(
          children: [
            Expanded(
              child: OfferButton(
                value == null ? 'not_set'.tr : DateFormat('dd.MM.yyyy HH:mm').format(value),
                icon: Icons.calendar_today_outlined,
                onTap: () async {
                  final date = await _pickDate(value);
                  if (date == null || !mounted) return;
                  final time = await _pickTime(
                      value == null ? '00:00' : DateFormat('HH:mm').format(value));
                  if (time == null || !mounted) return;
                  setState(() => set(
                      DateTime(date.year, date.month, date.day, time.hour, time.minute)));
                },
              ),
            ),
            if (value != null)
              IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => setState(() => set(null))),
          ],
        ),
      );

  // ---------------- list sections ----------------

  List<Widget> _section(String title, String help, VoidCallback onAdd, List<Widget> rows) => [
        const Divider(),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: offerLabelStyle),
                  Text(help, style: offerHintStyle),
                ],
              ),
            ),
            const SizedBox(width: 8),
            OfferButton('vc_add'.tr, icon: Icons.add, onTap: onAdd),
          ],
        ),
        const SizedBox(height: 8),
        ...rows,
      ];

  Widget _removableRow(VoidCallback onRemove, Widget child) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.only(left: 10, top: 6, bottom: 6),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.grey.shade200),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Expanded(child: child),
            IconButton(
              icon: const Icon(Icons.delete_outline, color: offerRed, size: 20),
              onPressed: () => setState(onRemove),
            ),
          ],
        ),
      );

  List<Widget> _targetsSection() => _section(
        'which_items'.tr,
        'no_included_target_every_item_on'.tr,
        _addTarget,
        [
          for (final t in _o.targets)
            _removableRow(() => _o.targets.remove(t),
                Text(widget.menu.describe(t), style: const TextStyle(fontSize: 12))),
        ],
      );

  Future<void> _addTarget() async {
    var type = 'category';
    int? id;
    var exclude = false;
    var role = 'buy';

    final target = await showDialog<OfferTarget>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) {
          final options = widget.menu.options(type);
          return AlertDialog(
            backgroundColor: Colors.white,
            title: Text('vc_add_item'.tr, style: offerTitleStyle),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OfferDropdown<String>(
                    value: type,
                    options: {
                      'category': 'category'.tr,
                      'product': 'product'.tr,
                      'variant': 'vc_variant'.tr,
                    },
                    onChanged: (v) => setDialog(() {
                      type = v;
                      id = null;
                    }),
                  ),
                  const SizedBox(height: 10),
                  OfferDropdown<int?>(
                    key: ValueKey('items-$type'),
                    value: id,
                    options: {null: options.isEmpty ? 'Nothing found' : 'vc_select'.tr, ...options},
                    onChanged: (v) => setDialog(() => id = v),
                  ),
                  if (_o.benefit == 'buy_x_get_y') ...[
                    const SizedBox(height: 10),
                    OfferDropdown<String>(
                      value: role,
                      options: {'buy': 'customer_buys'.tr, 'get': 'customer_gets'.tr},
                      onChanged: (v) => setDialog(() => role = v),
                    ),
                  ],
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    activeColor: offerOrange,
                    title: Text('exclude_from_the_offer'.tr, style: TextStyle(fontSize: 12)),
                    value: exclude,
                    onChanged: (v) => setDialog(() => exclude = v!),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: Text('vc_cancel'.tr)),
              TextButton(
                onPressed: id == null
                    ? null
                    : () => Navigator.pop(context,
                        OfferTarget(type: type, id: id!, exclude: exclude, role: role)),
                child: Text('vc_add'.tr),
              ),
            ],
          );
        },
      ),
    );
    if (target != null && mounted) setState(() => _o.targets.add(target));
  }

  List<Widget> _schedulesSection() => _section(
        'weekly_times'.tr,
        'restaurant_time_europe_berlin_an_end'.tr,
        () => setState(() => _o.schedules.add(OfferSchedule())),
        [
          for (final s in _o.schedules)
            _removableRow(
              () => _o.schedules.remove(s),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OfferDropdown<int>(
                    key: ObjectKey(s),
                    value: s.day,
                    options: {for (var i = 0; i < _days.length; i++) i: _days[i].tr},
                    onChanged: (v) => setState(() => s.day = v),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      _timeButton(s.start, 'start'.tr, false, (v) => s.start = v),
                      _timeButton(s.end, 'end'.tr, true, (v) => s.end = v),
                    ],
                  ),
                ],
              ),
            ),
        ],
      );

  List<Widget> _datesSection() => _section(
        'special_dates'.tr,
        'not_on_blocks_a_day_only'.tr,
        () async {
          final date = await _pickDate(null);
          if (date == null || !mounted) return;
          setState(() => _o.dates.add(OfferDate(date: DateFormat('yyyy-MM-dd').format(date))));
        },
        [
          for (final d in _o.dates)
            _removableRow(
              () => _o.dates.remove(d),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(d.date, style: offerLabelStyle),
                  const SizedBox(height: 4),
                  OfferDropdown<String>(
                    key: ObjectKey(d),
                    value: d.mode,
                    options: {'exclude': 'not_on'.tr, 'include': 'only_on'.tr},
                    onChanged: (v) => setState(() => d.mode = v),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      _timeButton(d.start, 'from'.tr, false, (v) => d.start = v),
                      _timeButton(d.end, 'to'.tr, true, (v) => d.end = v),
                      if (d.start != null || d.end != null)
                        TextButton(
                          onPressed: () => setState(() => d.start = d.end = null),
                          child: Text('whole_day'.tr),
                        ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      );
}
