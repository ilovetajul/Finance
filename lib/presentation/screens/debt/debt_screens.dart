// lib/presentation/screens/debt/debt_screens.dart

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';
import '../../../app/theme.dart';
import '../../../core/app_log.dart';
import '../../../core/money.dart';
import '../../../data/local/database_helper.dart' show PersonDeletionSummary;
import '../../providers/debt_provider.dart';
import '../../../domain/models/debt_model.dart';
 
class _DebtLoadingState extends StatelessWidget {
  final String message;
  const _DebtLoadingState({required this.message});

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(
              color: AppColors.gold,
              strokeWidth: 2.5,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textMuted),
            ),
          ],
        ),
      );
}

class _DebtErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _DebtErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                color: AppColors.rose,
                size: 40,
              ),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textPrimary),
              ),
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('আবার চেষ্টা করুন'),
              ),
            ],
          ),
        ),
      );
}

class _DebtRetryBanner extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _DebtRetryBanner({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.rose.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.rose.withValues(alpha: 0.2)),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              color: AppColors.rose,
              size: 18,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11,
                ),
              ),
            ),
            TextButton(
              onPressed: onRetry,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
}


// ══════════════════════════════════════════════════════════════════
// 1.  DEBT MANAGEMENT SCREEN  (person list)
// ══════════════════════════════════════════════════════════════════
class _DebtSummaryAmount extends StatelessWidget {
  final String label;
  final double amount;
  final Color color;
  const _DebtSummaryAmount({
    required this.label,
    required this.amount,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '৳${amount.toStringAsFixed(0)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 19,
              fontWeight: FontWeight.w800,
              fontFamily: 'NotoSansBengali',
            ),
          ),
        ],
      );
}

