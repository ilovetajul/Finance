import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';
import '../../../app/theme.dart';
import '../../../core/app_log.dart';
import '../../../data/local/image_storage.dart';
import '../../../data/security/lock_timeout.dart';
import '../../../data/security/pin_service.dart';
import '../../providers/security_provider.dart';

class UserProfile {
  final String name;
  final String phone;
  final String? photoPath;
  final bool pinEnabled;
  const UserProfile({
    this.name = '',
    this.phone = '',
    this.photoPath,
    this.pinEnabled = false,
  });
  UserProfile copyWith({String? name, String? phone, String? photoPath, bool? pinEnabled}) {
    return UserProfile(
      name: name ?? this.name,
      phone: phone ?? this.phone,
      photoPath: photoPath ?? this.photoPath,
      pinEnabled: pinEnabled ?? this.pinEnabled,
    );
  }
}

class ProfileNotifier extends StateNotifier<UserProfile> {
  ProfileNotifier(this._ref) : super(const UserProfile()) { reload(); }

  final Ref _ref;
  PinService get _pins => _ref.read(pinServiceProvider);

  Future<void> reload() async {
    final p = await SharedPreferences.getInstance();
    final enabled = await _pins.isEnabled(); // same 'pin_enabled' flag as before
    if (!mounted) return;
    state = UserProfile(
      name: p.getString('user_name') ?? '',
      phone: p.getString('user_phone') ?? '',
      photoPath: p.getString('user_photo'),
      pinEnabled: enabled,
    );
  }

  Future<void> save({required String name, required String phone}) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('user_name', name);
    await p.setString('user_phone', phone);
    state = state.copyWith(name: name, phone: phone);
  }

  Future<void> savePhoto(String path) async {
    final savedPath = await ImageStorage.persist(path, folder: 'profile');
    final p = await SharedPreferences.getInstance();
    await p.setString('user_photo', savedPath);
    state = state.copyWith(photoPath: savedPath);
  }

  /// Stores a salted hash in secure storage (never the PIN itself).
  /// Throws [PinException] (with a user-safe message) if it could not be saved;
  /// in that case the PIN lock stays exactly as it was.
  Future<void> savePin(String pin) async {
    await _pins.setPin(pin);
    if (!mounted) return;
    state = state.copyWith(pinEnabled: true);
    await _ref.read(lockSettingsProvider.notifier).reload();
  }

  Future<void> disablePin({required String currentPin}) async {
    await _pins.disable(currentPin: currentPin);
    if (!mounted) return;
    state = state.copyWith(pinEnabled: false);
    await _ref.read(lockSettingsProvider.notifier).reload();
  }

  Future<bool> verifyPin(String pin) async =>
      (await _pins.verify(pin)).isOk;

  Future<bool> isPinEnabled() => _pins.isEnabled();
}

final profileProvider = StateNotifierProvider<ProfileNotifier, UserProfile>(
    (ref) => ProfileNotifier(ref));

// The app lock (AppLockLayer) and PIN entry screen live in
// lib/presentation/screens/lock/app_lock_layer.dart.

