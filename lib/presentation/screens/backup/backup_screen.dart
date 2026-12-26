import 'dart:convert';
// lib/presentation/screens/backup/backup_screen.dart
//
// Google Sign-In → permanent token refresh হয় নিজে থেকে
// Auto-backup: প্রতিদিন একবার app খুললে Drive এ upload

import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../../../app/theme.dart';
import '../../../core/money.dart';
import '../../../core/app_log.dart';
import '../../../data/backup/backup_service.dart';
import '../../../data/backup/drive_backup_service.dart';
import '../../../data/security/secret_store.dart';
import '../../providers/debt_provider.dart';
import '../../providers/transaction_provider.dart';
import '../profile/profile_screen.dart' show profileProvider;
import '../category/category_screen.dart';
import '../../../domain/models/transaction.dart';

// ── Google Sign-In instance ──────────────────────────────────────
const _autoBackupSecretKey = 'financeflow_auto_backup_password_v1';

final _googleSignIn = GoogleSignIn(
  scopes: [
    'email',
    'https://www.googleapis.com/auth/drive.appdata',
  ],
);

// ── Drive transport with the selected account ────────────────────
Future<T> _withDrive<T>(
  GoogleSignInAccount account,
  Future<T> Function(DriveBackupService) action,
) async {
  final String? token;
  try {
    token = (await account.authentication).accessToken;
  } catch (e) {
    logDiagnostic('driveToken', e);
    rethrow;
  }
  if (token == null || token.isEmpty) {
    throw StateError('Drive access token unavailable');
  }
  final client = http.Client();
  try {
    return await action(DriveBackupService(client: client, token: token));
  } finally {
    client.close();
  }
}

// ── Auto-backup (call from HomeShell.initState) ──────────────────
// Every successful upload creates a new snapshot; no existing file is changed.
Future<void> runAutoBackupIfNeeded(WidgetRef ref) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('auto_backup_enabled') != true) return;
    final password = await SecureSecretStore().read(_autoBackupSecretKey);
    if (password == null || password.length < 8) return;
    final today = DateTime.now().toIso8601String().substring(0, 10);
    if (prefs.getString('last_auto_backup') == today) return;
    final account = await _googleSignIn.signInSilently();
    if (account == null) return;
    final service = BackupService();
    if (!await service.hasAnyData()) return;
    final content = await service.buildEncryptedBackupJson(password: password);
    await _withDrive(account, (drive) => drive.upload(content));
    await prefs.setString('last_auto_backup', today);
  } catch (e, st) {
    appLog('runAutoBackupIfNeeded', e, st);
  }
}

