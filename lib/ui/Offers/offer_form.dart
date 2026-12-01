import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../api/repository/api_repository.dart';
import '../../models/get_product_category_list_response_model.dart';
import '../../models/get_store_products_response_model.dart';
import '../../models/offers_model.dart';
import 'offers_widgets.dart';

const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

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
    final type = t.type[0].toUpperCase() + t.type.substring(1);
    return '${t.exclude ? 'Not ' : t.role == 'get' ? 'Get ' : ''}'
        '$type: ${options(t.type)[t.id] ?? '#${t.id}'}';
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
      ('Discount value', _value, toMinor),
      ('Minimum order value', _minSpend, toMinor),
      if (_o.benefit == 'percent') ('Maximum discount', _maxDiscount, toMinor),
      if (isCode) ('Total uses', _totalUses, int.tryParse),
      if (isCode) ('Uses per customer', _perCustomer, int.tryParse),
      ('Priority', _priority, int.tryParse),
      if (isBxgy) ('Max times per order', _maxApplications, int.tryParse),
    ]) {
      if (controller.text.trim().isNotEmpty && parse(controller.text.trim()) == null) {
        return '$label is not a valid number';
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

    if (_o.name.isEmpty) return 'Name is required';
    if (_o.benefit != 'free_delivery' && _o.value <= 0) return 'Enter the discount value';
    if ((_o.benefit == 'percent' || isBxgy) && _o.value > 10000) return 'Percent cannot be above 100';
    if (_o.benefit == 'percent' && _o.appliesTo == 'cart' && _o.maxDiscountMinor == null) {
      return 'A cart percentage needs a maximum discount';
    }
    if (isBxgy && (_o.buyQty == null || _o.getQty == null)) return 'Enter buy and get quantity';
    if (_o.benefit == 'fixed_price' && !targets.any((t) => !t.exclude)) {
      return 'A fixed price needs at least one item';
    }
    if (_o.priority < -1000 || _o.priority > 1000) return 'Priority must be -1000 to 1000';
    if (_o.startsAt != null && _o.endsAt != null && !_o.startsAt!.isBefore(_o.endsAt!)) {
      return 'Start must be before end';
    }
    if (_o.schedules.any((s) => s.start == s.end)) return 'Weekly time: start and end are equal';
    if (_o.dates.map((d) => d.date).toSet().length != _o.dates.length) {
      return 'Each special date can only be used once';
    }
    if (_o.dates.any((d) => (d.start == null) != (d.end == null))) {
      return 'Special date: set both times or neither';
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
      'percent' => 'Percent off *',
      'fixed_off' => 'Amount off (€) *',
      'fixed_price' => 'New price (€) *',
      _ => 'Discount on "get" items (%) *',
    };

    return OfferSheet(
      title: _isEdit ? 'Edit offer' : 'New offer',
      actions: [
        OfferButton('Cancel', onTap: () => Navigator.pop(context)),
        const SizedBox(width: 8),
        OfferButton(
          _saving ? 'Saving…' : (_isEdit ? 'Save changes' : 'Create offer'),
          color: offerOrange,
          onTap: _saving ? null : _save,
        ),
      ],
      children: [
        OfferTextField('Name *', _name,
            hint: 'Pizza Happy Hour',
            help: 'Shown on receipts and in the cart.',
            maxLength: 120),
        OfferTextField('Badge label', _label,
            hint: '-20%', help: 'Short text on the menu.', maxLength: 40),
        OfferTextField('Description', _description,
            hint: 'Buy any 2 pizzas, the cheapest third one is free. Mon–Thu only.',
            help: 'Shown to customers with the offer. Optional.',
            maxLines: 3,
            maxLength: 500),
        OfferField(
          'How it applies',
          help: _triggerLocked ? 'Cannot change: this offer already has codes.' : null,
          child: OfferDropdown<String>(
            value: _o.trigger,
            options: const {'auto': 'Automatically', 'code': 'Only with a code'},
            onChanged: _triggerLocked ? null : (v) => setState(() => _o.trigger = v),
          ),
        ),
        OfferField(
          'Benefit',
          child: OfferDropdown<String>(
            value: _o.benefit,
            options: const {
              'percent': 'Percentage off',
              'fixed_off': 'Amount off',
              'fixed_price': 'Fixed price',
              'free_delivery': 'Free delivery',
              'buy_x_get_y': 'Buy X get Y',
            },
            onChanged: _setBenefit,
          ),
        ),
        OfferField(
          'Applies to',
          child: OfferDropdown<String>(
            value: _o.appliesTo,
            options: {
              for (final a in _allowedAppliesTo)
                a: const {'item': 'Menu items', 'cart': 'Whole cart', 'delivery': 'Delivery fee'}[a]!
            },
            onChanged: (v) => setState(() => _o.appliesTo = v),
          ),
        ),
        if (isBxgy) ...[
          OfferTextField('Buy quantity *', _buyQty),
          OfferTextField('Get quantity *', _getQty),
        ],
        if (_o.benefit != 'free_delivery') OfferTextField(valueLabel, _value),
        if (isBxgy)
          OfferTextField('Max times per order', _maxApplications, help: 'Empty = unlimited.'),
        OfferTextField('Minimum order value (€)', _minSpend, help: 'Empty = none.'),
        if (_o.benefit == 'percent')
          OfferTextField('Maximum discount (€)', _maxDiscount, help: 'Required for a whole-cart percentage.'),
        if (isCode) ...[
          OfferTextField('Total uses', _totalUses, help: 'Empty = unlimited.'),
          OfferTextField('Uses per customer', _perCustomer, help: 'If set, guests cannot use this offer.'),
        ],
        _dateTimeField('Starts', _o.startsAt, (v) => _o.startsAt = v),
        _dateTimeField('Ends', _o.endsAt, (v) => _o.endsAt = v),
        OfferTextField('Priority', _priority, help: '-1000 to 1000. Higher wins between equal offers.'),
        OfferField(
          'Order types',
          help: 'None ticked = all order types.',
          child: Wrap(
            spacing: 8,
            children: [
              for (final type in const {
                'delivery': 'Delivery',
                'collection': 'Collection',
                'dine_in': 'Dine-in',
              }.entries)
                FilterChip(
                  label: Text(type.value, style: const TextStyle(fontSize: 12)),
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
          title: const Text('Can be combined with codes and other deals',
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
        help: 'Restaurant time. Optional.',
        child: Row(
          children: [
            Expanded(
              child: OfferButton(
                value == null ? 'Not set' : DateFormat('dd.MM.yyyy HH:mm').format(value),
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
            OfferButton('Add', icon: Icons.add, onTap: onAdd),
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
        'Which items',
        'No included target = every item on the menu. Exclusions always win.',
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
            title: const Text('Add item', style: offerTitleStyle),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OfferDropdown<String>(
                    value: type,
                    options: const {
                      'category': 'Category',
                      'product': 'Product',
                      'variant': 'Variant',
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
                    options: {null: options.isEmpty ? 'Nothing found' : 'Select…', ...options},
                    onChanged: (v) => setDialog(() => id = v),
                  ),
                  if (_o.benefit == 'buy_x_get_y') ...[
                    const SizedBox(height: 10),
                    OfferDropdown<String>(
                      value: role,
                      options: const {'buy': 'Customer buys', 'get': 'Customer gets'},
                      onChanged: (v) => setDialog(() => role = v),
                    ),
                  ],
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    activeColor: offerOrange,
                    title: const Text('Exclude from the offer', style: TextStyle(fontSize: 12)),
                    value: exclude,
                    onChanged: (v) => setDialog(() => exclude = v!),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              TextButton(
                onPressed: id == null
                    ? null
                    : () => Navigator.pop(context,
                        OfferTarget(type: type, id: id!, exclude: exclude, role: role)),
                child: const Text('Add'),
              ),
            ],
          );
        },
      ),
    );
    if (target != null && mounted) setState(() => _o.targets.add(target));
  }

  List<Widget> _schedulesSection() => _section(
        'Weekly times',
        'Restaurant time (Europe/Berlin). An end before the start runs past midnight. None = any time.',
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
                    options: {for (var i = 0; i < _days.length; i++) i: _days[i]},
                    onChanged: (v) => setState(() => s.day = v),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      _timeButton(s.start, 'Start', false, (v) => s.start = v),
                      _timeButton(s.end, 'End', true, (v) => s.end = v),
                    ],
                  ),
                ],
              ),
            ),
        ],
      );

  List<Widget> _datesSection() => _section(
        'Special dates',
        '"Not on" blocks a day. "Only on" limits the offer to those days and ignores the weekly '
            'times. Leave times empty for the whole day.',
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
                    options: const {'exclude': 'Not on', 'include': 'Only on'},
                    onChanged: (v) => setState(() => d.mode = v),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      _timeButton(d.start, 'From', false, (v) => d.start = v),
                      _timeButton(d.end, 'To', true, (v) => d.end = v),
                      if (d.start != null || d.end != null)
                        TextButton(
                          onPressed: () => setState(() => d.start = d.end = null),
                          child: const Text('Whole day'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      );
}
