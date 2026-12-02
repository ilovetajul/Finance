import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/theme.dart';
import '../../../core/app_log.dart';
import '../../../core/money.dart';
import '../../../domain/models/transaction.dart';
import '../../providers/transaction_provider.dart';
import '../category/category_screen.dart';

class EditTransactionScreen extends ConsumerStatefulWidget {
  final Transaction transaction;
  const EditTransactionScreen(
      {super.key, required this.transaction});

  @override
  ConsumerState<EditTransactionScreen> createState() =>
      _EditTransactionScreenState();
}

class _EditTransactionScreenState
    extends ConsumerState<EditTransactionScreen> {
  late TransactionType _type;
  late TextEditingController _amountCtrl;
  late TextEditingController _noteCtrl;
  late DateTime _date;
  AppCategory? _selectedCategory;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _type = widget.transaction.type;
    _amountCtrl = TextEditingController(
        text: Money.toInputText(widget.transaction.amount));
    _noteCtrl =
        TextEditingController(text: widget.transaction.note);
    _date = widget.transaction.date;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Color get _typeColor => _type == TransactionType.income
      ? AppColors.teal
      : AppColors.rose;

  Gradient get _typeGrad => _type == TransactionType.income
      ? AppColors.gradTeal
      : AppColors.gradRose;

  void _toast(String msg, {bool error = true}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: error ? AppColors.rose : AppColors.teal,
      behavior: SnackBarBehavior.floating,
      content: Text(msg,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
    ));
  }

  Future<void> _save() async {
    if (_saving) return;

    // Same rules as Add Transaction.
    final parsed = Money.parse(_amountCtrl.text);
    if (!parsed.isValid) { _toast(parsed.error!); return; }

    final typeChanged = _type != widget.transaction.type;
    String category = widget.transaction.category;
    String icon = widget.transaction.icon;
    final sel = _selectedCategory;
    if (sel != null) {
      if (sel.type != _type) {
        _toast('এই category বর্তমান ধরনের সাথে মেলে না। আবার বাছাই করুন।');
        return;
      }
      category = sel.name;
      icon = sel.icon;
    } else if (typeChanged) {
      // Type changed (Income <-> Expense): the old category belongs to the
      // other type, so a new one is required. Never keep it silently.
      _toast('ধরন বদলেছে — দয়া করে নতুন একটি category বাছাই করুন।');
      return;
    }

    setState(() => _saving = true);
    try {
      final updated = widget.transaction.copyWith(
        type: _type,
        category: category,
        icon: icon,
        amount: parsed.value!,
        // Empty note falls back to the category name (same as Add).
        note: _noteCtrl.text.trim().isNotEmpty ? _noteCtrl.text.trim() : category,
        date: _date,
      );
      // edit ব্যবহার করো — update নয়
      await ref.read(transactionsProvider.notifier).edit(updated);
    } catch (e, st) {
      appLog('EditTransaction.save', e, st);
      if (mounted) {
        setState(() => _saving = false);
        _toast('সেভ করা যায়নি। আপনার আগের ডেটা অপরিবর্তিত আছে।');
      }
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    _toast('সফলভাবে update হয়েছে!', error: false);
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF141C2E),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete করবে?',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontFamily: 'NotoSansBengali',
            fontWeight: FontWeight.w700,
          )),
        content: Text('"${widget.transaction.note}"',
          style: const TextStyle(
              color: AppColors.textMuted, fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('বাতিল',
                style:
                    TextStyle(color: AppColors.textMuted))),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.rose,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Delete')),
        ],
      ),
    );

    if (confirm == true && mounted) {
      try {
        await ref
            .read(transactionsProvider.notifier)
            .remove(widget.transaction.id);
      } catch (e, st) {
        appLog('EditTransaction.delete', e, st);
        if (mounted) _toast('মোছা যায়নি। আবার চেষ্টা করুন।');
        return;
      }
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final allCategories = ref.watch(categoriesProvider);
    final categoryLoadStatus = ref.watch(categoryLoadStatusProvider);
    final categories =
        allCategories.where((c) => c.type == _type).toList();

    // Entries generated from a debt transaction are managed from the debt
    // section only: show why, and offer no way to edit or delete here.
    if (widget.transaction.isDebtLinked) {
      return Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          backgroundColor: AppColors.bg,
          title: const Text('Edit Transaction',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontFamily: 'NotoSansBengali',
              fontWeight: FontWeight.w700,
              fontSize: 18,
            )),
          leading: IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.arrow_back_ios_rounded,
                color: AppColors.textPrimary)),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.link_rounded, color: AppColors.gold, size: 40),
                SizedBox(height: 16),
                Text(kDebtLinkedMessage,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textPrimary, fontSize: 14, height: 1.5)),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        title: const Text('Edit Transaction',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontFamily: 'NotoSansBengali',
            fontWeight: FontWeight.w700,
            fontSize: 18,
          )),
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_ios_rounded,
              color: AppColors.textPrimary)),
        actions: [
          IconButton(
            onPressed: _delete,
            icon: const Icon(Icons.delete_rounded,
                color: AppColors.rose)),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [

            // Current info
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: AppColors.gold.withValues(alpha: 0.2)),
              ),
              child: Row(children: [
                Text(widget.transaction.icon,
                    style: const TextStyle(fontSize: 24)),
                const SizedBox(width: 12),
                Expanded(
                 child: Column(
                   crossAxisAlignment: CrossAxisAlignment.start,
                   children: [
                     Text(
                       widget.transaction.note,
                       maxLines: 2,
                       overflow: TextOverflow.ellipsis,
                       style: const TextStyle(
                         color: AppColors.textPrimary,
                         fontSize: 13,
                         fontWeight: FontWeight.w600,
                       ),
                     ),
                     Text(
                       'আগের পরিমাণ: ৳${widget.transaction.amount.toStringAsFixed(0)}',
                       maxLines: 1,
                       overflow: TextOverflow.ellipsis,
                       style: const TextStyle(
                         color: AppColors.gold,
                         fontSize: 12,
                       ),
                     ),
                   ],
                 ),
               ),
              ]),
            ),

            const SizedBox(height: 20),

            // Type Toggle
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06)),
              ),
              child: Row(
                children: [
                  TransactionType.income,
                  TransactionType.expense
                ].map((t) {
                  final isSelected = _type == t;
                  final isIncome = t == TransactionType.income;
                  return Expanded(
                    child: Semantics(
                       button: true,
                       selected: isSelected,
                       label: isIncome ? 'আয়ের লেনদেন' : 'খরচের লেনদেন',
                       onTap: () => setState(() {
                         _type = t;
                         _selectedCategory = null;
                       }),
                       child: AnimatedContainer(
                        duration:
                            const Duration(milliseconds: 250),
                        padding: const EdgeInsets.symmetric(
                            vertical: 12),
                        decoration: BoxDecoration(
                          gradient:
                              isSelected ? _typeGrad : null,
                          borderRadius:
                              BorderRadius.circular(13),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          isIncome
                              ? '↑  Income'
                              : '↓  Expense',
                          style: TextStyle(
                            color: isSelected
                                ? Colors.white
                                : AppColors.textMuted,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          )),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),

            const SizedBox(height: 20),

            // Amount
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFF1A2440),
                    Color(0xFF0D1428)
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: _typeColor.withValues(alpha: 0.2)),
              ),
              child: Column(children: [
                const Text('নতুন পরিমাণ',
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  )),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment:
                      MainAxisAlignment.center,
                  children: [
                  Text('৳',
                    style: TextStyle(
                      color: _typeColor,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      fontFamily: 'NotoSansBengali',
                    )),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _amountCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(
                              decimal: true),
                      textAlign: TextAlign.center,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 40,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                        fontFamily: 'NotoSansBengali',
                      ),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        hintText: '0.00',
                        hintStyle: TextStyle(
                          color: AppColors.textDim,
                          fontSize: 40,
                          fontFamily: 'NotoSansBengali',
                        )),
                    )),
                ]),
              ]),
            ),

            const SizedBox(height: 20),

            // Category
            Text(
              _type != widget.transaction.type
                  ? 'Category (আবশ্যক — ধরন বদলেছে)'
                  : 'Category (ঐচ্ছিক)',
              style: const TextStyle(
                color: AppColors.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              )),
            const SizedBox(height: 4),
            if (_type == widget.transaction.type)
              Text('বর্তমান: ${widget.transaction.category}',
                style: const TextStyle(
                    color: AppColors.gold, fontSize: 11)),
            const SizedBox(height: 10),

            if (categories.isEmpty &&
                categoryLoadStatus == CategoryLoadStatus.loading)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Center(
                  child: CircularProgressIndicator(
                    color: AppColors.gold,
                  ),
                ),
              )
            else if (categories.isEmpty &&
                categoryLoadStatus == CategoryLoadStatus.error)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.rose.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.rose.withValues(alpha: 0.2),
                  ),
                ),
                child: Column(
                  children: [
                    const Text(
                      'Category লোড করা যায়নি।',
                      style: TextStyle(color: AppColors.textPrimary),
                    ),
                    TextButton(
                      onPressed: () =>
                          ref.read(categoriesProvider.notifier).load(),
                      child: const Text('আবার চেষ্টা করুন'),
                    ),
                  ],
                ),
              )
            else if (categories.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Text(
                  'এই ধরনের কোনো Category নেই। Category ট্যাব থেকে নতুন Category যোগ করুন।',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textMuted),
                ),
              )
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 0.9,
                ),
                itemCount: categories.length,
                itemBuilder: (_, i) {
                  final cat = categories[i];
                  final selected = _selectedCategory?.id == cat.id;
                  return Semantics(
                     button: true,
                     selected: selected,
                     label: '${cat.name} Category',
                     onTap: () => setState(() => _selectedCategory = cat),
                     child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      decoration: BoxDecoration(
                        color: selected
                            ? _typeColor.withValues(alpha: 0.15)
                            : Colors.white.withValues(alpha: 0.04),
                        border: Border.all(
                          color: selected
                              ? _typeColor
                              : Colors.white.withValues(alpha: 0.07),
                          width: 1.5,
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(cat.icon, style: const TextStyle(fontSize: 20)),
                          const SizedBox(height: 4),
                          Text(
                            cat.name,
                            style: TextStyle(
                              color: selected ? _typeColor : AppColors.textMuted,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),

            const SizedBox(height: 20),

            // Note
            const Text('Note',
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              )),
            const SizedBox(height: 8),
            TextField(
              controller: _noteCtrl,
              style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 14),
              decoration: InputDecoration(
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.04),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(
                      color: Colors.white.withValues(alpha: 0.07)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(
                      color: Colors.white.withValues(alpha: 0.07)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(
                      color: AppColors.gold, width: 1.5),
                ),
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 14),
              ),
            ),

            const SizedBox(height: 16),

            // Date
            const Text('Date',
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              )),
            const SizedBox(height: 8),
            Semantics(
               button: true,
               label: 'তারিখ নির্বাচন করুন: ${_date.day}/${_date.month}/${_date.year}',
               onTap: () async {
                 final picked = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now(),
                  builder: (ctx, child) => Theme(
                    data: ThemeData.dark().copyWith(
                      colorScheme: const ColorScheme.dark(
                          primary: AppColors.gold)),
                    child: child!),
                );
                if (picked != null) {
                  setState(() => _date = picked);
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: Colors.white.withValues(alpha: 0.07)),
                ),
                child: Row(children: [
                  const Icon(Icons.calendar_today_rounded,
                      color: AppColors.gold, size: 18),
                  const SizedBox(width: 12),
                  Text(
                    '${_date.day}/${_date.month}/${_date.year}',
                    style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14)),
                ]),
              ),
            ),

            const SizedBox(height: 28),

            // Save Button
            Semantics(
               button: true,
               enabled: !_saving,
               label: 'লেনদেন আপডেট করুন',
               onTap: _saving ? null : _save,
               child: Container(
                width: double.infinity,
                height: 56,
                decoration: BoxDecoration(
                  gradient: AppColors.gradGold,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.gold.withValues(alpha: 0.35),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    )
                  ],
                ),
                alignment: Alignment.center,
                child: _saving
                    ? const CircularProgressIndicator(
                        color: Colors.white, strokeWidth: 2)
                    : const Text('Update করো ✓',
                        style: TextStyle(
                          color: Color(0xFF0A0E1A),
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          fontFamily: 'NotoSansBengali',
                        )),
              ),
            ),

            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }
}
