import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart' hide FormData, MultipartFile;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../api/repository/api_repository.dart';
import '../../constants/constant.dart';
import '../../customView/CustomAppBar.dart';
import '../../customView/CustomDrawer.dart';
import '../../models/goodshine_model.dart';
import '../Offers/offers_widgets.dart';
import 'goodshine_deals.dart';
import 'goodshine_detail.dart';
import 'goodshine_pdf.dart';
import 'goodshine_scan.dart';
import 'goodshine_sell.dart';

const _pageSize = 100;

Color gutscheinColor(String status) => switch (status) {
      'active' || 'issued' => const Color(0xFF15803D),
      'pending' || 'paid' => const Color(0xFFB45309),
      'voided' || 'failed' => offerRed,
      _ => Colors.grey,
    };

class Goodshine extends StatefulWidget {
  const Goodshine({super.key});

  @override
  State<Goodshine> createState() => _GoodshineState();
}

class _GoodshineState extends State<Goodshine> {
  final _api = CallService();
  final _search = TextEditingController();

  String _storeId = '';
  bool _readOnly = false; // multi-store owner (role 5)
  GiftCardSellStatus? _sellStatus; // Gutschein switch + voucher switch
  bool get _canSell => _sellStatus?.selling == true;

  int _tab = 0; // 0 gutscheine, 1 sales, 2 deals
  bool get _showSales => _tab == 1;
  List<GiftDeal> _deals = [];
  String _status = ''; // '' = all
  bool _loading = true;
  bool _busy = false;
  bool _hasMore = false;
  String? _error;
  GiftCardTotals? _totals;
  List<GiftCard> _cards = [];
  List<GiftCardSale> _sales = [];
  GiftCard? _found; // search by code
  int _request = 0; // drops answers of an older tab / filter

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final prefs = await SharedPreferences.getInstance();
    _storeId = prefs.getString(valueShared_STORE_KEY) ?? '';
    _readOnly = prefs.getInt(valueShared_ROLE_ID) == 5;
    unawaited(_loadSwitch());
    await _load();
  }

  /// Sold Gutscheine stay visible when the switch is off, so only selling depends on it.
  Future<void> _loadSwitch() async {
    try {
      final status = await _api.getGiftCardStatus(_storeId);
      if (mounted) setState(() => _sellStatus = status);
    } catch (e) {
      debugPrint('Gutschein status failed: $e');
    }
  }

  Future<void> _toggleSelling(bool on) async {
    await _run(() async {
      final status = await _api.setGiftCardStatus(_storeId, on);
      if (mounted) setState(() => _sellStatus = status);
    });
  }

  /// "Gutscheine verkaufen" switch, with a note when the voucher switch is still off.
  Widget _sellSwitchCard(GiftCardSellStatus status) => _card(Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('sell_gutscheine_switch'.tr, style: offerLabelStyle),
                if (status.enabled && !status.vouchersOn)
                  Text('enable_vouchers_first'.tr, style: offerHintStyle.copyWith(color: offerRed)),
              ],
            ),
          ),
          Switch(
            value: status.enabled,
            activeTrackColor: offerOrange,
            onChanged: _readOnly || _busy ? null : _toggleSelling,
          ),
        ],
      ));

  Future<void> _load({bool more = false}) async {
    if (!mounted) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      if (!more) _found = null;
    });
    final status = _status.isEmpty ? null : _status;
    try {
      if (_tab == 2) {
        final deals = await _api.getGiftDeals(_storeId);
        if (!mounted || request != _request) return;
        _deals = deals;
        _hasMore = false;
      } else if (_showSales) {
        final sales = await _api.getGiftCardSales(_storeId,
            status: status, offset: more ? _sales.length : 0);
        if (!mounted || request != _request) return;
        _sales = [if (more) ..._sales, ...sales];
        _hasMore = sales.length == _pageSize;
      } else {
        final page = await _api.getGiftCards(_storeId,
            status: status, offset: more ? _cards.length : 0);
        if (!mounted || request != _request) return;
        _totals = page.totals;
        _cards = [if (more) ..._cards, ...page.cards];
        _hasMore = page.cards.length == _pageSize;
      }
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
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _lookup() async {
    final code = _search.text.trim();
    if (code.isEmpty) return _load();
    FocusScope.of(context).unfocus();
    await _run(() async {
      final card = await _api.lookupGiftCard(_storeId, code);
      if (mounted) setState(() => _found = card);
    });
  }

  /// Scan the QR, find the card and go straight to its detail.
  Future<void> _scan() async {
    final code = await Navigator.push<String>(
        context, MaterialPageRoute(builder: (_) => const GoodshineScan()));
    if (code == null || !mounted) return;
    _search.text = code;
    await _run(() async {
      final card = await _api.lookupGiftCard(_storeId, code);
      if (!mounted) return;
      await _open(card);
    });
  }

  Future<void> _sell() async {
    await showOfferSheet(context, GoodshineSell(storeId: _storeId));
    // Reload even after an error: the sale may still have reached the server.
    await _load();
  }

  Future<void> _editDeal([GiftDeal? deal]) async {
    await showOfferSheet(context, GoodshineDealForm(storeId: _storeId, deal: deal));
    await _load();
  }

  Future<void> _stopDeal(GiftDeal deal) async {
    if (!await offerConfirm(context, 'stop_deal'.tr, 'stop_deal_confirm'.tr)) return;
    await _run(() => _api.updateGiftDeal(_storeId, deal.dealId, dealBody(deal, isActive: false)));
    await _load();
  }

  Future<void> _open(GiftCard card) async {
    await showOfferSheet(
        context, GoodshineDetail(storeId: _storeId, cardId: card.id, readOnly: _readOnly));
    await _load();
  }

  Future<void> _resend(GiftCardSale sale) async {
    final controller = TextEditingController(text: sale.buyerEmail ?? '');
    final email = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text('email_again'.tr, style: offerTitleStyle),
        content: TextField(
            controller: controller, decoration: offerDecoration(hint: 'empty_same_address'.tr)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text('vc_cancel'.tr)),
          TextButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: Text('send'.tr)),
        ],
      ),
    );
    if (email == null) return;
    await _run(() async {
      await _api.resendGiftCard(_storeId, sale.saleId, email: email);
      Get.snackbar('gutschein'.tr, 'email_sent'.tr, snackPosition: SnackPosition.BOTTOM);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F7F6),
      drawer: CustomDrawer(onSelectTab: (_) {}),
      appBar: CustomAppBar(onScan: _scan),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _readOnly || (_tab != 2 && !_canSell) || MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : FloatingActionButton.extended(
              backgroundColor: offerOrange,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: Text(_tab == 2 ? 'add_deal'.tr : 'sell_gutschein'.tr),
              onPressed: _tab == 2 ? _editDeal : _sell,
            ),
      body: Stack(
        children: [
          RefreshIndicator(
            color: offerOrange,
            onRefresh: () async {
              unawaited(_loadSwitch());
              await _load();
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
              children: [
                Row(
                  children: [
                    Expanded(child: Text('gutschein'.tr, style: offerTitleStyle)),
                  ],
                ),
                const SizedBox(height: 10),
                if (_sellStatus != null) _sellSwitchCard(_sellStatus!),
                if (_totals != null) _totalsRow(_totals!),
                ..._filters(),
                ..._content(),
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

  Widget _totalsRow(GiftCardTotals totals) {
    Widget box(String label, int minor) => Expanded(
          child: _card(Column(
            children: [
              Text(label,
                  style: offerHintStyle,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              FittedBox(child: Text(euro(minor), style: offerTitleStyle)),
            ],
          )),
        );
    return Row(
      children: [
        box('sold_value'.tr, totals.soldMinor),
        const SizedBox(width: 8),
        box('paid_total'.tr, totals.paidMinor),
        const SizedBox(width: 8),
        box('open_balance'.tr, totals.openBalanceMinor),
        const SizedBox(width: 8),
        box('redeemed'.tr, totals.redeemedMinor),
      ],
    );
  }

  List<Widget> _filters() => [
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: 0, label: Text('gutscheine'.tr)),
            ButtonSegment(value: 1, label: Text('vc_sales'.tr)),
            ButtonSegment(value: 2, label: Text('deals'.tr)),
          ],
          selected: {_tab},
          onSelectionChanged: (s) {
            _tab = s.first;
            _status = '';
            _load();
          },
        ),
        const SizedBox(height: 10),
        if (_tab != 2)
        OfferDropdown<String>(
          key: ValueKey('status-$_tab-$_status'),
          value: _status,
          options: _showSales
              ? {
                  '': 'all_sales'.tr,
                  'pending': 'pending'.tr,
                  'paid': 'paid'.tr,
                  'issued': 'issued'.tr,
                  'failed': 'vc_failed'.tr,
                  'abandoned': 'abandoned'.tr,
                }
              : {
                  '': 'all_gutscheine'.tr,
                  'active': 'active'.tr,
                  'empty': 'vc_empty'.tr,
                  'expired': 'expired'.tr,
                  'voided': 'voided'.tr,
                },
          onChanged: (v) {
            _status = v;
            _load();
          },
        ),
        if (_tab == 0) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _lookup(),
            style: const TextStyle(fontSize: 13),
            decoration: offerDecoration(hint: 'search_by_code_gs'.tr).copyWith(
                suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _lookup)),
          ),
        ],
        const SizedBox(height: 10),
      ];

  List<Widget> _content() {
    Widget message(String text) => Padding(
          padding: const EdgeInsets.all(32),
          child: Text(text, textAlign: TextAlign.center, style: offerHintStyle),
        );

    if (_found != null) {
      return [
        _giftCard(_found!),
        Center(
          child: OfferButton('show_all'.tr, onTap: () {
            _search.clear();
            _load();
          }),
        ),
      ];
    }
    if (_error != null) {
      return [message(_error!), Center(child: OfferButton('try_again'.tr, onTap: _load))];
    }
    final count = _tab == 2 ? _deals.length : _showSales ? _sales.length : _cards.length;
    return [
      if (_tab == 2)
        for (final d in _deals)
          GoodshineDealCard(
              deal: d,
              readOnly: _readOnly,
              onEdit: () => _editDeal(d),
              onStop: () => _stopDeal(d))
      else if (_showSales)
        for (final s in _sales) _saleCard(s)
      else
        for (final c in _cards) _giftCard(c),
      if (_loading)
        const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator(color: offerOrange)))
      else if (count == 0)
        message(_tab == 2 ? 'no_deals_yet'.tr : _showSales ? 'no_sales_yet'.tr : 'no_gutscheine_yet'.tr)
      else if (_hasMore)
        Center(child: OfferButton('load_more'.tr, onTap: () => _load(more: true))),
    ];
  }

  Widget _card(Widget child, {VoidCallback? onTap}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colors.grey.shade200),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(padding: const EdgeInsets.all(12), child: child),
          ),
        ),
      );

  Widget _giftCard(GiftCard card) => _card(
        onTap: () => _open(card),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(card.code, style: offerLabelStyle.copyWith(fontSize: 14))),
                OfferChip('vstatus_${card.status}'.tr, color: gutscheinColor(card.status)),
              ],
            ),
            const SizedBox(height: 6),
            Text('balance_balance_of_total'.trParams({'balance': euro(card.balanceMinor), 'total': euro(card.initialMinor)}),
                style: const TextStyle(fontSize: 13)),
            Text(
              [
                card.source == 'online' ? 'online'.tr : 'in_restaurant'.tr,
                if (card.recipientName?.isNotEmpty == true) card.recipientName!,
                if (card.expiresAt != null)
                  'valid_until_date'.trParams({'date': DateFormat('dd.MM.yyyy').format(card.expiresAt!)}),
              ].join(' · '),
              style: offerHintStyle,
            ),
          ],
        ),
      );

  Widget _saleCard(GiftCardSale sale) => _card(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                  child: Text(
                      '${'sale_id'.trParams({'id': '${sale.saleId}'})} · ${signedEuro(sale.amount)}'
                      '${sale.price != sale.amount ? ' (${'paid_price'.trParams({'price': signedEuro(sale.price)})})' : ''}',
                      style: offerLabelStyle.copyWith(fontSize: 14))),
              OfferChip('vstatus_${sale.status}'.tr, color: gutscheinColor(sale.status)),
            ],
          ),
          const SizedBox(height: 4),
          if (sale.code != null) Text(sale.code!, style: const TextStyle(fontSize: 13)),
          Text(
            [
              sale.source == 'online' ? 'online'.tr : 'in_restaurant'.tr,
              'vmethod_${sale.paymentMethod}'.tr,
              if (sale.createdAt != null) DateFormat('dd.MM.yyyy HH:mm').format(sale.createdAt!),
              if (sale.buyerName?.isNotEmpty == true) sale.buyerName!,
              if (sale.buyerEmail?.isNotEmpty == true) sale.buyerEmail!,
            ].join(' · '),
            style: offerHintStyle,
          ),
          if (sale.lastError != null)
            Text(sale.lastError!, style: offerHintStyle.copyWith(color: offerRed)),
          if (sale.status == 'issued') ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OfferButton('PDF',
                    icon: Icons.picture_as_pdf_outlined,
                    onTap: () => _run(() => openGutscheinPdf(_storeId, sale.saleId, sale.code))),
                if (!_readOnly)
                  OfferButton('email_again'.tr, icon: Icons.mail_outline, onTap: () => _resend(sale)),
              ],
            ),
          ],
        ],
      ));
}
