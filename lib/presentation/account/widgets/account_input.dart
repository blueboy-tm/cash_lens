import 'package:animated_custom_dropdown/custom_dropdown.dart';
import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:flutter/material.dart';

class AccountInput extends StatefulWidget {
  const AccountInput({
    super.key,
    required this.onChanged,
    this.value,
    this.hintText,
  });
  final Function(AccountData? account)? onChanged;
  final int? value;
  final String? hintText;

  @override
  State<AccountInput> createState() => _AccountInputState();
}

class _AccountInputState extends State<AccountInput> {
  Future<List<AccountData>> searchAccount(String query) async {
    return await Database.instance.accountList(query);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  String? error;
  Future<void> _load() async {
    try {
      final result = await searchAccount('');
      if (!mounted) return;
      setState(() {
        accounts = result;
        account = result.where((a) => a.id == widget.value).firstOrNull;
        error = null;
      });
    } catch (_) {
      if (mounted) setState(() => error = 'بارگذاری حساب‌ها ناموفق بود');
    }
  }

  AccountData? account;
  List<AccountData> accounts = [];

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (error != null) TextButton(onPressed: _load, child: Text(error!)),
      CustomDropdown<AccountData>.searchRequest(
        futureRequest: searchAccount,
        onChanged: widget.onChanged,
        initialItem: account,
        items: accounts,
        listItemBuilder: (context, item, isSelected, onItemSelect) {
          return Text(item.title);
        },
        hintText: widget.hintText ?? 'حساب',
        searchHintText: 'جستجو...',
        noResultFoundText: 'هیچ حسابی یافت نشد!',
        headerBuilder: (context, selectedItem, _) => Text(selectedItem.title),
        decoration: CustomDropdownDecoration(
          closedBorder: Border.all(
            color: const Color.fromARGB(255, 0, 0, 0),
            width: .75,
            strokeAlign: -1,
          ),
          closedFillColor: Colors.transparent,
        ),
        validator: (value) {
          if (value == null) {
            return 'لطفا حساب مرتبط را انتخاب کنید.';
          }
          return null;
        },
      )
    ]);
  }
}
