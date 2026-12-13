import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../state/app_services.dart';

/// 扫码登录确认页（手机端）。
///
/// 扫描电脑端二维码后进入：展示正在登录的电脑设备与登录地，
/// 确认按钮 3 秒倒计时结束后才可点击，取消随时可用并返回首页。
class QrLoginConfirmPage extends StatefulWidget {
  const QrLoginConfirmPage({super.key, required this.ticket});

  final String ticket;

  @override
  State<QrLoginConfirmPage> createState() => _QrLoginConfirmPageState();
}

class _QrLoginConfirmPageState extends State<QrLoginConfirmPage> {
  static const Color _tipColor = Color(0xFFBFBFBF);

  String deviceName = '';
  String location = '';
  bool _loadingInfo = true;
  bool _submitting = false;
  String? _error;
  int _countdown = 3;
  Timer? _ticker;

  bool get _canConfirm => _countdown <= 0 && !_submitting;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_countdown > 0) setState(() => _countdown -= 1);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadInfo());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _loadInfo() async {
    try {
      final services = context.read<AppServices>();
      final data = await services.api.get(
        '/client/auth/qr/info',
        query: {'ticket': widget.ticket},
      );
      final map = data is Map<String, dynamic> ? data : const <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        deviceName = (map['deviceName'] ?? '').toString();
        location = (map['location'] ?? '').toString();
        _loadingInfo = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingInfo = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _confirm() async {
    if (!_canConfirm) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final services = context.read<AppServices>();
      await services.api.post('/client/auth/qr/confirm', data: {'ticket': widget.ticket});
      if (!mounted) return;
      _ticker?.cancel();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已确认登录，电脑端即将进入')),
      );
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (mounted) context.go('/');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = '确认登录失败：$error';
      });
    }
  }

  void _cancel() {
    _ticker?.cancel();
    context.go('/');
  }

  @override
  Widget build(BuildContext context) {
    final confirmText = _countdown > 0 ? '确认（$_countdown秒）' : '确认';
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned(
              left: 8,
              top: 6,
              child: IconButton(
                tooltip: '返回',
                onPressed: _cancel,
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
              ),
            ),
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(
                        child: Text(
                          '扫码登录',
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Center(
                        child: Image.asset(
                          'assets/images/logo.png',
                          width: 92,
                          height: 92,
                          filterQuality: FilterQuality.medium,
                        ),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        '您正在登录 KK 远程，请点击下方确定按钮进行登陆。',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, height: 1.6, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 20),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          children: [
                            _InfoRow(
                              label: '设备名称',
                              value: _loadingInfo ? '读取中…' : (deviceName.isEmpty ? '未知设备' : deviceName),
                            ),
                            const SizedBox(height: 12),
                            _InfoRow(
                              label: '登录地',
                              value: _loadingInfo ? '读取中…' : (location.isEmpty ? '未知位置' : location),
                            ),
                          ],
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12, color: AppColors.danger),
                        ),
                      ],
                      const SizedBox(height: 18),
                      const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.error_outline_rounded, size: 16, color: _tipColor),
                          SizedBox(width: 6),
                          Text(
                            '若非本人操作，请点击取消登陆',
                            style: TextStyle(fontSize: 12, color: _tipColor),
                          ),
                        ],
                      ),
                      const SizedBox(height: 26),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _submitting ? null : _cancel,
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(46),
                                side: BorderSide(color: AppColors.border),
                                foregroundColor: AppColors.textSecondary,
                              ),
                              child: const Text('取消'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              onPressed: _canConfirm ? _confirm : null,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(46),
                                backgroundColor: AppColors.primary,
                                disabledBackgroundColor: const Color(0xFFE5E7EB),
                                disabledForegroundColor: Colors.white,
                              ),
                              child: Text(confirmText),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 68,
          child: Text(
            label,
            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}
