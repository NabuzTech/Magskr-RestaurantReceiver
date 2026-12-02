import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../api/repository/api_repository.dart';
import '../../models/offers_model.dart';
import 'offers_widgets.dart';

/// Codes of one code offer: usage, list, revoke, history.
class OfferCodes extends StatefulWidget {
  final String storeId;
  final Offer offer;
  final bool readOnly;

  const OfferCodes(
      {super.key, required this.storeId, required this.offer, required this.readOnly});

  @override
  State<OfferCodes> createState() => _OfferCodesState();
}

class _OfferCodesState extends State<OfferCodes> {
  final _api = CallService();
  final List<OfferCode> _codes = [];
  int _total = 0;
  OfferUsage? _usage;
  bool _loading = false;

  bool get _canChange => !widget.readOnly && widget.offer.status != 'archived';

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      if (reset) _usage = (await _api.getOffer(widget.storeId, widget.offer.id!)).usage;
      final page = await _api.getOfferCodes(widget.storeId, widget.offer.id!,
          offset: reset ? 0 : _codes.length);
      if (reset) _codes.clear();
      _codes.addAll(page.codes);
      _total = page.total;
    } catch (e) {
      offerError(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _create() async {
    final created = await showOfferSheet<bool>(
        context, _NewCodes(storeId: widget.storeId, offerId: widget.offer.id!));
    if (created == true && mounted) await _load(reset: true);
  }

  Future<void> _revoke(OfferCode code) async {
    if (!await offerConfirm(
        context, 'revoke'.tr, 'disable_code_code_for_good_this'.trParams({'code': code.code}))) {
      return;
    }
    try {
      await _api.revokeOfferCode(widget.storeId, code.id);
      if (mounted) await _load(reset: true);
    } catch (e) {
      offerError(e);
    }
  }

  Future<void> _history(OfferCode code) async {
    try {
      final full = await _api.getOfferCode(widget.storeId, code.id);
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: Colors.white,
          title: Text(full.code, style: offerTitleStyle),
          content: SizedBox(
            width: double.maxFinite,
            child: full.events.isEmpty
                ? Text('no_history_yet'.tr)
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final e in full.events)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('vaction_${e.action}'.tr),
                          subtitle: Text([
                            if (e.at != null) DateFormat('dd.MM.yyyy HH:mm').format(e.at!),
                            if (e.actor != null) e.actor!,
                          ].join(' · ')),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text('close'.tr)),
          ],
        ),
      );
    } catch (e) {
      offerError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final usage = _usage;
    return OfferSheet(
      title: '${'codes'.tr} — ${widget.offer.name}',
      actions: [
        if (_canChange)
          OfferButton('new_codes'.tr, icon: Icons.add, color: offerOrange, onTap: _create),
      ],
      children: [
        if (usage != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 8,
              children: [
                OfferChip('${'redeemed'.tr} ${usage.redeemed}'),
                OfferChip('${'held'.tr} ${usage.held}'),
                OfferChip('${'codes'.tr} ${usage.codes}'),
              ],
            ),
          ),
        if (!_loading && _codes.isEmpty) Text('no_codes_yet'.tr, style: offerHintStyle),
        for (final code in _codes)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            onTap: () => _history(code),
            title: Text(code.code,
                style: offerLabelStyle.copyWith(
                    fontSize: 13,
                    decoration: code.isActive ? null : TextDecoration.lineThrough)),
            subtitle: Text(
              [
                'vkind_${code.kind}'.tr,
                if (code.customerRef != null) code.customerRef!,
                '${'max'.tr} ${code.maxUses ?? '∞'}',
                if (code.expiresAt != null)
                  '${'until'.tr} ${DateFormat('dd.MM.yyyy').format(code.expiresAt!)}',
                if (!code.isActive) 'revoked'.tr,
              ].join(' · '),
              style: offerHintStyle,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'copy'.tr,
                  icon: const Icon(Icons.copy, size: 18),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: code.code));
                    Get.snackbar('copied'.tr, code.code, snackPosition: SnackPosition.BOTTOM);
                  },
                ),
                if (_canChange && code.isActive)
                  IconButton(
                    tooltip: 'revoke'.tr,
                    icon: const Icon(Icons.block, size: 18, color: offerRed),
                    onPressed: () => _revoke(code),
                  ),
              ],
            ),
          ),
        if (_loading)
          const Center(child: CircularProgressIndicator(color: offerOrange))
        else if (_codes.length < _total)
          Center(child: OfferButton('${'load_more'.tr} (${_codes.length}/$_total)', onTap: _load)),
      ],
    );
  }
}

/// The four create modes: shared, bulk, personal, import.
class _NewCodes extends StatefulWidget {
  final String storeId;
  final String offerId;

  const _NewCodes({required this.storeId, required this.offerId});

  @override
  State<_NewCodes> createState() => _NewCodesState();
}

class _NewCodesState extends State<_NewCodes> {
  String _mode = 'shared';
  final _code = TextEditingController();
  final _count = TextEditingController(text: '10');
  final _maxUses = TextEditingController();
  final _list = TextEditingController();
  DateTime? _expires;
  bool _saving = false;
  String? _lastBody;
  String _idempotencyKey = '';