// Profile Screen
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});
  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  late TextEditingController _nameCtrl;
  late TextEditingController _phoneCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final p = ref.read(profileProvider);
    _nameCtrl = TextEditingController(text: p.name);
    _phoneCtrl = TextEditingController(text: p.phone);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final picker = ImagePicker();
    final img = await picker.pickImage(source: ImageSource.gallery, maxWidth: 400, maxHeight: 400, imageQuality: 80);
    if (img != null) {
      await ref.read(profileProvider.notifier).savePhoto(img.path);
    }
  }

  Future<void> _saveProfile() async {
    setState(() => _saving = true);
    await ref.read(profileProvider.notifier).save(name: _nameCtrl.text.trim(), phone: _phoneCtrl.text.trim());
    setState(() => _saving = false);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        backgroundColor: AppColors.teal, behavior: SnackBarBehavior.floating,
        content: Row(children: [
          Text('✅ ', style: TextStyle(fontSize: 16)),
          Text('Profile save হয়েছে!', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        ]),
      ));
    }
  }

  void _showPinSetup() {
    final p = ref.read(profileProvider);
    if (p.pinEnabled) {
      _showDisablePinDialog();
    } else {
      _showStep1();
    }
  }

  void _showStep1() {
    showDialog(
      context: context, barrierDismissible: false,
      builder: (_) => _PinDialog(
        title: '🔐 নতুন PIN দাও', subtitle: '৪ সংখ্যার PIN লেখো',
        onComplete: (pin1) {
          Navigator.pop(context);
          Future.delayed(const Duration(milliseconds: 200), () => _showStep2(pin1));
        },
        onCancel: () => Navigator.pop(context),
      ),
    );
  }

  void _showStep2(String pin1) {
    showDialog(
      context: context, barrierDismissible: false,
      builder: (_) => _PinDialog(
        title: '🔐 PIN নিশ্চিত করো', subtitle: 'আবার একই PIN দাও',
        onComplete: (pin2) async {
          Navigator.pop(context);
          if (pin1 == pin2) {
            try {
              await ref.read(profileProvider.notifier).savePin(pin1);
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                backgroundColor: AppColors.teal, behavior: SnackBarBehavior.floating,
                content: Text('✅ PIN চালু হয়েছে!', style: TextStyle(color: Colors.white)),
              ));
            } on PinException catch (e) {
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                backgroundColor: AppColors.rose, behavior: SnackBarBehavior.floating,
                content: Text('❌ ${e.userMessage}', style: const TextStyle(color: Colors.white)),
              ));
            } catch (e, st) {
              appLog('Profile.savePin', e, st);
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                backgroundColor: AppColors.rose, behavior: SnackBarBehavior.floating,
                content: Text('❌ PIN সেভ করা যায়নি। আবার চেষ্টা করুন।', style: TextStyle(color: Colors.white)),
              ));
            }
          } else {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              backgroundColor: AppColors.rose, behavior: SnackBarBehavior.floating,
              content: Text('❌ PIN মিলেনি! আবার চেষ্টা করো', style: TextStyle(color: Colors.white)),
            ));
            Future.delayed(const Duration(milliseconds: 300), () => _showStep1());
          }
        },
        onCancel: () => Navigator.pop(context),
      ),
    );
  }

  Future<void> _showDisablePinDialog() async {
    final pinCtrl = TextEditingController();
    final currentPin = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF141C2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('PIN বন্ধ করবে?',
            style: TextStyle(color: AppColors.textPrimary, fontFamily: 'NotoSansBengali', fontWeight: FontWeight.w700)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('নিরাপত্তার জন্য বর্তমান ৪ সংখ্যার PIN দিতে হবে।',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
            const SizedBox(height: 12),
            TextField(
              controller: pinCtrl,
              autofocus: true,
              obscureText: true,
              maxLength: 4,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: AppColors.textPrimary, letterSpacing: 8),
              decoration: const InputDecoration(hintText: 'বর্তমান PIN'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('বাতিল', style: TextStyle(color: AppColors.textMuted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, pinCtrl.text.trim()),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.rose, foregroundColor: Colors.white),
            child: const Text('যাচাই করে বন্ধ করো'),
          ),
        ],
      ),
    );
    pinCtrl.dispose();
    if (currentPin == null || !mounted) return;


    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(profileProvider.notifier).disablePin(currentPin: currentPin);
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(
        backgroundColor: AppColors.rose,
        behavior: SnackBarBehavior.floating,
        content: Text('PIN বন্ধ হয়েছে', style: TextStyle(color: Colors.white)),
      ));
    } on PinException catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        backgroundColor: AppColors.rose,
        behavior: SnackBarBehavior.floating,
        content: Text(e.userMessage, style: const TextStyle(color: Colors.white)),
      ));
    } catch (e, st) {
      appLog('Profile.disablePin', e, st);
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(
        backgroundColor: AppColors.rose,
        behavior: SnackBarBehavior.floating,
        content: Text('PIN বন্ধ করা যায়নি। আবার চেষ্টা করুন।', style: TextStyle(color: Colors.white)),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider);
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        title: const Text('Profile & Security',
            style: TextStyle(color: AppColors.textPrimary, fontFamily: 'NotoSansBengali', fontWeight: FontWeight.w700, fontSize: 18)),
        leading: IconButton(onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_ios_rounded, color: AppColors.textPrimary)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Column(children: [
            GestureDetector(
              onTap: _pickPhoto,
              child: Stack(children: [
                profile.photoPath != null
                    ? CircleAvatar(radius: 56, backgroundImage: FileImage(File(profile.photoPath!)))
                    : Container(
                        width: 112, height: 112,
                        decoration: BoxDecoration(
                          gradient: AppColors.gradGold, shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: AppColors.gold.withValues(alpha: 0.3), blurRadius: 20)],
                        ),
                        child: const Icon(Icons.person_rounded, color: Colors.white, size: 56),
                      ),
                Positioned(bottom: 0, right: 0,
                  child: Container(width: 32, height: 32,
                    decoration: BoxDecoration(gradient: AppColors.gradTeal, shape: BoxShape.circle,
                      border: Border.all(color: AppColors.bg, width: 2)),
                    child: const Icon(Icons.camera_alt_rounded, color: Colors.white, size: 16))),
              ]),
            ),
            const SizedBox(height: 8),
            const Text('ছবি বদলাতে ট্যাপ করো', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
          ])),
          const SizedBox(height: 28),
          const Text('তোমার নাম', style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          TextField(
            controller: _nameCtrl,
            style: const TextStyle(color: AppColors.textPrimary, fontSize: 15),
            decoration: InputDecoration(
              hintText: 'নাম লেখো', hintStyle: const TextStyle(color: AppColors.textDim),
              prefixIcon: const Icon(Icons.person_outline_rounded, color: AppColors.gold, size: 20),
              filled: true, fillColor: Colors.white.withValues(alpha: 0.04),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.gold, width: 1.5)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
          ),
          const SizedBox(height: 16),
          const Text('মোবাইল নম্বর', style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          TextField(
            controller: _phoneCtrl, keyboardType: TextInputType.phone,
            style: const TextStyle(color: AppColors.textPrimary, fontSize: 15),
            decoration: InputDecoration(
              hintText: '০১XXXXXXXXX', hintStyle: const TextStyle(color: AppColors.textDim),
              prefixIcon: const Icon(Icons.phone_outlined, color: AppColors.teal, size: 20),
              filled: true, fillColor: Colors.white.withValues(alpha: 0.04),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.teal, width: 1.5)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
          ),
          const SizedBox(height: 24),
          GestureDetector(
            onTap: _saving ? null : _saveProfile,
            child: Container(
              width: double.infinity, height: 52,
              decoration: BoxDecoration(
                gradient: AppColors.gradGold, borderRadius: BorderRadius.circular(14),
                boxShadow: [BoxShadow(color: AppColors.gold.withValues(alpha: 0.3), blurRadius: 16, offset: const Offset(0, 4))],
              ),
              alignment: Alignment.center,
              child: _saving
                  ? const CircularProgressIndicator(color: Colors.white, strokeWidth: 2)
                  : const Text('Profile সেভ করো',
                      style: TextStyle(color: Color(0xFF0A0E1A), fontSize: 15, fontWeight: FontWeight.w800, fontFamily: 'NotoSansBengali')),
            ),
          ),
          const SizedBox(height: 32),
          const Divider(color: Colors.white12),
          const SizedBox(height: 24),
          const Text('নিরাপত্তা', style: TextStyle(color: AppColors.textPrimary, fontSize: 16, fontWeight: FontWeight.w800, fontFamily: 'NotoSansBengali')),
          const SizedBox(height: 4),
          const Text('PIN দিয়ে অ্যাপ লক করো', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: _showPinSetup,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF141C2E), borderRadius: BorderRadius.circular(18),
                border: Border.all(color: profile.pinEnabled ? AppColors.teal.withValues(alpha: 0.3) : Colors.white.withValues(alpha: 0.06)),
              ),
              child: Row(children: [
                Container(width: 48, height: 48,
                  decoration: BoxDecoration(
                    color: profile.pinEnabled ? AppColors.teal.withValues(alpha: 0.15) : Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(14)),
                  child: Center(child: Text(profile.pinEnabled ? '🔐' : '🔓', style: const TextStyle(fontSize: 22)))),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('PIN Lock', style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w700)),
                  Text(profile.pinEnabled ? 'চালু আছে — ট্যাপ করে বন্ধ করো' : 'বন্ধ — ট্যাপ করে PIN সেট করো',
                    style: TextStyle(color: profile.pinEnabled ? AppColors.teal : AppColors.textMuted, fontSize: 12)),
                ])),
                Switch(value: profile.pinEnabled, onChanged: (_) => _showPinSetup(), activeThumbColor: AppColors.teal),
              ]),
            ),
          ),
          if (profile.pinEnabled) ...[
            const SizedBox(height: 12),
            const _LockTimeoutCard(),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.gold.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.gold.withValues(alpha: 0.15))),
            child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('💡', style: TextStyle(fontSize: 16)),
              SizedBox(width: 10),
              Expanded(child: Text(
                'PIN সেট করতে: প্রথমে ৪ সংখ্যার PIN দাও → নিশ্চিত করার জন্য আবার একই PIN দাও। দুটো মিললে PIN চালু হবে।',
                style: TextStyle(color: AppColors.textMuted, fontSize: 12, height: 1.5))),
            ]),
          ),
          const SizedBox(height: 40),
        ]),
      ),
    );
  }
}

