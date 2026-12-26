import 'package:flutter/material.dart';
import 'package:dropdown_search/dropdown_search.dart';
import 'package:get/get.dart';

class SearchableDropdown extends StatefulWidget {
  final List<String> items;
  final String label;
  final RxString selected;
  final String? Function(String?)? validator;
  final Future<void> Function(String name)? onCreate;
  final String? searchHint;
  final String? addLabel;

  const SearchableDropdown({
    super.key,
    required this.items,
    required this.label,
    required this.selected,
    this.validator,
    this.onCreate,
    this.searchHint,
    this.addLabel,
  });

  @override
  State<SearchableDropdown> createState() => _SearchableDropdownState();
}

class _SearchableDropdownState extends State<SearchableDropdown> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _createAndSelect() async {
    final typed = _searchController.text.trim();
    if (typed.isEmpty) return;

    String? existing;
    for (final item in widget.items) {
      if (item.toLowerCase() == typed.toLowerCase()) {
        existing = item;
        break;
      }
    }

    if (existing != null) {
      widget.selected.value = existing;
    } else if (widget.onCreate != null) {
      await widget.onCreate!(typed);
    }

    _searchController.clear();
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).colorScheme;

    return Obx(
      () => DropdownSearch<String>(
        items: (filter, loadProps) => widget.items,
        selectedItem: widget.selected.value.isEmpty ? null : widget.selected.value,
        onChanged: (value) {
          if (value != null) widget.selected.value = value;
        },
        popupProps: PopupProps.menu(
          showSearchBox: true,
          searchFieldProps: TextFieldProps(
            controller: _searchController,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _createAndSelect(),
            cursorColor: Colors.blue,
            decoration: InputDecoration(
              hintText:
                  widget.searchHint ??
                  'searchLabel'.trArgs([widget.label]),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: Tooltip(
                message:
                    widget.addLabel ?? 'addLabel'.trArgs([widget.label]),
                child: IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: _createAndSelect,
                ),
              ),
              border: const OutlineInputBorder(),
            ),
          ),
          constraints: const BoxConstraints(maxHeight: 300),
        ),
        decoratorProps: DropDownDecoratorProps(
          decoration: InputDecoration(
            labelText: widget.label,
            labelStyle: const TextStyle(color: Colors.blue),
            floatingLabelBehavior: FloatingLabelBehavior.always,
            prefixIcon: const Padding(
              padding: EdgeInsets.only(right: 12),
              child: Icon(Icons.search, color: Colors.grey),
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: Colors.grey[300]!),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: Colors.grey[300]!),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Colors.blue),
            ),
            filled: true,
            fillColor: theme.onSecondaryFixedVariant,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
          ),
        ),
        validator: widget.validator,
      ),
    );
  }
}
