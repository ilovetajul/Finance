// lib/presentation/screens/add_transaction/add_transaction_screen.dart

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/theme.dart';
import '../../../core/app_log.dart';
import '../../../core/money.dart';
import '../../../core/calculator_math.dart';
import '../../../domain/models/transaction.dart';
import '../../providers/transaction_provider.dart';
import '../category/category_screen.dart';

class AddTransactionScreen extends ConsumerStatefulWidget {
  const AddTransactionScreen({super.key});
  @override
  ConsumerState<AddTransactionScreen> createState() => _AddState();
}

class _AddState extends ConsumerState<AddTransactionScreen> {
  TransactionType _type = TransactionType.expense;
  final _amountCtrl = TextEditingController();
  final _noteCtrl   = TextEditingController();
  AppCategory? _selectedCat;
  DateTime _date = DateTime.now();
  bool _saving   = false;

  Color    get _col  => _type == TransactionType.income ? AppColors.teal : AppColors.rose;
  Gradient get _grad => _type == TransactionType.income ? AppColors.gradTeal : AppColors.gradRose;

  @override
  void dispose() { _amountCtrl.dispose(); _noteCtrl.dispose(); super.dispose(); }

  void _toast(String msg, {bool error = true}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: error ? AppColors.rose : AppColors.teal,
      behavior: SnackBarBehavior.floating,
      content: Text(msg,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
    ));
  }

  /// The category with [id] as it is stored right now, or null if it is gone.
  AppCategory? _currentCategory(String id) {
    for (final c in ref.read(categoriesProvider)) {
      if (c.id == id) return c;
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving) return;
    final parsed = Money.parse(_amountCtrl.text);
    if (!parsed.isValid) { _toast(parsed.error!); return; }
    // Resolve the CURRENT category by id. `_selectedCat` is only a remembered
    // selection (this screen stays alive in the IndexedStack), so its name/icon
    // may be stale after a category was edited or deleted. Never save from it.
    final selected = _selectedCat;
    if (selected == null) {
      _toast('দয়া করে একটি category বাছাই করুন।');
      return;
    }
    final cat = _currentCategory(selected.id);
    if (cat == null) {
      // The category no longer exists: cancel the save and drop the selection.
      setState(() => _selectedCat = null);
      _toast('এই category আর নেই। অন্য একটি বেছে নিন।');
      return;
    }
    if (cat.type != _type) {
      _toast('দয়া করে একটি category বাছাই করুন।');
      return;
    }

    setState(() => _saving = true);
    try {
      await ref.read(transactionsProvider.notifier).add(
        type: _type,
        category: cat.name,
        amount: parsed.value!,
        note: _noteCtrl.text.trim().isNotEmpty ? _noteCtrl.text.trim() : cat.name,
        date: _date,
        icon: cat.icon,
      );
    } catch (e, st) {
      appLog('AddTransaction.save', e, st);
      if (mounted) {
        setState(() => _saving = false);
        _toast('সেভ করা যায়নি। আবার চেষ্টা করুন।');
      }
      return;
    }
    if (!mounted) return;
    setState(() { _saving = false; _selectedCat = null; });
    _amountCtrl.clear(); _noteCtrl.clear();
    _toast('সফলভাবে সেভ হয়েছে!', error: false);
  }

  void _openCalc() {
    showModalBottomSheet(
      context: context, backgroundColor: Colors.transparent, isScrollControlled: true,
      builder: (_) => _CalcSheet(onResult: (r) => setState(() => _amountCtrl.text = r)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allCats = ref.watch(categoriesProvider);
    final categoryLoadStatus = ref.watch(categoryLoadStatusProvider);
    final cats = allCats.where((c) => c.type == _type).toList();
    final canSave = _amountCtrl.text.isNotEmpty && _selectedCat != null;

    return Scaffold(
      backgroundColor: AppColors.bg,
      floatingActionButton: FloatingActionButton(
        onPressed: _openCalc, backgroundColor: AppColors.purple, elevation: 8,
        child: const Text('🧮', style: TextStyle(fontSize: 22))),
      body: SafeArea(child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          LayoutBuilder(
            builder: (context, constraints) {
              const title = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Add Transaction',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      fontFamily: 'NotoSansBengali',
                    ),
                  ),
                  Text(
                    'তোমার আয় বা খরচ লিখো',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 13,
                    ),
                  ),
                ],
              );
              final calculator = GestureDetector(
                onTap: _openCalc,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.purple.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.purple.withValues(alpha: 0.3),
                    ),
                  ),
                  child: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('🧮', style: TextStyle(fontSize: 16)),
                      SizedBox(height: 4),
                      Text(
                        'Calculator',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppColors.purple,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              );
              if (constraints.maxWidth < 360) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    const SizedBox(height: 12),
                    calculator,
                  ],
                );
              }
              return Row(
                children: [
                  const Expanded(child: title),
                  calculator,
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          // Type toggle
          Container(padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white.withValues(alpha: 0.06))),
            child: Row(children: [TransactionType.income, TransactionType.expense].map((t) {
              final isSel = _type == t;
              return Expanded(child: Semantics(
                 button: true,
                 selected: isSel,
                 label: t == TransactionType.income ? 'আয়ের লেনদেন' : 'খরচের লেনদেন',
                 child: Material(
                   color: Colors.transparent,
                   borderRadius: BorderRadius.circular(13),
                   child: InkWell(
                     borderRadius: BorderRadius.circular(13),
                     onTap: () => setState(() { _type = t; _selectedCat = null; }),
                     child: AnimatedContainer(duration: const Duration(milliseconds: 250),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(gradient: isSel ? _grad : null, borderRadius: BorderRadius.circular(13)),
                      alignment: Alignment.center,
                      child: Text(t == TransactionType.income ? '↑  Income' : '↓  Expense',
                        style: TextStyle(color: isSel ? Colors.white : AppColors.textMuted, fontSize: 14, fontWeight: FontWeight.w700))),
                   ),
                 )));
            }).toList())),
          const SizedBox(height: 20),
          // Amount
          Container(padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF1A2440), Color(0xFF0D1428)], begin: Alignment.topLeft, end: Alignment.bottomRight),
              borderRadius: BorderRadius.circular(20), border: Border.all(color: _col.withValues(alpha: 0.2))),
            child: Column(children: [
              const Text('পরিমাণ লিখো', style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('৳', style: TextStyle(color: _col, fontSize: 28, fontWeight: FontWeight.w800, fontFamily: 'NotoSansBengali')),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: _amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.center, onChanged: (_) => setState(() {}),
                  style: const TextStyle(color: AppColors.textPrimary, fontSize: 40, fontWeight: FontWeight.w800, letterSpacing: -1, fontFamily: 'NotoSansBengali'),
                  decoration: const InputDecoration(hintText: '0.00', hintStyle: TextStyle(color: AppColors.textDim, fontSize: 40, fontFamily: 'NotoSansBengali'), border: InputBorder.none))),
              ]),
              const SizedBox(height: 8),
              Container(height: 2, decoration: BoxDecoration(gradient: _grad, borderRadius: BorderRadius.circular(1))),
            ])),
          const SizedBox(height: 20),
          // Category
          const Text('Category বেছে নাও', style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          cats.isEmpty &&
                  categoryLoadStatus == CategoryLoadStatus.loading
              ? Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          color: AppColors.gold,
                          strokeWidth: 2,
                        ),
                      ),
                      SizedBox(height: 10),
                      Text(
                        'Category লোড হচ্ছে…',
                        textAlign: TextAlign.center,
                        softWrap: true,
                        style: TextStyle(color: AppColors.textMuted),
                      ),
                    ],
                  ),
                )
              : cats.isEmpty &&
                      categoryLoadStatus == CategoryLoadStatus.error
                  ? Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.rose.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(16),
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
                  : cats.isEmpty
                      ? Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Center(
                            child: Text(
                              '🏷️ Category ট্যাব থেকে যোগ করো',
                              style: TextStyle(
                                color: _col,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        )
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            final columns =
                                constraints.maxWidth < 360 ? 3 : 4;
                            return GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: columns,
                                mainAxisSpacing: 10,
                                crossAxisSpacing: 10,
                                childAspectRatio:
                                    columns == 3 ? 0.62 : 0.9,
                              ),
                              itemCount: cats.length,
                              itemBuilder: (_, i) {
                                final cat = cats[i];
                                final sel = _selectedCat?.id == cat.id;
                                return Semantics(
                                  button: true,
                                  selected: sel,
                                  label: '${cat.name} Category',
                                  child: Material(
                                    color: Colors.transparent,
                                    borderRadius: BorderRadius.circular(14),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: () =>
                                          setState(() => _selectedCat = cat),
                                      child: AnimatedContainer(
                                        duration: const Duration(milliseconds: 200),
                                        decoration: BoxDecoration(
                                          color: sel
                                              ? _col.withValues(alpha: 0.15)
                                              : Colors.white.withValues(alpha: 0.04),
                                          border: Border.all(
                                            color: sel
                                                ? _col
                                                : Colors.white.withValues(alpha: 0.07),
                                            width: 1.5,
                                          ),
                                          borderRadius: BorderRadius.circular(14),
                                        ),
                                        child: Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Text(
                                              cat.icon,
                                              style: const TextStyle(fontSize: 22),
                                            ),
                                            const SizedBox(height: 4),
                                            Padding(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 4,
                                              ),
                                              child: Text(
                                                cat.name,
                                                style: TextStyle(
                                                  color: sel
                                                      ? _col
                                                      : AppColors.textMuted,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                                textAlign: TextAlign.center,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
          const SizedBox(height: 20),
          // Note
          const Text('Note', style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          TextField(controller: _noteCtrl, style: const TextStyle(color: AppColors.textPrimary, fontSize: 14),
            decoration: InputDecoration(hintText: 'কীসের জন্য? (ঐচ্ছিক)', hintStyle: const TextStyle(color: AppColors.textDim, fontSize: 14),
              filled: true, fillColor: Colors.white.withValues(alpha: 0.04),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.07))),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.07))),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.gold, width: 1.5)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14))),
          const SizedBox(height: 16),
          // Date
          const Text('Date', style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Semantics(
             button: true,
             label: 'তারিখ নির্বাচন করুন: ${_date.day}/${_date.month}/${_date.year}',
             onTap: () async {
               final picked = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime.now(),
                builder: (ctx, child) => Theme(data: ThemeData.dark().copyWith(colorScheme: const ColorScheme.dark(primary: AppColors.gold)), child: child!));
              if (picked != null) setState(() => _date = picked);
            },
            child: Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: 0.07))),
              child: Row(
                children: [
                  const Icon(
                    Icons.calendar_today_rounded,
                    color: AppColors.gold,
                    size: 18,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '${_date.day}/${_date.month}/${_date.year}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ))),
          const SizedBox(height: 28),
          // Save
          Semantics(
             button: true,
             enabled: !_saving,
             label: 'লেনদেন সংরক্ষণ',
             child: Material(
               color: Colors.transparent,
               borderRadius: BorderRadius.circular(16),
               child: InkWell(
                 borderRadius: BorderRadius.circular(16),
                 onTap: _saving ? null : _save,
                 child: AnimatedContainer(duration: const Duration(milliseconds: 300), width: double.infinity, height: 56,
                  decoration: BoxDecoration(gradient: canSave ? AppColors.gradGold : null, color: canSave ? null : Colors.white.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(16),
                    boxShadow: canSave ? [BoxShadow(color: AppColors.gold.withValues(alpha: 0.35), blurRadius: 20, offset: const Offset(0, 6))] : null),
                  alignment: Alignment.center,
                  child: _saving ? const CircularProgressIndicator(color: Colors.white, strokeWidth: 2)
                      : Text(canSave ? 'Save Transaction ✓' : 'পরিমাণ ও Category দিন',
                          style: TextStyle(color: canSave ? const Color(0xFF0A0E1A) : AppColors.textMuted, fontSize: 15, fontWeight: FontWeight.w800, fontFamily: 'NotoSansBengali'))),
               ),
             )),
          const SizedBox(height: 80),
        ]),
      )),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// CALCULATOR  — chained ops: 30+40+50+70 shows 190 live in display
