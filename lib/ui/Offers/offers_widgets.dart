import 'package:flutter/material.dart';
import 'package:get/get.dart';

const offerOrange = Color(0xFFFF5F1A);
const offerRed = Color(0xFFDC2626);

const offerTitleStyle = TextStyle(fontFamily: 'Sora', fontSize: 16, fontWeight: FontWeight.w700);
const offerLabelStyle = TextStyle(fontFamily: 'Sora', fontSize: 12, fontWeight: FontWeight.w700);
const offerHintStyle = TextStyle(fontFamily: 'Sora', fontSize: 11, color: Colors.black54);

void offerError(Object e) => Get.snackbar('Error', e.toString(),
    backgroundColor: offerRed, colorText: Colors.white, snackPosition: SnackPosition.BOTTOM);

Future<bool> offerConfirm(BuildContext context, String title, String message) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(title, style: offerTitleStyle),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(title, style: const TextStyle(color: offerRed))),
        ],
      ),
    ) ??
    false;

InputDecoration offerDecoration({String? hint}) {
  OutlineInputBorder border(Color color) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: color));
  return InputDecoration(
    hintText: hint,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    enabledBorder: border(Colors.grey.shade300),
    disabledBorder: border(Colors.grey.shade200),
    focusedBorder: border(offerOrange),
    border: border(Colors.grey.shade300),
  );
}

/// Label above, helper text below.
class OfferField extends StatelessWidget {
  final String label;
  final String? help;
  final Widget child;

  const OfferField(this.label, {super.key, this.help, required this.child});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: offerLabelStyle),
            const SizedBox(height: 6),
            child,
            if (help != null)
              Padding(
                  padding: const EdgeInsets.only(top: 4), child: Text(help!, style: offerHintStyle)),
          ],
        ),
      );
}

class OfferTextField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final String? hint;
  final String? help;
  final bool number;
  final int maxLines;
  final int? maxLength;

  const OfferTextField(this.label, this.controller,
      {super.key, this.hint, this.help, this.number = false, this.maxLines = 1, this.maxLength});

  @override
  Widget build(BuildContext context) => OfferField(
        label,
        help: help,
        child: TextField(
          controller: controller,
          maxLines: maxLines,
          maxLength: maxLength,
          keyboardType:
              number ? const TextInputType.numberWithOptions(decimal: true, signed: true) : null,
          style: const TextStyle(fontSize: 13),
          decoration: offerDecoration(hint: hint),
        ),
      );
}

/// [options] maps value -> shown text.
class OfferDropdown<T> extends StatelessWidget {
  final T value;
  final Map<T, String> options;
  final ValueChanged<T>? onChanged; // null = locked

  const OfferDropdown(
      {super.key, required this.value, required this.options, required this.onChanged});

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<T>(
        key: ValueKey('$value-${options.length}'),
        initialValue: value,
        isExpanded: true,
        dropdownColor: Colors.white,
        decoration: offerDecoration(),
        style: const TextStyle(fontSize: 13, color: Colors.black87),
        items: [
          for (final o in options.entries)
            DropdownMenuItem(
                value: o.key, child: Text(o.value, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: onChanged == null ? null : (v) => onChanged!(v as T),
      );
}

class OfferButton extends StatelessWidget {
  final String text;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color? color; // filled when set, outlined otherwise

  const OfferButton(this.text, {super.key, this.icon, required this.onTap, this.color});

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          backgroundColor: color ?? Colors.white,
          foregroundColor: color == null ? Colors.black87 : Colors.white,
          side: BorderSide(color: color ?? Colors.grey.shade300),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          minimumSize: const Size(0, 36),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 16), const SizedBox(width: 6)],
            Text(text, style: const TextStyle(fontFamily: 'Sora', fontSize: 12)),
          ],
        ),
      );
}

class OfferChip extends StatelessWidget {
  final String text;
  final Color color;

  const OfferChip(this.text, {super.key, this.color = offerOrange});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.07),
          border: Border.all(color: color.withValues(alpha: 0.3)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(text, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
      );
}

/// Rounded sheet with title, scrolling body and a fixed footer.
class OfferSheet extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final List<Widget> actions;

  const OfferSheet(
      {super.key, required this.title, required this.children, this.actions = const []});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        // Material (not a decorated Container), so ListTiles inside can paint their ink.
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.9,
          child: Material(
            color: Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            clipBehavior: Clip.antiAlias,
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                  child: Row(
                    children: [
                      Expanded(child: Text(title, style: offerTitleStyle)),
                      IconButton(
                          icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
                  ),
                ),
                if (actions.isNotEmpty) ...[
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
                  ),
                ],
              ],
              ),
            ),
          ),
        ),
      );
}

Future<T?> showOfferSheet<T>(BuildContext context, Widget sheet) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => sheet,
    );