// ═══════════════════════════════════════════════════════════════════
// BACKUP SCREEN
// ═══════════════════════════════════════════════════════════════════
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});
  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _busy = false;
  String? _msg;
  GoogleSignInAccount? _account;
  String? _lastAutoBackup;
  bool _autoBackupEnabled = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final account = await _googleSignIn.signInSilently();
      if (!mounted) return;
      setState(() {
        _account = account;
        _lastAutoBackup = prefs.getString('last_auto_backup');
        _autoBackupEnabled = prefs.getBool('auto_backup_enabled') == true;
      });
    } catch (e, st) {
      appLog('BackupScreen.init', e, st);
      if (!mounted) return;
      setState(() {
        _msg = 'Backup status লোড করা যায়নি। আবার চেষ্টা করুন।';
      });
    }
  }

  // ── Sign in ──────────────────────────────────────────────────
  Future<void> _signIn() async {
    setState(() { _busy = true; _msg = null; });
    try {
      final account = await _googleSignIn.signIn();
      setState(() { _account = account; _busy = false; });
      if (account != null) {
        setState(() => _msg = '✅ ${account.email} দিয়ে সংযুক্ত হয়েছে!');
      }
    } catch (e) {
      logDiagnostic('signIn', e); // release-safe: type + error code + sanitised message only
      setState(() {
        _busy = false;
        _msg = '❌ Google লগইন করা যায়নি। আবার চেষ্টা করুন।\n(${describeError(e)})';
      });
    }
  }

  // ── Sign out ─────────────────────────────────────────────────
  Future<void> _signOut() async {
    await _googleSignIn.signOut();
    setState(() { _account = null; _msg = 'Google Drive disconnected।'; });
  }

  // Auto-backup password is stored only in Android Keystore-backed storage.
  Future<void> _setAutoBackup(bool enabled) async {
    if (_busy) return;
    if (!enabled) {
      final prefs = await SharedPreferences.getInstance();
      // Disable first so a secure-storage deletion failure cannot leave
      // automatic uploads enabled.
      await prefs.setBool('auto_backup_enabled', false);
      try {
        await SecureSecretStore().delete(_autoBackupSecretKey);
      } catch (e, st) {
        appLog('autoBackup.disableSecret', e, st);
      }
      if (mounted) setState(() {
        _autoBackupEnabled = false;
        _msg = 'Auto-Backup বন্ধ করা হয়েছে।';
      });
      return;
    }
    if (_account == null) {
      setState(() => _msg = 'Auto-Backup চালুর আগে Google Drive সংযুক্ত করুন।');
      return;
    }
    final password = await _requestBackupPassword(confirm: true);
    if (password == null || !mounted) return;
    try {
      await SecureSecretStore().write(_autoBackupSecretKey, password);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('auto_backup_enabled', true);
      if (!mounted) return;
      setState(() {
        _autoBackupEnabled = true;
        _msg = 'Auto-Backup চালু হয়েছে। Password শুধু ফোনের secure storage-এ রাখা হয়েছে।';
      });
    } catch (e, st) {
      appLog('autoBackup.optIn', e, st);
      if (mounted) setState(() {
        _autoBackupEnabled = false;
        _msg = 'Secure storage-এ password রাখা যায়নি; Auto-Backup চালু হয়নি।';
      });
    }
  }



  // ── Build JSON payload (FULL backup, read straight from SQLite) ──
  Future<String?> _requestBackupPassword({required bool confirm}) async {
    final password = TextEditingController();
    final repeated = TextEditingController();
    String? error;
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(confirm ? 'Backup password তৈরি করুন' : 'Backup password দিন'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('কমপক্ষে ৮ অক্ষরের password ব্যবহার করুন। অন্য ফোনে Restore করতেও একই password লাগবে। এটি হারালে encrypted backup খোলা যাবে না।'),
              const SizedBox(height: 12),
              TextField(controller: password, obscureText: true,
                decoration: const InputDecoration(labelText: 'Backup password')),
              if (confirm) TextField(controller: repeated, obscureText: true,
                decoration: const InputDecoration(labelText: 'আবার লিখুন')),
              if (error != null) Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error!, style: const TextStyle(color: Colors.red))),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('বাতিল')),
            ElevatedButton(onPressed: () {
              if (password.text.length < 8) {
                setDialogState(() => error = 'Password কমপক্ষে ৮ অক্ষরের হতে হবে।');
              } else if (confirm && password.text != repeated.text) {
                setDialogState(() => error = 'দুটি password মিলছে না।');
              } else {
                Navigator.pop(ctx, password.text);
              }
            }, child: const Text('চালিয়ে যান')),
          ],
        ),
      ),
    );
    password.dispose();
    repeated.dispose();
    return result;
  }

  Future<String> _payload(String password) =>
      BackupService().buildEncryptedBackupJson(password: password);

  // ── Drive backup ──────────────────────────────────────────────
  Future<void> _driveBackup() async {
    if (_busy) return;
    final account = _account;
    if (account == null) { await _signIn(); return; }
    setState(() { _busy = true; _msg = null; });
    try {
      final password = await _requestBackupPassword(confirm: true);
      if (password == null || !mounted) return;
      final content = await _payload(password);
      await _withDrive(account, (drive) => drive.upload(content));
      final today = DateTime.now().toIso8601String().substring(0, 10);
      // A preference failure must not invalidate a confirmed cloud upload.
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('last_auto_backup', today);
      } catch (e, st) {
        appLog('driveBackup.lastDate', e, st);
      }
      if (!mounted) return;
      setState(() {
        _lastAutoBackup = today;
        _msg = '✅ নতুন Drive backup তৈরি হয়েছে। পুরোনো backup অপরিবর্তিত।';
      });
    } catch (e, st) {
      appLog('driveBackup', e, st);
      if (mounted) setState(() {
        _msg = '❌ নতুন backup নিশ্চিত করা যায়নি। Drive Restore-এ তালিকা দেখে আবার চেষ্টা করুন।';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── Drive restore ─────────────────────────────────────────────
  Future<void> _driveRestore() async {
    if (_busy) return;
    final account = _account;
    if (account == null) { await _signIn(); return; }
    setState(() { _busy = true; _msg = null; });
    try {
      final files = await _withDrive(account, (drive) => drive.list());
      if (!mounted) return;
      if (files.isEmpty) {
        setState(() => _msg = 'Drive-এ কোনো backup পাওয়া যায়নি।');
        return;
      }
      final selected = await _chooseDriveBackup(files);
      if (selected == null || !mounted) return;
      final content = await _withDrive(account, (drive) => drive.download(selected.id));
      if (!mounted) return;
      // Existing parser, preview, Merge/Replace and emergency backup unchanged.
      await _applyRestore(content);
    } catch (e, st) {
      appLog('driveRestore', e, st);
      if (mounted) setState(() {
        _msg = '❌ Drive থেকে backup পড়া যায়নি। Internet ও Google account পরীক্ষা করুন।';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<DriveBackupFile?> _chooseDriveBackup(List<DriveBackupFile> files) {
    return showDialog<DriveBackupFile>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('কোন backup ফিরিয়ে আনবেন?'),
        content: SizedBox(
          width: double.maxFinite,
          height: 300,
          child: ListView.builder(
            itemCount: files.length,
            itemBuilder: (_, i) {
              final file = files[i];
              final time = file.modifiedAt.toLocal().toString().split('.').first;
              return ListTile(
                title: Text(time),
                subtitle: Text(file.isLegacyName
                    ? 'পুরোনো নামের backup · ${file.name}'
                    : file.name),
                onTap: () => Navigator.pop(ctx, file),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('বাতিল'),
          ),
        ],
      ),
    );
  }

  // ── Local backup ──────────────────────────────────────────────
  Future<void> _localBackup() async {
    if (_busy) return;
    setState(() { _busy = true; _msg = null; });
    try {
      final password = await _requestBackupPassword(confirm: true);
      if (password == null || !mounted) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final payload = await _payload(password);
      final dir = await getApplicationDocumentsDirectory();
      final fname = BackupService.fileName(); // FinanceFlow_Backup_2026-09-30_2015.json
      final file = File('${dir.path}/$fname');
      await file.writeAsString(payload, flush: true);
      try {
        final dl = Directory('/storage/emulated/0/Download/FinanceFlow');
        if (!await dl.exists()) await dl.create(recursive: true);
        await File('${dl.path}/$fname').writeAsString(payload);
      } catch (e, st) { appLog('localBackup.downloadCopy', e, st); }
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], subject: 'FinanceFlow Backup'),
      );
      setState(() { _busy = false; _msg = '✅ Local backup সফল!\n$fname'; });
    } catch (e, st) {
      appLog('localBackup', e, st);
      setState(() { _busy = false; _msg = '❌ Backup করা যায়নি। আবার চেষ্টা করুন।'; });
    }
  }

  // ── Local restore ─────────────────────────────────────────────
  Future<void> _localRestore() async {
    if (_busy) return;
    final result = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (result == null) return;
    final path = result.path;
    if (path == null) {
      setState(() => _msg = '❌ ফাইলটি পড়া যায়নি।');
      return;
    }
    setState(() { _busy = true; _msg = null; });
    try {
      final content = await File(path).readAsString();
      await _applyRestore(content);
    } catch (e, st) {
      appLog('localRestore', e, st);
      setState(() { _busy = false; _msg = '❌ ${Msg.invalid}'; });
    }
  }

  // ── Apply restore ─────────────────────────────────────────────
  // 1 validate (no DB access)  2 choose mode / confirm  3 emergency backup
  // 4 atomic restore  5 refresh every provider.
  Future<void> _applyRestore(String content) async {
    final service = BackupService();
    final ParsedBackup parsed;
    try {
      String? password;
      final root = jsonDecode(content);
      if (root is Map && root['format'] == 'financeflow-encrypted-backup') {
        password = await _requestBackupPassword(confirm: false);
        if (password == null || !mounted) {
          if (mounted) setState(() => _busy = false);
          return;
        }
      }
      parsed = await service.parseBackup(content, password: password);
    } on BackupException catch (e) {
      if (mounted) setState(() { _busy = false; _msg = '❌ ${e.userMessage}'; });
      return;
    }

    if (mounted) setState(() => _busy = false); // dialogs need the UI free
    final mode = await _chooseRestoreMode(parsed);
    if (mode == null || !mounted) return;

    // The service creates an encrypted local emergency snapshot using a
    // random key held in Android secure storage; no extra password prompt.
    setState(() { _busy = true; _msg = null; });
    try {
      final r = await service.restore(parsed, mode);
      ref.invalidate(transactionsProvider);
      ref.invalidate(categoriesProvider);
      ref.invalidate(debtPersonsProvider);
      ref.invalidate(debtTransactionsProvider);
      ref.invalidate(profileProvider);
      if (!mounted) return;
      final head = mode == RestoreMode.replace ? 'Restore সফল!' : 'Merge সফল!';
      final verb = mode == RestoreMode.replace ? 'ফিরে এসেছে' : 'নতুন যোগ হয়েছে';
      setState(() {
        _busy = false;
        _msg = '✅ $head ${r.transactions}টি লেনদেন'
            '${parsed.includesCategories ? ", ${r.categories}টি category" : ""}'
            '${parsed.includesDebt ? ", ${r.persons} জন ব্যক্তি, ${r.debtTransactions}টি দেনা-পাওনা লেনদেন" : ""}'
            ' $verb।\nআগের ডেটার একটি নিরাপত্তা backup রাখা হয়েছে।';
      });
    } on BackupException catch (e) {
      if (mounted) setState(() { _busy = false; _msg = '❌ ${e.userMessage}'; });
    } catch (e, st) {
      appLog('applyRestore', e, st);
      if (mounted) setState(() { _busy = false; _msg = '❌ ${Msg.restoreFailed}'; });
    }
  }

  /// Shows what the file contains and lets the user pick Replace / Merge.
  /// Replace needs a second explicit confirmation.
  Future<RestoreMode?> _chooseRestoreMode(ParsedBackup b) async {
    final summary = StringBuffer()
      ..writeln('${b.transactions.length}টি লেনদেন')
      ..writeln(b.includesCategories ? '${b.categories.length}টি category' : 'Category: এই ফাইলে নেই')
      ..writeln(b.includesDebt
          ? '${b.persons.length} জন ব্যক্তি, ${b.debtTransactions.length}টি দেনা-পাওনা লেনদেন'
          : 'দেনা-পাওনা: এই (পুরনো) ফাইলে নেই। বর্তমান দেনা-পাওনার সঙ্গে '
              'সংযুক্ত লেনদেন থাকলে Replace All বন্ধ থাকবে। Merge ব্যবহার করুন।');

    final pick = await showDialog<RestoreMode>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141C2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Restore করবে?',
          style: TextStyle(color: AppColors.textPrimary,
              fontFamily: 'NotoSansBengali', fontWeight: FontWeight.w700)),
        content: Text(
          '${summary.toString().trim()}\n\n'
          'Merge: শুধু যা নেই তা যোগ হবে, কিছু মুছবে না।\n'
          'Replace All: বর্তমান ডেটা backup দিয়ে বদলে যাবে।',
          style: const TextStyle(color: AppColors.textMuted, fontSize: 13, height: 1.5)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx),
            child: const Text('বাতিল', style: TextStyle(color: AppColors.textMuted))),
          TextButton(onPressed: () => Navigator.pop(ctx, RestoreMode.merge),
            child: const Text('Merge', style: TextStyle(color: AppColors.teal))),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, RestoreMode.replace),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.rose, foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            child: const Text('Replace All')),
        ],
      ),
    );
    if (pick != RestoreMode.replace || !mounted) return pick;

    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141C2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('নিশ্চিত?',
          style: TextStyle(color: AppColors.textPrimary,
              fontFamily: 'NotoSansBengali', fontWeight: FontWeight.w700)),
        content: const Text(
          'This will replace your current FinanceFlow data with the selected backup. '
          'Your current data will first be backed up automatically.\n\n'
          'বর্তমান ডেটা এই backup দিয়ে বদলে যাবে। তার আগে আপনার বর্তমান ডেটার একটি '
          'নিরাপত্তা backup স্বয়ংক্রিয়ভাবে নেওয়া হবে।',
          style: TextStyle(color: AppColors.textMuted, fontSize: 13, height: 1.5)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false),
            child: const Text('বাতিল', style: TextStyle(color: AppColors.textMuted))),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.rose, foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            child: const Text('হ্যাঁ, Replace করো')),
        ],
      ),
    );
    return sure == true ? RestoreMode.replace : null;
  }

  // ── UI ────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final txs  = ref.watch(transactionsProvider)
        .maybeWhen(data: (t) => t, orElse: () => <Transaction>[]);
    final cats = ref.watch(categoriesProvider);
    final totalIncome  = txs
        .where((t) => t.type == TransactionType.income)