class _PinDialog extends StatefulWidget {
  final String title;
  final String subtitle;
  final Function(String) onComplete;
  final VoidCallback onCancel;
  const _PinDialog({required this.title, required this.subtitle, required this.onComplete, required this.onCancel});
  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  String _pin = '';

  void _add(String d) {
    if (_pin.length >= 4) return;
    setState(() => _pin += d);
    if (_pin.length == 4) {
      Future.delayed(const Duration(milliseconds: 300), () => widget.onComplete(_pin));
    }
  }

  void _back() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Widget _btn(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(width: 56, height: 56,
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(14)),
        alignment: Alignment.center,
        child: Text(label, style: const TextStyle(color: AppColors.textPrimary, fontSize: 20, fontWeight: FontWeight.w700))),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF141C2E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(widget.title, style: const TextStyle(color: AppColors.textPrimary, fontFamily: 'NotoSansBengali', fontWeight: FontWeight.w700, fontSize: 16)),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(widget.subtitle, style: const TextStyle(color: AppColors.textMuted, fontSize: 13)),
        const SizedBox(height: 20),
        Row(mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(4, (i) => Container(
            margin: const EdgeInsets.symmetric(horizontal: 8), width: 14, height: 14,
            decoration: BoxDecoration(shape: BoxShape.circle,
              color: i < _pin.length ? AppColors.gold : Colors.white.withValues(alpha: 0.2))))),
        const SizedBox(height: 24),
        Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.center,
            children: ['1','2','3'].map((d) => Padding(padding: const EdgeInsets.all(4), child: _btn(d, () => _add(d)))).toList()),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center,
            children: ['4','5','6'].map((d) => Padding(padding: const EdgeInsets.all(4), child: _btn(d, () => _add(d)))).toList()),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center,
            children: ['7','8','9'].map((d) => Padding(padding: const EdgeInsets.all(4), child: _btn(d, () => _add(d)))).toList()),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const SizedBox(width: 64),
            Padding(padding: const EdgeInsets.all(4), child: _btn('0', () => _add('0'))),
            Padding(padding: const EdgeInsets.all(4),
              child: GestureDetector(onTap: _back,
                child: Container(width: 56, height: 56,
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(14)),
                  child: const Icon(Icons.backspace_outlined, color: AppColors.textMuted, size: 20)))),
          ]),
        ]),
      ]),
      actions: [
        TextButton(onPressed: widget.onCancel, child: const Text('বাতিল', style: TextStyle(color: AppColors.textMuted))),
      ],
    );
  }
}