class DebtManagementScreen extends ConsumerWidget {
  const DebtManagementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final persons = ref.watch(debtPersonsProvider);
    final personsLoadStatus = ref.watch(debtPersonsLoadStatusProvider);
    final debtLoadStatus = ref.watch(debtTransactionsLoadStatusProvider);
    final totalReceivable = ref.watch(totalReceivableProvider);
    final totalPayable = ref.watch(totalPayableProvider);

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_rounded, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'দেনা-পাওনা',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontFamily: 'NotoSansBengali',
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'ব্যক্তি যোগ করুন',
        onPressed: () => _addPersonDialog(context, ref),
        backgroundColor: AppColors.gold,
        child: const Icon(Icons.person_add_rounded, color: Color(0xFF0A0E1A)),
      ),
      body: Column(
        children: [
          // ── Summary card ──────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF1E3A5F), Color(0xFF0D1B3E)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.gold.withValues(alpha: 0.2)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'সার্বিক হিসাব',
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (debtLoadStatus == DebtLoadStatus.loading)
                          const Row(
                            children: [
                              SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  color: AppColors.gold,
                                  strokeWidth: 2,
                                ),
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'দেনা-পাওনার হিসাব লোড হচ্ছে…',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          )
                        else if (debtLoadStatus == DebtLoadStatus.error)
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'হিসাব লোড করা যায়নি।',
                                  style: TextStyle(
                                    color: AppColors.rose,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () => ref
                                    .read(debtTransactionsProvider.notifier)
                                    .reload(),
                                child: const Text('Retry'),
                              ),
                            ],
                          )
                        else
                          Wrap(
                            spacing: 18,
                            runSpacing: 8,
                            children: [
                              _DebtSummaryAmount(
                                label: 'পাওনা',
                                amount: totalReceivable,
                                color: AppColors.teal,
                              ),
                              _DebtSummaryAmount(
                                label: 'দেনা',
                                amount: totalPayable,
                                color: AppColors.rose,
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.gold.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Text('🤝', style: TextStyle(fontSize: 28)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),

          // ── Person list ───────────────────────────────────────
          Expanded(
            child: persons.isEmpty
                ? personsLoadStatus == DebtLoadStatus.loading
                    ? const _DebtLoadingState(
                        message: 'ব্যক্তির তালিকা লোড হচ্ছে…',
                      )
                    : personsLoadStatus == DebtLoadStatus.error
                        ? _DebtErrorState(
                            message: 'ব্যক্তির তালিকা লোড করা যায়নি।',
                            onRetry: () =>
                                ref.read(debtPersonsProvider.notifier).reload(),
                          )
                        : const Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('🤝', style: TextStyle(fontSize: 56)),
                                SizedBox(height: 16),
                                Text(
                                  'কোনো মানুষ নেই',
                                  style: TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 15,
                                  ),
                                ),
                                SizedBox(height: 8),
                                Text(
                                  '+ বাটন চাপো',
                                  style: TextStyle(
                                    color: AppColors.gold,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          )
                : Column(
                    children: [
                      if (personsLoadStatus == DebtLoadStatus.loading)
                        const LinearProgressIndicator(
                          minHeight: 2,
                          color: AppColors.gold,
                          backgroundColor: AppColors.surface,
                        ),
                      if (personsLoadStatus == DebtLoadStatus.error)
                        _DebtRetryBanner(
                          message: 'ব্যক্তির তালিকা আপডেট করা যায়নি।',
                          onRetry: () =>
                              ref.read(debtPersonsProvider.notifier).reload(),
                        ),
                      Expanded(
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
                          itemCount: persons.length,
                          itemBuilder: (context, i) {
                            final person = persons[i];
                            final net = ref.watch(personNetProvider(person.id));
                            return Semantics(
                              button: true,
                              label: '${person.name}, ${net.abs().toStringAsFixed(0)} টাকা, ${net > 0 ? 'পাওনা' : net < 0 ? 'দেনা' : 'সমান'}',
                              hint: 'হিসাব দেখতে ট্যাপ করুন। সম্পাদনা করতে পেন্সিল বাটন চাপুন। আর্কাইভ করতে চেপে ধরে রাখুন।',
                              child: GestureDetector(
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        PersonLedgerScreen(person: person),
                                  ),
                                ),
                                onLongPress: () =>
                                    _deletePersonDialog(context, ref, person),
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF141C2E),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.06),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      person.imagePath != null
                                          ? CircleAvatar(
                                              radius: 26,
                                              backgroundImage:
                                                  FileImage(File(person.imagePath!)),
                                            )
                                          : CircleAvatar(
                                              radius: 26,
                                              backgroundColor: AppColors.purple
                                                  .withValues(alpha: 0.2),
                                              child: Text(
                                                person.name.isNotEmpty
                                                    ? person.name[0].toUpperCase()
                                                    : '?',
                                                style: const TextStyle(
                                                  color: AppColors.purple,
                                                  fontSize: 20,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              person.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: AppColors.textPrimary,
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            if (person.phone.isNotEmpty)
                                              Text(
                                                person.phone,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: AppColors.textMuted,
                                                  fontSize: 12,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            net == 0
                                                ? 'সমান'
                                                : net > 0
                                                    ? 'পাওনা'
                                                    : 'দেনা',
                                            style: TextStyle(
                                              color: net >= 0
                                                  ? AppColors.teal
                                                  : AppColors.rose,
                                              fontSize: 11,
                                            ),
                                          ),
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              maxWidth: 112,
                                            ),
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: Alignment.centerRight,
                                              child: Text(
                                                '৳${net.abs().toStringAsFixed(0)}',
                                                style: TextStyle(
                                                  color: net >= 0
                                                      ? AppColors.teal
                                                      : AppColors.rose,
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w800,
                                                  fontFamily: 'NotoSansBengali',
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(width: 8),
                                      IconButton(
                                        tooltip: 'ব্যক্তির তথ্য সম্পাদনা',
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(
                                          minWidth: 32,
                                          minHeight: 32,
                                        ),
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () =>
                                            _editPersonDialog(context, ref, person),
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          color: AppColors.gold,
                                          size: 20,
                                        ),
                                      ),
                                      const Icon(
                                        Icons.chevron_right_rounded,
                                        color: AppColors.textDim,
                                        size: 18,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  // ── Add person dialog ─────────────────────────────────────────
  void _addPersonDialog(BuildContext context, WidgetRef ref) {
    final nameCtrl  = TextEditingController();
    final phoneCtrl = TextEditingController();
    String? imagePath;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx2, setS) {
            return AlertDialog(
              backgroundColor: const Color(0xFF141C2E),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: const Text(
                'নতুন মানুষ যোগ করো',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontFamily: 'NotoSansBengali',
                  fontWeight: FontWeight.w700,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Photo
                    GestureDetector(
                      onTap: () async {
                        final img = await ImagePicker().pickImage(
                          source: ImageSource.gallery,
                          maxWidth: 300,
                          maxHeight: 300,
                          imageQuality: 80,
                        );
                        if (img != null) setS(() => imagePath = img.path);
                      },
                      child: Center(
                        child: imagePath != null
                            ? CircleAvatar(
                                radius: 36,
                                backgroundImage: FileImage(File(imagePath!)),
                              )
                            : Container(
                                width: 72,
                                height: 72,
                                decoration: BoxDecoration(
                                  color: AppColors.purple.withValues(alpha: 0.15),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppColors.purple.withValues(alpha: 0.3),
                                    width: 2,
                                  ),
                                ),
                                child: const Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.add_a_photo_rounded,
                                      color: AppColors.purple,
                                      size: 22,
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      'ছবি',
                                      style: TextStyle(
                                        color: AppColors.purple,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _field(nameCtrl, 'নাম', Icons.person_outline_rounded, AppColors.gold),
                    const SizedBox(height: 12),
                    _field(
                      phoneCtrl,
                      'মোবাইল নম্বর',
                      Icons.phone_outlined,
                      AppColors.teal,
                      phone: true,
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx2),
                  child: const Text(
                    'বাতিল',
                    style: TextStyle(color: AppColors.textMuted),
                  ),
                ),
                ElevatedButton(
                  onPressed: () async {
                    if (nameCtrl.text.trim().isEmpty) return;
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      await ref.read(debtPersonsProvider.notifier).addPerson(
                        DebtPerson(
                          id: const Uuid().v4(),
                          name: nameCtrl.text.trim(),
                          phone: phoneCtrl.text.trim(),
                          imagePath: imagePath,
                        ),
                      );
                      if (ctx2.mounted) Navigator.pop(ctx2);
                    } catch (e, st) {
                      appLog('addPerson', e, st);
                      messenger.showSnackBar(const SnackBar(
                        content: Text('সেভ করা যায়নি। আবার চেষ্টা করুন।'),
                      ));
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.gold,
                    foregroundColor: const Color(0xFF0A0E1A),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'যোগ করো',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ── Edit person dialog ─────────────────────────────────────────
  // Keep the stable person ID so all existing debt transactions remain linked.
  void _editPersonDialog(
      BuildContext context, WidgetRef ref, DebtPerson person) {
    final nameCtrl = TextEditingController(text: person.name);
    final phoneCtrl = TextEditingController(text: person.phone);
    String? imagePath = person.imagePath;
    bool saving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setS) => AlertDialog(
          backgroundColor: const Color(0xFF141C2E),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text(
            'ব্যক্তির তথ্য সম্পাদনা',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontFamily: 'NotoSansBengali',
              fontWeight: FontWeight.w700,
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: saving ? null : () async {
                    final img = await ImagePicker().pickImage(
                      source: ImageSource.gallery,
                      maxWidth: 300,
                      maxHeight: 300,
                      imageQuality: 80,
                    );
                    if (img != null && ctx2.mounted) {
                      setS(() => imagePath = img.path);
                    }
                  },
                  child: Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      CircleAvatar(
                        radius: 38,
                        backgroundColor: AppColors.purple.withValues(alpha: 0.15),
                        backgroundImage: imagePath == null
                            ? null
                            : FileImage(File(imagePath!)),
                        child: imagePath == null
                            ? const Icon(Icons.person_outline_rounded,
                                color: AppColors.purple, size: 30)
                            : null,
                      ),
                      Container(
                        padding: const EdgeInsets.all(5),
                        decoration: const BoxDecoration(
                          color: AppColors.gold,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.camera_alt_rounded,
                            color: Color(0xFF0A0E1A), size: 15),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'ছবি পরিবর্তন করতে ছবির ওপর চাপ দিন',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11),
                ),
                const SizedBox(height: 16),
                _field(nameCtrl, 'নাম', Icons.person_outline_rounded,
                    AppColors.gold),
                const SizedBox(height: 12),
                _field(phoneCtrl, 'মোবাইল নম্বর', Icons.phone_outlined,
                    AppColors.teal, phone: true),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx2),
              child: const Text('বাতিল',
                  style: TextStyle(color: AppColors.textMuted)),
            ),
            ElevatedButton(
              onPressed: saving ? null : () async {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('নাম লিখুন।')),
                  );
                  return;
                }
                setS(() => saving = true);
                try {
                  await ref.read(debtPersonsProvider.notifier).updatePerson(
                    DebtPerson(
                      id: person.id,
                      name: name,
                      phone: phoneCtrl.text.trim(),
                      imagePath: imagePath,
                    ),
                  );
                  if (ctx2.mounted) Navigator.pop(ctx2);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('ব্যক্তির তথ্য আপডেট হয়েছে।')),
                    );
                  }
                } catch (e, st) {
                  appLog('editPerson', e, st);
                  if (ctx2.mounted) setS(() => saving = false);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('আপডেট করা যায়নি। আবার চেষ্টা করুন।')),
                    );
                  }
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.gold,
                foregroundColor: const Color(0xFF0A0E1A),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('সেভ করুন',
                      style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    ).then((_) {
      nameCtrl.dispose();
      phoneCtrl.dispose();
    });
  }

  // ── Delete person dialog ──────────────────────────────────────
  // Shows the retained history and balance before the person is archived.
  Future<void> _deletePersonDialog(
      BuildContext context, WidgetRef ref, DebtPerson person) async {
    final notifier = ref.read(debtPersonsProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    PersonDeletionSummary summary;
    try {
      summary = await notifier.deletionSummary(person.id);
    } catch (e, st) {
      appLog('deletePersonDialog.summary', e, st);
      messenger.showSnackBar(const SnackBar(
        content: Text('তথ্য লোড করা যায়নি। আবার চেষ্টা করুন।'),
      ));
      return;
    }
    if (!context.mounted) return;

    final balance = summary.balance;
    final balanceText = balance == 0
        ? 'বর্তমানে কোনো বাকি নেই'
        : balance > 0
            ? 'তার কাছে আপনার পাওনা ${Money.format(balance)}'
            : 'আপনার দেনা ${Money.format(-balance)}';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: const Color(0xFF141C2E),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text(
            'Archive করবেন?',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontFamily: 'NotoSansBengali',
              fontWeight: FontWeight.w700,
            ),
          ),
          content: Text(
            '"${person.name}"-এর ${summary.debtTransactionCount}টি লেনদেন আছে। '
            '$balanceText।\n\n'
            '${person.name} এবং তার সব লেনদেন স্থায়ীভাবে মুছে যাবে।'
            '${summary.linkedLedgerCount > 0 ? "\nমূল ব্যালেন্সে যুক্ত হওয়া ${summary.linkedLedgerCount}টি এন্ট্রিও মুছবে।" : ""}',
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 13,
              height: 1.5,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text(
                'বাতিল',
                style: TextStyle(color: AppColors.textMuted),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.rose,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text('Archive'),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return;

    try {
      await notifier.deletePerson(person.id);
      messenger.showSnackBar(SnackBar(
        content: Text('"${person.name}" আর্কাইভ হয়েছে। পুরোনো হিসাব সংরক্ষিত আছে।'),
      ));
    } catch (e, st) {
      appLog('deletePersonDialog.delete', e, st);
      messenger.showSnackBar(const SnackBar(
        content: Text('মোছা যায়নি। আপনার ডেটা অপরিবর্তিত আছে।'),
      ));
    }
  }

  // ── Input field helper ────────────────────────────────────────
  static Widget _field(
    TextEditingController ctrl,
    String hint,
    IconData icon,
    Color color, {
    bool phone = false,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: phone ? TextInputType.phone : TextInputType.name,
      style: const TextStyle(color: AppColors.textPrimary, fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: AppColors.textDim, fontSize: 13),
        prefixIcon: Icon(icon, color: color, size: 20),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.06),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: color, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// 2.  PERSON LEDGER SCREEN
// ══════════════════════════════════════════════════════════════════
class PersonLedgerScreen extends ConsumerWidget {
  final DebtPerson person;
  const PersonLedgerScreen({super.key, required this.person});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(debtTransactionsProvider);
    final debtLoadStatus = ref.watch(debtTransactionsLoadStatusProvider);
    final txs = ref.read(debtTransactionsProvider.notifier).forPerson(person.id);
    final net = ref.watch(personNetProvider(person.id));

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_rounded, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Row(
          children: [
            person.imagePath != null
                ? CircleAvatar(
                    radius: 16,
                    backgroundImage: FileImage(File(person.imagePath!)),
                  )
                : CircleAvatar(
                    radius: 16,
                    backgroundColor: AppColors.purple.withValues(alpha: 0.2),
                    child: Text(
                      person.name.isNotEmpty ? person.name[0].toUpperCase() : '?',
                      style: const TextStyle(
                        color: AppColors.purple,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
            const SizedBox(width: 10),
            Text(
              person.name,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontFamily: 'NotoSansBengali',
                fontWeight: FontWeight.w700,
                fontSize: 17,
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addEntrySheet(context, ref),
        backgroundColor: AppColors.gold,
        foregroundColor: const Color(0xFF0A0E1A),
        icon: const Icon(Icons.add_rounded),
        label: const Text('লেনদেন যোগ', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: Column(
        children: [
          // ── Net card ──────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.all(16),
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: net >= 0
                    ? AppColors.teal.withValues(alpha: 0.1)
                    : AppColors.rose.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: net >= 0
                      ? AppColors.teal.withValues(alpha: 0.3)
                      : AppColors.rose.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (txs.isEmpty &&
                            debtLoadStatus == DebtLoadStatus.loading)
                          const Text(
                            'লেনদেন লোড হচ্ছে…',
                            style: TextStyle(color: AppColors.textMuted),
                          )
                        else if (txs.isEmpty &&
                            debtLoadStatus == DebtLoadStatus.error)
                          TextButton(
                            onPressed: () => ref
                                .read(debtTransactionsProvider.notifier)
                                .reload(),
                            child: const Text('হিসাব লোড হয়নি · Retry'),
                          )
                        else ...[
                          Text(
                            net > 0
                                ? '${person.name} এর কাছে পাওনা'
                                : net < 0
                                    ? '${person.name} কে দেনা'
                                    : 'হিসাব সমান',
                            style: TextStyle(
                              color: net >= 0 ? AppColors.teal : AppColors.rose,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '৳${net.abs().toStringAsFixed(0)}',
                              style: TextStyle(
                                color: net >= 0 ? AppColors.teal : AppColors.rose,
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                                fontFamily: 'NotoSansBengali',
                              ),
                            ),
                          ),
                        ],
                        if (person.phone.isNotEmpty)
                          Text(
                            person.phone,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Text(net >= 0 ? '💵' : '💸', style: const TextStyle(fontSize: 40)),
                ],
              ),
            ),
          ),

          if (txs.isNotEmpty &&
              debtLoadStatus == DebtLoadStatus.loading)
            const LinearProgressIndicator(
              minHeight: 2,
              color: AppColors.gold,
              backgroundColor: AppColors.surface,
            ),
          if (txs.isNotEmpty && debtLoadStatus == DebtLoadStatus.error)
            _DebtRetryBanner(
              message: 'লেনদেন আপডেট করা যায়নি। সর্বশেষ সংরক্ষিত তথ্য দেখানো হচ্ছে।',
              onRetry: () =>
                  ref.read(debtTransactionsProvider.notifier).reload(),
            ),
          // ── Transaction list ───────────────────────────────────
          txs.isEmpty
              ? Expanded(
                  child: debtLoadStatus == DebtLoadStatus.loading
                      ? const _DebtLoadingState(
                          message: 'লেনদেন লোড হচ্ছে…',
                        )
                      : debtLoadStatus == DebtLoadStatus.error
                          ? _DebtErrorState(
                              message: 'লেনদেন লোড করা যায়নি।',
                              onRetry: () => ref
                                  .read(debtTransactionsProvider.notifier)
                                  .reload(),
                            )
                          : const Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('📋', style: TextStyle(fontSize: 48)),
                                  SizedBox(height: 12),
                                  Text(
                                    'কোনো লেনদেন নেই',
                                    style: TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    'নিচে + বাটন চাপো',
                                    style: TextStyle(
                                      color: AppColors.textDim,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                )
              : Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 80),
                    itemCount: txs.length,
                    itemBuilder: (context, i) {
                      final tx = txs[i];
                      final isGave = tx.type == DebtType.gave;
                      return Dismissible(
                        key: Key(tx.id),
                        direction: DismissDirection.endToStart,
                        // ── Confirm before delete ──────────────
                        confirmDismiss: (direction) async {
                          final result = await showDialog<bool>(
                            context: context,
                            builder: (dCtx) {
                              return AlertDialog(
                                backgroundColor: const Color(0xFF141C2E),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                title: const Text(
                                  'Delete করবে?',
                                  style: TextStyle(
                                    color: AppColors.textPrimary,
                                    fontFamily: 'NotoSansBengali',
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                content: Text(
                                  '"${tx.note}" — ৳${tx.amount.toStringAsFixed(0)}',
                                  style: const TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 13,
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(dCtx, false),
                                    child: const Text(
                                      'না',
                                      style: TextStyle(
                                        color: AppColors.textMuted,
                                        fontSize: 15,
                                      ),
                                    ),
                                  ),
                                  ElevatedButton(
                                    onPressed: () => Navigator.pop(dCtx, true),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.rose,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    child: const Text('হ্যাঁ, Delete'),
                                  ),
                                ],
                              );
                            },
                          );
                          return result ?? false;
                        },
                        onDismissed: (direction) {
                          ref
                              .read(debtTransactionsProvider.notifier)
                              .delete(tx.id)
                              .catchError((Object e, StackTrace st) {
                            appLog('deleteDebtTransaction', e, st);
                          });
                        },
                        background: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: AppColors.rose,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 20),
                          child: const Icon(
                            Icons.delete_rounded,
                            color: Colors.white,
                          ),
                        ),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFF141C2E),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.06),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: isGave
                                      ? AppColors.rose.withValues(alpha: 0.15)
                                      : AppColors.teal.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(13),
                                  border: Border.all(
                                    color: isGave
                                        ? AppColors.rose.withValues(alpha: 0.3)
                                        : AppColors.teal.withValues(alpha: 0.3),
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    isGave ? '↑' : '↓',
                                    style: TextStyle(
                                      color: isGave ? AppColors.rose : AppColors.teal,
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      tx.note,
                                      style: const TextStyle(
                                        color: AppColors.textPrimary,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      '${isGave ? 'দিয়েছি' : 'পেয়েছি'} · '
                                      '${tx.date.day}/${tx.date.month}/${tx.date.year}',
                                      style: TextStyle(
                                        color: isGave
                                            ? AppColors.rose.withValues(alpha: 0.8)
                                            : AppColors.teal.withValues(alpha: 0.8),
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                '${isGave ? '-' : '+'}৳${tx.amount.toStringAsFixed(0)}',
                                style: TextStyle(
                                  color: isGave ? AppColors.rose : AppColors.teal,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  fontFamily: 'NotoSansBengali',
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
        ],
      ),
    );
  }

  // ── Add entry bottom sheet ────────────────────────────────────
  void _addEntrySheet(BuildContext context, WidgetRef ref) {
    final amountCtrl = TextEditingController();
    final noteCtrl   = TextEditingController();
    DebtType selectedType = DebtType.gave;
    // Debt principal is mirrored into the main balance by default.
    bool affectMain = true;
    bool saving = false;
    DateTime date   = DateTime.now();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx2, setS) {
            return Container(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(sheetCtx2).viewInsets.bottom,
              ),
              decoration: const BoxDecoration(
                color: Color(0xFF141C2E),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Handle bar
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'লেনদেন যোগ করো',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        fontFamily: 'NotoSansBengali',
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Type toggle
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [DebtType.gave, DebtType.received].map((t) {
                          final isSel   = selectedType == t;
                          final isGave  = t == DebtType.gave;
                          return Expanded(
                            child: GestureDetector(
                              onTap: () => setS(() => selectedType = t),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                decoration: BoxDecoration(
                                  gradient: isSel
                                      ? (isGave ? AppColors.gradRose : AppColors.gradTeal)
                                      : null,
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  isGave ? '↑ আমি দিয়েছি' : '↓ আমি পেয়েছি',
                                  style: TextStyle(
                                    color: isSel ? Colors.white : AppColors.textMuted,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Amount
                    TextField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        fontFamily: 'NotoSansBengali',
                      ),
                      decoration: InputDecoration(
                        hintText: '০.০০',
                        hintStyle: const TextStyle(
                          color: AppColors.textDim,
                          fontSize: 20,
                          fontFamily: 'NotoSansBengali',
                        ),
                        prefixText: '৳ ',
                        prefixStyle: const TextStyle(
                          color: AppColors.gold,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.04),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: AppColors.gold,
                            width: 1.5,
                          ),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Note
                    TextField(
                      controller: noteCtrl,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14,
                      ),
                      decoration: InputDecoration(
                        hintText: 'কারণ লেখো (ঐচ্ছিক)',
                        hintStyle: const TextStyle(
                          color: AppColors.textDim,
                          fontSize: 13,
                        ),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.04),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: AppColors.gold,
                            width: 1.5,
                          ),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Date picker
                    GestureDetector(
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: sheetCtx2,
                          initialDate: date,
                          firstDate: DateTime(2020),
                          lastDate: DateTime.now(),
                          builder: (c, child) {
                            return Theme(
                              data: ThemeData.dark().copyWith(
                                colorScheme: const ColorScheme.dark(
                                  primary: AppColors.gold,
                                ),
                              ),
                              child: child!,
                            );
                          },
                        );
                        if (picked != null) setS(() => date = picked);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.calendar_today_rounded,
                              color: AppColors.gold,
                              size: 16,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${date.day}/${date.month}/${date.year}',
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Affect main balance toggle
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: affectMain
                            ? AppColors.gold.withValues(alpha: 0.08)
                            : Colors.white.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: affectMain
                              ? AppColors.gold.withValues(alpha: 0.3)
                              : Colors.white.withValues(alpha: 0.06),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  selectedType == DebtType.gave
                                      ? '💸 মূল ব্যালেন্স থেকে কাটবে?'
                                      : '💰 মূল ব্যালেন্সে যোগ হবে?',
                                  style: const TextStyle(
                                    color: AppColors.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  selectedType == DebtType.gave
                                      ? 'চালু করলে Expense যোগ হবে'
                                      : 'চালু করলে Income যোগ হবে',
                                  style: const TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: affectMain,
                            onChanged: (v) => setS(() => affectMain = v),
                            activeThumbColor: AppColors.gold,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Save button
                    GestureDetector(
                      onTap: () async {
                        if (saving) return;
                        final parsed = Money.parse(amountCtrl.text);
                        if (!parsed.isValid) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(parsed.error!)),
                          );
                          return;
                        }
                        final amount = parsed.value!;
                        final note = noteCtrl.text.trim().isNotEmpty
                            ? noteCtrl.text.trim()
                            : (selectedType == DebtType.gave
                                ? '${person.name} কে দিয়েছি'
                                : '${person.name} থেকে পেয়েছি');
                        final messenger = ScaffoldMessenger.of(context);
                        setS(() => saving = true);
                        try {
                          await ref.read(debtTransactionsProvider.notifier).add(
                            DebtTransaction(
                              id: const Uuid().v4(),
                              personId: person.id,
                              amount: amount,
                              type: selectedType,
                              date: date,
                              note: note,
                            ),
                            affectMain: affectMain,
                          );
                        } catch (e, st) {
                          appLog('addDebtTransaction', e, st);
                          setS(() => saving = false);
                          messenger.showSnackBar(const SnackBar(
                            content: Text('সেভ করা যায়নি। আপনার ডেটা অপরিবর্তিত আছে।'),
                          ));
                          return;
                        }

                        Navigator.pop(sheetCtx2);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: AppColors.teal,
                            behavior: SnackBarBehavior.floating,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            content: Text(
                              '✅ লেনদেন যোগ হয়েছে'
                              '${affectMain ? " (মূল ব্যালেন্সেও)" : ""}!',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        );
                      },
                      child: Container(
                        width: double.infinity,
                        height: 52,
                        decoration: BoxDecoration(
                          gradient: AppColors.gradGold,
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.gold.withValues(alpha: 0.35),
                              blurRadius: 16,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: const Text(
                          'সেভ করো',
                          style: TextStyle(
                            color: Color(0xFF0A0E1A),
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            fontFamily: 'NotoSansBengali',
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