// ══════════════════════════════════════════════════════════════════
class _CalcSheet extends StatefulWidget {
  final Function(String) onResult;
  const _CalcSheet({required this.onResult});
  @override
  State<_CalcSheet> createState() => _CalcState();
}

class _CalcState extends State<_CalcSheet> {
  String  _display = '0';
  String  _expr    = '';
  double? _acc;    // accumulator — running total
  String? _op;     // pending operator
  bool    _fresh   = false; // next digit starts new number

  String _fmt(double v) {
    if (v == v.truncateToDouble() && v.abs() < 1e12) return v.toInt().toString();
    return double.parse(v.toStringAsFixed(8)).toString();
  }

  double? _calc(double a, String op, double b) =>
      CalculatorMath.calculate(a, op, b);

  void _showCalculationError() {
    _display = 'Error';
    _expr = 'শূন্য দিয়ে ভাগ করা যায় না';
    _acc = null;
    _op = null;
    _fresh = true;
  }

  void _press(String v) {
    setState(() {
      if (v == 'C') {
        _display = '0';
        _expr = '';
        _acc = null;
        _op = null;
        _fresh = false;
        return;
      }

      if (_display == 'Error') {
        if (RegExp(r'^\d$').hasMatch(v)) {
          _display = v;
          _expr = '';
          _acc = null;
          _op = null;
          _fresh = false;
        }
        return;
      }

      if (v == '⌫') {
        _display = _display.length > 1
            ? _display.substring(0, _display.length - 1)
            : '0';
        return;
      }

      if (v == '%') {
        if (!_fresh) {
          final current = double.tryParse(_display);
          final result = current == null
              ? null
              : CalculatorMath.percentage(current);
          if (result == null) {
            _showCalculationError();
          } else {
            _display = _fmt(result);
            _expr = '$_display%';
          }
        }
        return;
      }

      if (['+', '-', '×', '÷'].contains(v)) {
        final current = double.tryParse(_display) ?? 0;
        if (_acc != null && _op != null && !_fresh) {
          final result = _calc(_acc!, _op!, current);
          if (result == null) {
            _showCalculationError();
            return;
          }
          _acc = result;
          _display = _fmt(result);
        } else {
          _acc = current;
        }
        _op = v;
        _expr = '$_display $v';
        _fresh = true;
        return;
      }

      if (v == '=') {
        if (_acc != null && _op != null) {
          final current = double.tryParse(_display) ?? 0;
          final result = _calc(_acc!, _op!, current);
          if (result == null) {
            _showCalculationError();
            return;
          }
          _expr = '$_expr ${_fresh ? '0' : _display} =';
          _display = _fmt(result);
          _acc = null;
          _op = null;
          _fresh = true;
        }
        return;
      }

      if (v == '.') {
        if (_fresh) {
          _display = '0.';
          _fresh = false;
          return;
        }
        if (!_display.contains('.')) _display += '.';
        return;
      }

      // Digit
      if (_fresh || _display == '0') {
        _display = v;
        _fresh = false;
      } else if (_display.length < 12) {
        _display += v;
      }
    });
  }