.map((t) => t.amount).moneySum();
    final totalExpense = txs
        .where((t) => t.type == TransactionType.expense)
.map((t) => t.amount).moneySum();

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [

              const Text('Backup & Restore',
                style: TextStyle(color: AppColors.textPrimary,
                    fontSize: 24, fontWeight: FontWeight.w800, fontFamily: 'NotoSansBengali')),
              const Text('তোমার ডেটা সুরক্ষিত রাখো',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
              const SizedBox(height: 20),

              // ── Data summary ─────────────────────────────────
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF141C2E),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.06))),
                child: Column(children: [
                  const Text('বর্তমান ডেটা',
                    style: TextStyle(color: AppColors.textPrimary,
                        fontSize: 14, fontWeight: FontWeight.w700, fontFamily: 'NotoSansBengali')),
                  const SizedBox(height: 12),
                  const Divider(color: Colors.white12),
                  const SizedBox(height: 12),
                  Row(children: [
                    _Info(label: 'লেনদেন', value: '${txs.length} টি',   color: AppColors.gold),
                    _Info(label: 'Category', value: '${cats.length} টি', color: AppColors.purple),
                    _Info(label: 'আয়',  value: '৳${totalIncome.toStringAsFixed(0)}',  color: AppColors.teal),
                    _Info(label: 'খরচ', value: '৳${totalExpense.toStringAsFixed(0)}', color: AppColors.rose),
                  ]),
                ])),
              const SizedBox(height: 20),

              // ── Google Drive section ─────────────────────────
              const Row(children: [
                Text('☁️', style: TextStyle(fontSize: 20)),
                SizedBox(width: 8),
                Text('Google Drive Backup',
                  style: TextStyle(color: AppColors.textPrimary,
                      fontSize: 15, fontWeight: FontWeight.w800, fontFamily: 'NotoSansBengali')),
              ]),
              const SizedBox(height: 10),

              // Account card
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _account != null
                      ? AppColors.teal.withValues(alpha: 0.08)
                      : Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _account != null
                        ? AppColors.teal.withValues(alpha: 0.3)
                        : Colors.white.withValues(alpha: 0.1))),
                child: Row(children: [
                  Container(
                    width: 46, height: 46,
                    decoration: BoxDecoration(
                      color: _account != null
                          ? AppColors.teal.withValues(alpha: 0.15)
                          : Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14)),
                    child: Center(child: Text(
                      _account != null ? '✅' : '👤',
                      style: const TextStyle(fontSize: 22)))),
                  const SizedBox(width: 12),
                  Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _account != null
                            ? 'সংযুক্ত আছে'
                            : 'Google Account সংযুক্ত নেই',
                        style: TextStyle(
                          color: _account != null
                              ? AppColors.teal : AppColors.textPrimary,
                          fontSize: 13, fontWeight: FontWeight.w700)),
                      Text(
                        _account != null
                            ? _account!.email
                            : 'নিচের বাটন চাপো',
                        style: const TextStyle(
                            color: AppColors.textMuted, fontSize: 11)),
                      if (_account != null && _lastAutoBackup != null)
                        Text('শেষ auto-backup: $_lastAutoBackup',
                          style: const TextStyle(
                              color: AppColors.teal, fontSize: 11)),
                    ])),
                  if (_account != null)
                    GestureDetector(
                      onTap: _busy ? null : _signOut,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.rose.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.rose.withValues(alpha: 0.3))),
                        child: const Text('Sign Out',
                          style: TextStyle(color: AppColors.rose,
                              fontSize: 11, fontWeight: FontWeight.w700)))),
                ])),
              const SizedBox(height: 10),

              // Auto-backup opt-in. Password is held in secure storage only.
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.purple.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.purple.withValues(alpha: 0.2))),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('🔄', style: TextStyle(fontSize: 14)),
                      SizedBox(width: 8),
                      Expanded(child: Text(
                        'ঐচ্ছিক Auto-Backup প্রতিদিন অ্যাপ খোলার সময় Drive-এ encrypted backup নেবে। '
                        'Password Android secure storage-এ থাকবে; অন্য ফোনে Restore করতে password মনে রাখতে হবে।',
                        style: TextStyle(color: AppColors.purple, fontSize: 11, height: 1.6))),
                    ]),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Encrypted Auto-Backup',
                        style: TextStyle(color: AppColors.textPrimary, fontSize: 13)),
                      subtitle: Text(_autoBackupEnabled ? 'চালু আছে' : 'বন্ধ আছে',
                        style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                      value: _autoBackupEnabled,
                      onChanged: _busy ? null : _setAutoBackup,
                    ),
                  ],
                )),
              const SizedBox(height: 12),

              // Drive buttons
              if (_account == null)
                GestureDetector(
                  onTap: _busy ? null : _signIn,
                  child: Container(
                    width: double.infinity, height: 56,
                    decoration: BoxDecoration(
                      gradient: AppColors.gradGold,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [BoxShadow(
                        color: AppColors.gold.withValues(alpha: 0.35),
                        blurRadius: 16, offset: const Offset(0, 4))]),
                    alignment: Alignment.center,
                    child: _busy
                        ? const CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2)
                        : const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Text('🔑', style: TextStyle(fontSize: 20)),
                            SizedBox(width: 10),
                            Text('Google দিয়ে Sign In করো',
                              style: TextStyle(color: Color(0xFF0A0E1A),
                                  fontSize: 15, fontWeight: FontWeight.w800, fontFamily: 'NotoSansBengali')),
                          ])))
              else
                Row(children: [
                  Expanded(child: _Btn(
                    icon: '☁️', label: 'Drive Backup',
                    sub: 'এখনই upload',
                    grad: AppColors.gradTeal, fg: Colors.white,
                    onTap: _busy ? null : _driveBackup)),
                  const SizedBox(width: 10),
                  Expanded(child: _Btn(
                    icon: '📥', label: 'Drive Restore',
                    sub: 'Backup বেছে নিন',
                    grad: null, fg: AppColors.textPrimary,
                    border: Border.all(color: AppColors.teal.withValues(alpha: 0.35)),
                    onTap: _busy ? null : _driveRestore)),
                ]),

              const SizedBox(height: 24),
              const Divider(color: Colors.white12),
              const SizedBox(height: 16),

              // ── Local backup section ─────────────────────────
              const Row(children: [
                Text('📁', style: TextStyle(fontSize: 18)),
                SizedBox(width: 8),
                Text('Local Backup',
                  style: TextStyle(color: AppColors.textPrimary,
                      fontSize: 15, fontWeight: FontWeight.w800, fontFamily: 'NotoSansBengali')),
              ]),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.teal.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.teal.withValues(alpha: 0.15))),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('ℹ️', style: TextStyle(fontSize: 14)),
                    SizedBox(width: 8),
                    Expanded(child: Text(
                      'লেনদেন + category সহ password-protected encrypted JSON file তৈরি করে। '
                      'অন্য ফোনে Restore করতে একই password লাগবে।',
                      style: TextStyle(color: AppColors.teal,
                          fontSize: 11, height: 1.5))),
                  ])),
              const SizedBox(height: 12),

              Row(children: [
                Expanded(child: _Btn(
                  icon: '📤', label: 'Local Backup', sub: 'JSON share',
                  grad: AppColors.gradGold, fg: const Color(0xFF0A0E1A),
                  onTap: _busy ? null : _localBackup)),
                const SizedBox(width: 10),
                Expanded(child: _Btn(
                  icon: '📂', label: 'Local Restore', sub: 'JSON file',
                  grad: null, fg: AppColors.textPrimary,
                  border: Border.all(color: AppColors.gold.withValues(alpha: 0.3)),
                  onTap: _busy ? null : _localRestore)),
              ]),

              // Loading
              if (_busy) ...[
                const SizedBox(height: 16),
                const Center(child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(width: 20, height: 20,
                      child: CircularProgressIndicator(
                          color: AppColors.gold, strokeWidth: 2)),
                    SizedBox(width: 12),
                    Text('কাজ চলছে...',
                      style: TextStyle(color: AppColors.gold, fontSize: 13)),
                  ])),
              ],

              // Status message
              if (_msg != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _msg!.startsWith('✅')
                        ? AppColors.teal.withValues(alpha: 0.1)
                        : AppColors.rose.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _msg!.startsWith('✅')
                          ? AppColors.teal.withValues(alpha: 0.3)
                          : AppColors.rose.withValues(alpha: 0.3))),
                  child: Text(_msg!,
                    style: TextStyle(
                      color: _msg!.startsWith('✅')
                          ? AppColors.teal : AppColors.rose,
                      fontSize: 13, fontWeight: FontWeight.w600, height: 1.4))),
              ],

              const SizedBox(height: 20),

              // Warning
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.rose.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.rose.withValues(alpha: 0.2))),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('⚠️', style: TextStyle(fontSize: 16)),
                    SizedBox(width: 10),
                    Expanded(child: Text(
                      'Restore করলে বর্তমান সব ডেটা মুছে যাবে। '
                      'আগে Backup করে নাও।',
                      style: TextStyle(color: AppColors.rose,
                          fontSize: 12, height: 1.5))),
                  ])),

              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }
}

