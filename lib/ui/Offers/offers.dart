import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../api/repository/api_repository.dart';
import '../../constants/constant.dart';
import '../../customView/CustomAppBar.dart';
import '../../customView/CustomDrawer.dart';
import '../../models/get_product_category_list_response_model.dart';
import '../../models/get_store_products_response_model.dart';
import '../../models/offers_model.dart';
import 'offer_codes.dart';
import 'offer_form.dart';
import 'offers_widgets.dart';

class Offers extends StatefulWidget {
  const Offers({super.key});

  @override
  State<Offers> createState() => _OffersState();
}

class _OffersState extends State<Offers> {
  final _api = CallService();

  String _storeId = '';
  bool _isAdmin = false;
  bool _readOnly = false; // multi-store owner (role 5)

  bool _loading = true;
  bool _busy = false;
  String? _error;
  OfferStoreStatus? _status;
  List<Offer> _offers = [];
  final OfferMenu _menu = OfferMenu();

  bool _archived = false;
  String _trigger = ''; // '' = all

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final prefs = await SharedPreferences.getInstance();
    _storeId = prefs.getString(valueShared_STORE_KEY) ?? '';
    final role = prefs.getInt(valueShared_ROLE_ID);
    _isAdmin = role == 1;
    _readOnly = role == 5;
    await _load();
    await _loadMenu();
  }

  /// Names for "Applies on" and the item picker. The list works without them.
  Future<void> _loadMenu() async {
    try {
      final results = await Future.wait([
        _api.getProductCategory(_storeId),
        _api.getProducts(_storeId),
      ]);
      _menu.categories = results[0] as List<GetProductCategoryList>;
      _menu.products = results[1] as List<GetStoreProducts>;
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('Offers menu load failed: $e');
    }
  }

  int _request = 0; // drops answers of an older tab / filter

  Future<void> _load() async {
    if (!mounted) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final status = await _api.getOfferStatus(_storeId);
      final offers = !status.vouchersEnabled
          ? <Offer>[]
          : await _api.getOffers(_storeId,
              status: _archived ? 'archived' : null, trigger: _trigger.isEmpty ? null : _trigger);
      if (!mounted || request != _request) return;
      _status = status;
      _offers = offers;
    } catch (e) {
      if (!mounted || request != _request) return;
      _error = e.toString();
    }
    setState(() => _loading = false);
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      offerError(e);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
  }

  Future<void> _toggleSystem(bool enabled) async {
    final title = enabled ? 'Switch on' : 'Switch off';
    final message = enabled
        ? 'Use the new offer system for this store? Old coupon codes will stop working.'
        : 'Go back to the old coupon system for this store?';
    if (!await offerConfirm(context, title, message)) return;
    await _run(() => _api.setOfferStatus(_storeId, enabled));
  }

  Future<void> _changeState(Offer offer, String action) async {
    if (action == 'archive' &&
        !await offerConfirm(context, 'Archive',
            'Archive "${offer.name}"? Its codes stop working. This cannot be undone.')) {
      return;
    }
    await _run(() => _api.changeOfferState(_storeId, offer.id!, action));
  }

  Future<void> _openForm([Offer? offer]) async {
    Offer? full;
    if (offer != null) {
      setState(() => _busy = true);
      try {
        full = await _api.getOffer(_storeId, offer.id!); // fresh data + code count
      } catch (e) {
        offerError(e);
      }
      if (!mounted) return;
      setState(() => _busy = false);
      if (full == null) return;
    }
    final saved = await showOfferSheet<bool>(
        context, OfferForm(storeId: _storeId, offer: full, menu: _menu));
    if (saved == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F7F6),
      drawer: CustomDrawer(onSelectTab: (_) {}),
      appBar: const CustomAppBar(),
      body: Stack(
        children: [
          RefreshIndicator(
            color: offerOrange,
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(12),
              children: [
                const Text('Offers & codes', style: offerTitleStyle),
                const SizedBox(height: 10),
                if (_status != null) _statusCard(_status!),
                if (_status?.vouchersEnabled == true) ..._filterBar(),
                if (_loading)
                  const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator(color: offerOrange)))
                else if (_error != null)
                  _message(_error!, retry: true)
                else if (_status?.vouchersEnabled != true)
                  _message('The new offer system is not switched on for this store.')
                else if (_offers.isEmpty)
                  _message(_archived ? 'No archived offers.' : 'No offers yet.')
                else
                  for (final offer in _offers) _offerCard(offer),
              ],
            ),
          ),
          if (_busy)
            const ColoredBox(
              color: Colors.black26,
              child: Center(child: CircularProgressIndicator(color: offerOrange)),
            ),
        ],
      ),
    );
  }

  Widget _message(String text, {bool retry = false}) => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            Text(text, textAlign: TextAlign.center, style: offerHintStyle.copyWith(fontSize: 13)),
            if (retry) ...[const SizedBox(height: 12), OfferButton('Try again', onTap: _load)],
          ],
        ),
      );

  Widget _card(Widget child) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: child,
      );

  Widget _statusCard(OfferStoreStatus status) => _card(Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('New offer system for this store', style: offerLabelStyle),
                Text(
                  status.lastError ??
                      (!status.serviceConfigured
                          ? 'Voucher server is not configured.'
                          : status.synced
                              ? 'In sync with the voucher server.'
                              : 'Syncing with the voucher server…'),
                  style: offerHintStyle,
                ),
              ],
            ),
          ),
          Switch(
            value: status.vouchersEnabled,
            activeTrackColor: offerOrange,
            onChanged: _isAdmin ? _toggleSystem : null,
          ),
        ],
      ));

  List<Widget> _filterBar() => [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Active & paused')),
            ButtonSegment(value: true, label: Text('Archived')),
          ],
          selected: {_archived},
          onSelectionChanged: (s) {
            _archived = s.first;
            _load();
          },
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OfferDropdown<String>(
                value: _trigger,
                options: const {'': 'All offers', 'auto': 'Automatic deals', 'code': 'Code offers'},
                onChanged: (v) {
                  _trigger = v;
                  _load();
                },
              ),
            ),
            if (!_readOnly) ...[
              const SizedBox(width: 8),
              OfferButton('New offer',
                  icon: Icons.add, color: offerOrange, onTap: () => _openForm()),
            ],
          ],
        ),
        const SizedBox(height: 10),
      ];

  Widget _offerCard(Offer offer) {
    final statusColor = switch (offer.status) {
      'active' => const Color(0xFF15803D),
      'paused' => const Color(0xFFB45309),
      _ => Colors.grey,
    };
    final date = DateFormat('dd.MM.yy');
    final campaign = offer.startsAt == null && offer.endsAt == null
        ? 'No limit'
        : '${offer.startsAt == null ? '…' : date.format(offer.startsAt!)} – '
            '${offer.endsAt == null ? '…' : date.format(offer.endsAt!)}';
    final appliesOn = switch (offer.appliesTo) {
      'cart' => 'Whole cart',
      'delivery' => 'Delivery fee',
      _ => offer.targets.isEmpty
          ? 'All menu items'
          : offer.targets.map(_menu.describe).join(', '),
    };

    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 90, child: Text(label, style: offerHintStyle)),
              Expanded(child: Text(value, style: const TextStyle(fontSize: 12))),
            ],
          ),
        );

    return _card(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(offer.name, style: offerLabelStyle.copyWith(fontSize: 14)),
                  if (offer.label?.isNotEmpty == true) OfferChip(offer.label!),
                ],
              ),
            ),
            const SizedBox(width: 8),
            OfferChip(offer.status.capitalizeFirstLetter(), color: statusColor),
          ],
        ),
        const SizedBox(height: 4),
        row('Offer', offer.summary),
        row('Applies on', appliesOn),
        row('Type', offer.trigger == 'code' ? 'Code' : 'Automatic'),
        row('Min order',
            offer.minSpendMinor == 0 ? '—' : '€${(offer.minSpendMinor / 100).toStringAsFixed(2)}'),
        row('Campaign', campaign),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          children: [
            if (offer.trigger == 'code')
              OfferButton('Codes',
                  icon: Icons.confirmation_number_outlined,
                  onTap: () => showOfferSheet(context,
                      OfferCodes(storeId: _storeId, offer: offer, readOnly: _readOnly))),
            if (!_readOnly && offer.status != 'archived') ...[
              OfferButton('Edit', icon: Icons.edit_outlined, onTap: () => _openForm(offer)),
              offer.status == 'paused'
                  ? OfferButton('Resume',
                      icon: Icons.play_arrow_outlined,
                      onTap: () => _changeState(offer, 'resume'))
                  : OfferButton('Pause',
                      icon: Icons.pause, onTap: () => _changeState(offer, 'pause')),
              OfferButton('Archive',
                  icon: Icons.archive_outlined,
                  color: offerRed,
                  onTap: () => _changeState(offer, 'archive')),
            ],
          ],
        ),
      ],
    ));
  }
}

extension on String {
  String capitalizeFirstLetter() => isEmpty ? this : this[0].toUpperCase() + substring(1);
}
