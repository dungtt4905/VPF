import '../../core/theme/app_colors.dart';
import 'package:flutter/material.dart';
import '../../shared/coach_marks/coach_mark_button.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'cubit/auth_cubit.dart';
import '../../core/di/injection.dart';
import '../../core/repositories/auth_repository.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  // Mục tiêu của coach marks.
  final GlobalKey _emailKey = GlobalKey();
  final GlobalKey _passKey = GlobalKey();
  final GlobalKey _loginKey = GlobalKey();
  final GlobalKey _registerKey = GlobalKey();

  final _emailCtrl = TextEditingController(text: "linh.nguyen@email.com");
  final _passCtrl = TextEditingController();

  /// Khác null khi người dùng bị đưa về đây vì hết phiên đăng nhập.
  String? _expiredEmail;

  @override
  void initState() {
    super.initState();
    _loadExpiredSession();
  }

  Future<void> _loadExpiredSession() async {
    final email = await getIt<AuthRepository>().expiredSessionEmail();
    if (email == null || !mounted) return;
    setState(() {
      _expiredEmail = email;
      _emailCtrl.text = email;
    });
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  List<CoachStep> _coachSteps() => [
        CoachStep(
          target: _emailKey, title: 'Email',
          description: 'Nhập email bạn đã đăng ký.',
        ),
        CoachStep(
          target: _passKey, title: 'Mật khẩu',
          description: 'Nhập mật khẩu của tài khoản.',
        ),
        CoachStep(
          target: _loginKey, title: 'Đăng nhập',
          description: 'Đăng nhập để quản lý chi tiêu và ngân sách của bạn.',
        ),
        CoachStep(
          target: _registerKey, title: 'Chưa có tài khoản?',
          description: 'Bấm vào đây để tạo tài khoản mới.',
        ),
      ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Stack(
          children: [
            Center(
          // Cuộn được để không tràn màn hình khi bàn phím mở.
          child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Chào mừng trở lại',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Đăng nhập để quản lý chi tiêu và ngân sách',
                style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
                textAlign: TextAlign.center,
              ),
              if (_expiredEmail != null) ...[
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Phiên đăng nhập đã hết hạn. Đăng nhập lại bằng $_expiredEmail để đồng bộ dữ liệu trên máy. '
                  'Chỉ đổi được tài khoản sau khi dữ liệu này đã đồng bộ.',
                  style: TextStyle(fontSize: 13, color: Colors.orange.shade900),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: AppSpacing.xxl),
              TextField(
                key: _emailKey,
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: 'Email',
                  prefixIcon: const Icon(Icons.email_outlined),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              TextField(
                key: _passKey,
                controller: _passCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'Mật khẩu',
                  prefixIcon: const Icon(Icons.lock_outline),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              BlocConsumer<AuthCubit, AuthState>(
                key: _loginKey,
                listener: (context, state) {
                  if (state is AuthError) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(state.message), backgroundColor: Colors.red));
                  } else if (state is AuthAuthenticated) {
                    context.go('/main');
                  }
                },
                builder: (context, state) {
                  final isLoading = state is AuthLoading;
                  return ElevatedButton(
                    onPressed: isLoading ? null : () {
                      context.read<AuthCubit>().login(_emailCtrl.text.trim(), _passCtrl.text);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                    ),
                    child: isLoading 
                      ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Text('Đăng nhập', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.lg),
              TextButton(
                key: _registerKey,
                onPressed: () => context.go('/register'),
                child: const Text('Don\'t have an account? Register here', style: TextStyle(color: AppColors.primary)),
              ),
            ],
          ),
        ),
        ),
            Positioned(
              top: 8,
              right: 16,
              child: CoachMarkButton(id: 'login', steps: _coachSteps, explainButton: true),
            ),
          ],
        ),
      ),
    );
  }
}