// ── Lock timeout selector ────────────────────────────────────────────────────
class _LockTimeoutCard extends ConsumerWidget {
  const _LockTimeoutCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(lockSettingsProvider).timeout;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF141C2E), borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('কখন আবার লক হবে', style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
          current == LockTimeout.never
              ? 'ব্যাকগ্রাউন্ড থেকে ফিরলে লক হবে না — শুধু অ্যাপ নতুন করে চালু করলে PIN লাগবে।'
              : current == LockTimeout.immediately
                  ? 'অ্যাপ ছেড়ে গিয়ে ফিরলেই PIN লাগবে।'
                  : 'অ্যাপ ছেড়ে ${current.label} বা বেশি সময় পরে ফিরলে PIN লাগবে।',
          style: const TextStyle(color: AppColors.textMuted, fontSize: 12, height: 1.5)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in LockTimeout.values)
            GestureDetector(
              onTap: () async {
                try {
                  await ref.read(lockSettingsProvider.notifier).setTimeout(t);
                } catch (e, st) {
                  appLog('Profile.setTimeout', e, st);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('সেটিং সেভ করা যায়নি। আবার চেষ্টা করুন।')));
                  }
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  color: t == current ? AppColors.teal.withValues(alpha: 0.18) : Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: t == current ? AppColors.teal : Colors.white.withValues(alpha: 0.08)),
                ),
                child: Text(t.label, style: TextStyle(
                  color: t == current ? AppColors.teal : AppColors.textMuted,
                  fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ),
        ]),
      ]),
    );
  }
}
