import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../../app/theme.dart';
import '../../../core/money.dart';
import '../../../core/app_log.dart';
import '../../../domain/models/transaction.dart';
import '../../providers/transaction_provider.dart';
import '../pdf_export/pdf_export_screen.dart';

class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  static const _pieColors = [
    AppColors.rose,
    AppColors.gold,
    AppColors.teal,
    AppColors.purple,
    AppColors.blue,
    Color(0xFFFB923C),
  ];

  Map<String, double> _groupByCategory(List<Transaction> txs) {
    final grouped = <String, List<double>>{};
    for (final tx in txs) {
      grouped.putIfAbsent(tx.category, () => []).add(tx.amount);
    }
    final totals = grouped.map((category, amounts) =>
        MapEntry(category, Money.sum(amounts)));
    final sorted = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Map.fromEntries(sorted);
  }

  String _fmtShort(double v) {
    if (v >= 100000) return '৳${(v / 100000).toStringAsFixed(1)}L';
    if (v >= 1000) return '৳${(v / 1000).toStringAsFixed(1)}k';
    return '৳${v.toStringAsFixed(0)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final txAsync = ref.watch(transactionsProvider);
    final income  = ref.watch(totalIncomeProvider);
    final expense = ref.watch(totalExpenseProvider);
    final balance = ref.watch(balanceProvider);
    final selectedMonth = ref.watch(selectedMonthProvider);

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: txAsync.when(
          loading: () => const Center(
            child: CircularProgressIndicator(color: AppColors.gold)),
          error: (e, st) {
            appLog('Reports.load', e, st);
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: AppColors.rose,
                      size: 42,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'রিপোর্টের ডেটা লোড করা যায়নি।',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.textPrimary),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () => ref.invalidate(transactionsProvider),
                      child: const Text('আবার চেষ্টা করুন'),
                    ),
                  ],
                ),
              ),
            );
          },
          data: (transactions) {
            final monthTransactions = transactions.where((t) =>
                t.date.year == selectedMonth.year &&
                t.date.month == selectedMonth.month).toList();
            final expTxs = monthTransactions
                .where((t) => t.type == TransactionType.expense)
                .toList();
            final expByCategory = _groupByCategory(expTxs);

            return SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [

                  // ── Header and PDF export entry point ──
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Reports',
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 24, fontWeight: FontWeight.w800,
                                fontFamily: 'NotoSansBengali',
                              )),
                            Text('তোমার আর্থিক বিশ্লেষণ',
                              style: TextStyle(
                                  color: AppColors.textMuted, fontSize: 13)),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'PDF রিপোর্ট তৈরি করুন',
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const PdfExportScreen(),
                          ),
                        ),
                        icon: const Icon(Icons.picture_as_pdf_rounded,
                            color: AppColors.gold, size: 26),
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),

                  // ── Income / Expense Summary ──
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final incomeCard = _SummaryBox(
                        label: 'Total Income',
                        value: _fmtShort(income),
                        color: AppColors.teal,
                        gradient: AppColors.gradTeal,
                        arrow: '↑',
                      );
                      final expenseCard = _SummaryBox(
                        label: 'Total Expense',
                        value: _fmtShort(expense),
                        color: AppColors.rose,
                        gradient: AppColors.gradRose,
                        arrow: '↓',
                      );
                      if (constraints.maxWidth < 380) {
                        return Column(
                          children: [
                            incomeCard,
                            const SizedBox(height: 12),
                            expenseCard,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: incomeCard),
                          const SizedBox(width: 12),
                          Expanded(child: expenseCard),
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 12),

                  // ── Savings Rate ──
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141C2E),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: Colors.white.withValues(alpha: 0.06)),
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final details = Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Savings Rate',
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              income > 0
                                  ? '${((balance / income) * 100).toStringAsFixed(1)}%'
                                  : '—',
                              style: const TextStyle(
                                color: AppColors.gold,
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                fontFamily: 'NotoSansBengali',
                              ),
                            ),
                            Text(
                              'Balance: ${_fmtShort(balance)}',
                              style: const TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        );
                        const gem = Text('💎', style: TextStyle(fontSize: 44));
                        if (constraints.maxWidth < 380) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              details,
                              const Align(
                                alignment: Alignment.centerRight,
                                child: gem,
                              ),
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: details),
                            gem,
                          ],
                        );
                      },
                    ),
                  ),

                  const SizedBox(height: 16),

                  // ── Pie Chart ──
                  if (expByCategory.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141C2E),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.06)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Spending Breakdown',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              fontFamily: 'NotoSansBengali',
                            )),
                          const SizedBox(height: 20),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final legend = Wrap(
                                spacing: 12,
                                runSpacing: 8,
                                children: expByCategory.entries
                                    .toList()
                                    .asMap()
                                    .entries
                                    .map((e) {
                                  final idx = e.key;
                                  final entry = e.value;
                                  return Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: _pieColors[
                                              idx % _pieColors.length],
                                          borderRadius:
                                              BorderRadius.circular(2),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxWidth:
                                              constraints.maxWidth - 36,
                                        ),
                                        child: Text(
                                          entry.key,
                                          overflow: TextOverflow.ellipsis,
                                          maxLines: 2,
                                          style: const TextStyle(
                                            color: AppColors.textMuted,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                }).toList(),
                              );
                              final chart = SizedBox(
                                height: 200,
                                child: PieChart(PieChartData(
                                  sectionsSpace: 3,
                                  centerSpaceRadius: 44,
                                  sections: expByCategory.entries
                                      .toList()
                                      .asMap()
                                      .entries
                                      .map((e) {
                                    final idx = e.key;
                                    final entry = e.value;
                                    final pct = expense > 0
                                        ? (entry.value / expense * 100)
                                        : 0.0;
                                    return PieChartSectionData(
                                      color: _pieColors[
                                          idx % _pieColors.length],
                                      value: entry.value,
                                      title:
                                          '${pct.toStringAsFixed(0)}%',
                                      radius: 52,
                                      titleStyle: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    );
                                  }).toList(),
                                )),
                              );
                              if (constraints.maxWidth < 380) {
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    chart,
                                    const SizedBox(height: 12),
                                    legend,
                                  ],
                                );
                              }
                              return Row(
                                children: [
                                  Expanded(child: chart),
                                  const SizedBox(width: 12),
                                  Expanded(child: legend),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),

                    // ── Category Bar List ──
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141C2E),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.06)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Category Details',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              fontFamily: 'NotoSansBengali',
                            )),
                          const SizedBox(height: 16),
                          ...expByCategory.entries
                              .toList()
                              .asMap()
                              .entries
                              .map((e) {
                            final idx = e.key;
                            final entry = e.value;
                            final pct = expense > 0
                                ? entry.value / expense
                                : 0.0;
                            final color =
                                _pieColors[idx % _pieColors.length];
                            return Padding(
                              padding:
                                  const EdgeInsets.only(bottom: 14),
                              child: Column(children: [
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    final amount = Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          _fmtShort(entry.value),
                                          style: TextStyle(
                                            color: color,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            fontFamily: 'NotoSansBengali',
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          '${(pct * 100).toStringAsFixed(0)}%',
                                          style: const TextStyle(
                                            color: AppColors.textMuted,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    );
                                    final category = Text(
                                      entry.key,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: AppColors.textPrimary,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    );
                                    if (constraints.maxWidth < 340) {
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          category,
                                          const SizedBox(height: 4),
                                          amount,
                                        ],
                                      );
                                    }
                                    return Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(child: category),
                                        const SizedBox(width: 8),
                                        amount,
                                      ],
                                    );
                                  },
                                ),
                                const SizedBox(height: 6),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(3),
                                  child: LinearProgressIndicator(
                                    value: pct,
                                    minHeight: 5,
                                    backgroundColor:
                                        Colors.white.withValues(alpha: 0.06),
                                    valueColor:
                                        AlwaysStoppedAnimation(color),
                                  ),
                                ),
                              ]),
                            );
                          }),
                        ],
                      ),
                    ),
                  ],

                  if (expByCategory.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(32),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Center(
                        child: Column(children: [
                          Text('📊', style: TextStyle(fontSize: 40)),
                          SizedBox(height: 12),
                          Text('কোনো খরচ নেই',
                            style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 14)),
                        ]),
                      ),
                    ),

                  const SizedBox(height: 40),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SummaryBox extends StatelessWidget {
  final String label, value, arrow;
  final Color color;
  final Gradient gradient;

  const _SummaryBox({
    required this.label, required this.value,
    required this.color, required this.gradient,
    required this.arrow,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF141C2E),
          border: Border.all(color: color.withValues(alpha: 0.2)),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    gradient: gradient,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    arrow,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    softWrap: true,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(value,
              style: TextStyle(
                color: color, fontSize: 22,
                fontWeight: FontWeight.w800, fontFamily: 'NotoSansBengali',
              )),
          ],
        ),
      );
  }
}