  Widget _btn(String label, {Color? bg, Color? fg, int flex = 1}) {
    return Expanded(flex: flex, child: Padding(padding: const EdgeInsets.all(4),
      child: GestureDetector(onTap: () => _press(label),
        child: Container(height: 64,
          decoration: BoxDecoration(color: bg ?? const Color(0xFF1E2A40), borderRadius: BorderRadius.circular(16)),
          alignment: Alignment.center,
          child: Text(label, style: TextStyle(color: fg ?? AppColors.textPrimary, fontSize: 20, fontWeight: FontWeight.w700, fontFamily: 'NotoSansBengali'))))));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(color: Color(0xFF0D1428), borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(height: 12),
        Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(2)))),
        const SizedBox(height: 8),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Text('🧮 Calculator', style: TextStyle(color: AppColors.textPrimary, fontSize: 16, fontWeight: FontWeight.w700, fontFamily: 'NotoSansBengali')),
            GestureDetector(onTap: () => Navigator.pop(context),
              child: Container(padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(8)),
                child: const Icon(Icons.close_rounded, color: AppColors.textMuted, size: 18))),
          ])),
        // Expression history
        Padding(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 2),
          child: Align(alignment: Alignment.centerRight,
            child: Text(_expr, style: const TextStyle(color: AppColors.textMuted, fontSize: 12), maxLines: 2, textAlign: TextAlign.right))),
        // Display box
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
          child: Container(width: double.infinity, padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: const Color(0xFF141C2E), borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.gold.withValues(alpha: 0.2))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              // Running total hint
              if (_acc != null && _op != null)
                Padding(padding: const EdgeInsets.only(bottom: 4),
                  child: Text('= ${_fmt(_acc!)}', style: const TextStyle(color: AppColors.gold, fontSize: 13, fontWeight: FontWeight.w600))),
              // Current input / result
              Text(_display, textAlign: TextAlign.right,
                style: const TextStyle(color: AppColors.textPrimary, fontSize: 36, fontWeight: FontWeight.w800, letterSpacing: -1, fontFamily: 'NotoSansBengali')),
            ]))),
        const SizedBox(height: 8),
        Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Column(children: [
            Row(children: [
              _btn('C', bg: AppColors.rose.withValues(alpha: 0.2), fg: AppColors.rose),
              _btn('⌫', bg: Colors.orange.withValues(alpha: 0.2),  fg: Colors.orange),
              _btn('%', fg: AppColors.gold),
              _btn('÷', bg: AppColors.gold.withValues(alpha: 0.2),  fg: AppColors.gold),
            ]),
            Row(children: [_btn('7'), _btn('8'), _btn('9'), _btn('×', bg: AppColors.gold.withValues(alpha: 0.2), fg: AppColors.gold)]),
            Row(children: [_btn('4'), _btn('5'), _btn('6'), _btn('-', bg: AppColors.gold.withValues(alpha: 0.2), fg: AppColors.gold)]),
            Row(children: [_btn('1'), _btn('2'), _btn('3'), _btn('+', bg: AppColors.gold.withValues(alpha: 0.2), fg: AppColors.gold)]),
            Row(children: [
              _btn('0', flex: 2), _btn('.'),
              Expanded(child: Padding(padding: const EdgeInsets.all(4),
                child: GestureDetector(
                  onTap: () {
                    final result = _display == 'Error'
                        ? null
                        : (_acc != null && _op != null && !_fresh
                            ? _calc(_acc!, _op!, double.tryParse(_display) ?? 0)
                            : double.tryParse(_display));
                    if (result == null) {
                      setState(_showCalculationError);
                      return;
                    }
                    widget.onResult(_fmt(result));
                    Navigator.pop(context);
                  },
                  child: Container(height: 64,
                    decoration: BoxDecoration(gradient: AppColors.gradGold, borderRadius: BorderRadius.circular(16),
                      boxShadow: [BoxShadow(color: AppColors.gold.withValues(alpha: 0.4), blurRadius: 12, offset: const Offset(0, 3))]),
                    alignment: Alignment.center,
                    child: const Text('✓ Use', style: TextStyle(color: Color(0xFF0A0E1A), fontSize: 16, fontWeight: FontWeight.w800, fontFamily: 'NotoSansBengali')))))),
            ]),
          ])),
        const SizedBox(height: 8),
      ]),
    );
  }
}
