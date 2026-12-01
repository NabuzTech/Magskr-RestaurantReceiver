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
        context, 'Revoke', 'Disable code ${code.code} for good? This cannot be undone.')) {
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
                ? const Text('No history yet.')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final e in full.events)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(e.action),
                          subtitle: Text([
                            if (e.at != null) DateFormat('dd.MM.yyyy HH:mm').format(e.at!),
                            if (e.actor != null) e.actor!,
                          ].join(' · ')),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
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
      title: 'Codes — ${widget.offer.name}',
      actions: [
        if (_canChange)
          OfferButton('New codes', icon: Icons.add, color: offerOrange, onTap: _create),
      ],
      children: [
        if (usage != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 8,
              children: [
                OfferChip('Redeemed ${usage.redeemed}'),
                OfferChip('Held ${usage.held}'),
                OfferChip('Codes ${usage.codes}'),
              ],
            ),
          ),
        if (!_loading && _codes.isEmpty) const Text('No codes yet.', style: offerHintStyle),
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
                code.kind,
                if (code.customerRef != null) code.customerRef!,
                'max ${code.maxUses ?? '∞'}',
                if (code.expiresAt != null)
                  'until ${DateFormat('dd.MM.yyyy').format(code.expiresAt!)}',
                if (!code.isActive) 'revoked',
              ].join(' · '),
              style: offerHintStyle,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Copy',
                  icon: const Icon(Icons.copy, size: 18),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: code.code));
                    Get.snackbar('Copied', code.code, snackPosition: SnackPosition.BOTTOM);
                  },
                ),
                if (_canChange && code.isActive)
                  IconButton(
                    tooltip: 'Revoke',
                    icon: const Icon(Icons.block, size: 18, color: offerRed),
                    onPressed: () => _revoke(code),
                  ),
              ],
            ),
          ),
        if (_loading)
          const Center(child: CircularProgressIndicator(color: offerOrange))
        else if (_codes.length < _total)
          Center(child: OfferButton('Load more (${_codes.length}/$_total)', onTap: _load)),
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
      return offerError('Code: 3–32 characters, only A–Z, 0–9 and "-"');
    }
    if (_maxUses.text.trim().isNotEmpty && (maxUses == null || maxUses < 1)) {
      return offerError('Max uses must be a whole number above 0');
    }
    if (_mode == 'bulk' && (count == null || count < 1 || count > 5000)) {
      return offerError('Number of codes must be 1 to 5000');
    }
    if ((_mode == 'personal' || _mode == 'import') && entries.isEmpty) {
      return offerError(_mode == 'personal' ? 'Enter customer ids' : 'Enter codes');
    }
    if (_mode == 'import' && entries.any((e) => !_codePattern.hasMatch(e.toUpperCase()))) {
      return offerError('Each code: 3–32 characters, only A–Z, 0–9 and "-"');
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
        title: 'New codes',
        actions: [
          OfferButton('Cancel', onTap: () => Navigator.pop(context)),
          const SizedBox(width: 8),
          OfferButton(_saving ? 'Saving…' : 'Create',
              color: offerOrange, onTap: _saving ? null : _save),
        ],
        children: [
          OfferField(
            'Mode',
            child: OfferDropdown<String>(
              value: _mode,
              options: const {
                'shared': 'Shared — one public code',
                'bulk': 'Bulk — many random codes',
                'personal': 'Personal — one per customer',
                'import': 'Import — your own codes',
              },
              onChanged: (v) => setState(() {
                _mode = v;
                _list.clear();
              }),
            ),
          ),
          if (_mode == 'shared')
            OfferTextField('Code', _code, hint: 'SUMMER5', help: 'Empty = generated.'),
          if (_mode == 'bulk')
            OfferTextField('Number of codes', _count, help: 'Max 5000.'),
          if (_mode == 'personal')
            OfferTextField('Customer ids', _list,
                hint: '881, 882', help: 'Separate with comma or new line.', maxLines: 4),
          if (_mode == 'import')
            OfferTextField('Codes', _list,
                hint: 'PIZZA2026\nWELCOME-AB12', help: 'One per line.', maxLines: 6),
          OfferTextField(
            _mode == 'shared' ? 'Max uses' : 'Max uses per code',
            _maxUses,
            help: _mode == 'shared' || _mode == 'import' ? 'Empty = unlimited.' : 'Empty = 1.',
          ),
          if (_mode != 'import')
            OfferField(
              'Expires',
              help: 'Optional. Valid until the end of that day.',
              child: Row(
                children: [
                  Expanded(
                    child: OfferButton(
                      _expires == null ? 'Never' : DateFormat('dd.MM.yyyy').format(_expires!),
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