  static final _codePattern = RegExp(r'^[A-Z0-9-]{3,32}$');

  @override
  void dispose() {
    for (final c in [_code, _count, _maxUses, _list]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final code = _code.text.trim().toUpperCase();
    final count = int.tryParse(_count.text.trim());
    final maxUses = int.tryParse(_maxUses.text.trim());
    final entries = _list.text.split(RegExp(r'[\s,;]+')).where((e) => e.isNotEmpty).toList();

    if (_mode == 'shared' && code.isNotEmpty && !_codePattern.hasMatch(code)) {
      return offerError('code_3_32_characters_only_a'.tr);
    }
    if (_maxUses.text.trim().isNotEmpty && (maxUses == null || maxUses < 1)) {
      return offerError('max_uses_must_be_a_whole'.tr);
    }
    if (_mode == 'bulk' && (count == null || count < 1 || count > 5000)) {
      return offerError('number_of_codes_must_be_1'.tr);
    }
    if ((_mode == 'personal' || _mode == 'import') && entries.isEmpty) {
      return offerError(_mode == 'personal' ? 'Enter customer ids' : 'enter_codes'.tr);
    }
    if (_mode == 'import' && entries.any((e) => !_codePattern.hasMatch(e.toUpperCase()))) {
      return offerError('each_code_3_32_characters_only'.tr);
    }

    final expires = _expires?.toUtc().toIso8601String();
    final body = <String, dynamic>{
      'mode': _mode,
      if (expires != null && _mode != 'import') 'expires_at': expires,
      if (_mode == 'shared') ...{
        if (code.isNotEmpty) 'code': code,
        'max_uses': maxUses,
      },
      if (_mode == 'bulk') ...{'count': count, 'max_uses_each': maxUses ?? 1},
      if (_mode == 'personal') ...{
        'customer_refs': [for (final e in entries) e.startsWith('user-') ? e : 'user-$e'],
        'max_uses_each': maxUses ?? 1,
      },
      if (_mode == 'import')
        'codes': [
          for (final e in entries)
            {'code': e.toUpperCase(), if (maxUses != null) 'max_uses': maxUses}
        ],
    };

    // Same body on retry keeps the key, so no codes are created twice.
    final encoded = jsonEncode(body);
    if (encoded != _lastBody) {
      _lastBody = encoded;
      _idempotencyKey = const Uuid().v4();
    }

    setState(() => _saving = true);
    try {
      await CallService()
          .createOfferCodes(widget.storeId, widget.offerId, body, _idempotencyKey);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      offerError(e);
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => OfferSheet(
        title: 'new_codes'.tr,
        actions: [
          OfferButton('vc_cancel'.tr, onTap: () => Navigator.pop(context)),
          const SizedBox(width: 8),
          OfferButton(_saving ? 'Saving…' : 'create'.tr,
              color: offerOrange, onTap: _saving ? null : _save),
        ],
        children: [
          OfferField(
            'mode'.tr,
            child: OfferDropdown<String>(
              value: _mode,
              options: {
                'shared': 'shared_one_public_code'.tr,
                'bulk': 'bulk_many_random_codes'.tr,
                'personal': 'personal_one_per_customer'.tr,
                'import': 'import_your_own_codes'.tr,
              },
              onChanged: (v) => setState(() {
                _mode = v;
                _list.clear();
              }),
            ),
          ),
          if (_mode == 'shared')
            OfferTextField('code'.tr, _code, hint: 'SUMMER5', help: 'empty_generated'.tr),
          if (_mode == 'bulk')
            OfferTextField('number_of_codes'.tr, _count, help: 'max_5000'.tr),
          if (_mode == 'personal')
            OfferTextField('customer_ids'.tr, _list,
                hint: '881, 882', help: 'separate_with_comma_or_new_line'.tr, maxLines: 4),
          if (_mode == 'import')
            OfferTextField('codes'.tr, _list,
                hint: 'PIZZA2026\nWELCOME-AB12', help: 'one_per_line'.tr, maxLines: 6),
          OfferTextField(
            _mode == 'shared' ? 'Max uses' : 'max_uses_per_code'.tr,
            _maxUses,
            help: _mode == 'shared' || _mode == 'import' ? 'Empty = unlimited.' : 'empty_1'.tr,
          ),
          if (_mode != 'import')
            OfferField(
              'expires'.tr,
              help: 'optional_valid_until_the_end_of'.tr,
              child: Row(
                children: [
                  Expanded(
                    child: OfferButton(
                      _expires == null ? 'never'.tr : DateFormat('dd.MM.yyyy').format(_expires!),
                      icon: Icons.calendar_today_outlined,
                      onTap: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _expires ?? DateTime.now(),
                          firstDate: DateTime.now(),
                          lastDate: DateTime(2100),
                        );
                        if (d != null && mounted) {
                          setState(() => _expires = DateTime(d.year, d.month, d.day, 23, 59, 59));
                        }
                      },
                    ),
                  ),
                  if (_expires != null)
                    IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => setState(() => _expires = null)),
                ],
              ),
            ),
        ],
      );
}
