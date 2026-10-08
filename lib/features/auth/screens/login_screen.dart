import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/network/app_exception.dart';
import '../../../core/network/dio_provider.dart';
import '../providers/auth_providers.dart';

/// Driver sign-in. Accounts are created by the store, so there is no sign-up and no "forgot password" flow here:
/// the screen tells the driver to ask the store. After a successful sign-in the router moves on by itself.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  bool _showPassword = false;

  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    await ref.read(authControllerProvider.notifier).login(identifier: _identifier.text, password: _password.text);
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final submitting = auth.isLoading;
    final error = auth.hasError ? messageOf(auth.error!) : null;
    // Why the driver was sent back here (for example "phiên đăng nhập đã hết hạn").
    final notice = ref.watch(sessionManagerProvider).message;

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(14)),
                  child: const Icon(Icons.local_shipping_outlined, color: AppColors.primary, size: 30),
                ),
                const SizedBox(height: 20),
                Text('Đăng nhập tài xế', style: AppTextStyles.h1),
                const SizedBox(height: 6),
                Text(
                  'Dùng tài khoản do cửa hàng cấp',
                  style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 24),
                if (notice != null && error == null) ...[
                  _Banner(text: notice, color: AppColors.statusWarning, background: AppColors.statusWarningSurface),
                  const SizedBox(height: 16),
                ],
                Text('EMAIL HOẶC SỐ ĐIỆN THOẠI', style: AppTextStyles.labelSmall),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _identifier,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.username],
                  decoration: const InputDecoration(hintText: 'Nhập email hoặc số điện thoại'),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Vui lòng nhập email hoặc số điện thoại' : null,
                ),
                const SizedBox(height: 16),
                Text('MẬT KHẨU', style: AppTextStyles.labelSmall),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _password,
                  obscureText: !_showPassword,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.password],
                  onFieldSubmitted: (_) => submitting ? null : _submit(),
                  decoration: InputDecoration(
                    hintText: 'Nhập mật khẩu',
                    suffixIcon: IconButton(
                      icon: Icon(
                        _showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                        color: AppColors.textMuted,
                        size: 20,
                      ),
                      onPressed: () => setState(() => _showPassword = !_showPassword),
                    ),
                  ),
                  validator: (v) => (v == null || v.isEmpty) ? 'Vui lòng nhập mật khẩu' : null,
                ),
                const SizedBox(height: 8),
                Text(
                  'Quên mật khẩu? Vui lòng liên hệ cửa hàng để được cấp lại.',
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
                ),
                if (error != null) ...[
                  const SizedBox(height: 16),
                  _Banner(text: error, color: AppColors.statusError, background: AppColors.statusErrorSurface),
                ],
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: submitting ? null : _submit,
                  child: submitting
                      ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Text('Đăng nhập'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.color, required this.background});

  final String text;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(8)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: color, size: 16),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: AppTextStyles.bodySmall.copyWith(color: color))),
        ],
      ),
    );
  }
}