class _Btn extends StatelessWidget {
  final String icon, label, sub;
  final Gradient? grad;
  final Color fg;
  final Border? border;
  final VoidCallback? onTap;
  const _Btn({required this.icon, required this.label, required this.sub,
    required this.grad, required this.fg, required this.onTap, this.border});
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      height: 64,
      decoration: BoxDecoration(
        gradient: grad,
        color: grad == null ? const Color(0xFF141C2E) : null,
        borderRadius: BorderRadius.circular(14),
        border: border),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text(icon, style: const TextStyle(fontSize: 20)),
        const SizedBox(width: 8),
        Column(mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(color: fg, fontSize: 13,
                fontWeight: FontWeight.w800, fontFamily: 'NotoSansBengali')),
            Text(sub, style: TextStyle(
                color: fg.withValues(alpha: 0.6), fontSize: 10)),
          ]),
      ])));
}

class _Info extends StatelessWidget {
  final String label, value; final Color color;
  const _Info({required this.label, required this.value, required this.color});
  @override
  Widget build(BuildContext context) => Expanded(child: Column(children: [
    Text(value, style: TextStyle(color: color, fontSize: 13,
        fontWeight: FontWeight.w800, fontFamily: 'NotoSansBengali')),
    Text(label, style: const TextStyle(color: AppColors.textDim, fontSize: 10)),
  ]));
}
