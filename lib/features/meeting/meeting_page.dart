import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../state/app_services.dart';
import '../../widgets/mobile_page.dart';
import 'meeting_sharer_controller.dart';

/// 会议屏幕共享页：发起共享、配置分享链接、查看在线观众。
class MeetingSharePage extends StatefulWidget {
  const MeetingSharePage({super.key});

  @override
  State<MeetingSharePage> createState() => _MeetingSharePageState();
}

class _MeetingSharePageState extends State<MeetingSharePage> {
  late final MeetingSharerController _controller;
  final TextEditingController _passwordController = TextEditingController();

  int _expireMinutes = 60;
  int _maxViewers = 10;
  bool _turnFallback = true;
  bool _readOnly = true;

  static const _expireOptions = <int, String>{
    15: '15 分钟',
    60: '1 小时',
    240: '4 小时',
    1440: '24 小时',
  };

  @override
  void initState() {
    super.initState();
    // 共享控制器挂在整个 App 生命周期上：离开本页共享不会中断，回来仍可继续控制。
    _controller = context.read<AppServices>().meetingSharer;
    _controller.addListener(_onChanged);
    _controller.init();
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _passwordController.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _toggleSharing() async {
    if (_controller.sharing) {
      await _controller.stopSharing();
      _toast('已停止屏幕共享');
      return;
    }
    final ok = await _controller.startSharing();
    if (!mounted) return;
    if (ok) {
      _toast('屏幕共享已开始，观众可用浏览器打开链接观看');
    } else if (_controller.error != null) {
      _toast(_controller.error!);
    }
  }

  Future<void> _generateLink() async {
    final password = _passwordController.text.trim();
    if (password.isNotEmpty && password.length < 6) {
      _toast('访问密码至少 6 位');
      return;
    }
    final link = await _controller.createLink(
      expireMinutes: _expireMinutes,
      password: password,
      maxViewers: _maxViewers,
      turnFallback: _turnFallback,
      readOnly: _readOnly,
    );
    if (!mounted) return;
    if (link == null) {
      _toast(_controller.error ?? '生成分享链接失败');
      return;
    }
    await _showLinkDialog(link.url, link.hasPassword);
  }

  Future<void> _showLinkDialog(String url, bool hasPassword) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('分享链接已生成'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '把链接发给对方，用任意浏览器打开即可观看（无需安装 App）。',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.6),
            ),
            const SizedBox(height: 10),
            SelectableText(url, style: const TextStyle(fontSize: 12)),
            if (hasPassword) ...[
              const SizedBox(height: 8),
              const Text(
                '已设置访问密码，请单独告知对方。',
                style: TextStyle(fontSize: 11, color: AppColors.warning),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: url));
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
              _toast('链接已复制');
            },
            child: const Text('复制链接'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return MobilePage(
      title: '会议屏幕共享',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          _statusCard(controller),
          const SizedBox(height: 16),
          _sectionTitle('分享设置'),
          _settingsCard(controller),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: controller.busy ? null : _generateLink,
              icon: controller.busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.link_rounded, size: 18),
              label: Text(controller.busy ? '处理中…' : '生成分享链接'),
            ),
          ),
          const SizedBox(height: 20),
          _sectionTitle('已生成的链接'),
          if (controller.links.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                '还没有分享链接，生成后把链接发给对方即可用浏览器观看。',
                style: TextStyle(fontSize: 12, color: AppColors.textTertiary, height: 1.6),
              ),
            )
          else
            ...controller.links.map((item) => _linkItem(item)),
          const SizedBox(height: 20),
          const Text(
            '观众默认只读观看，只能看到你的屏幕画面，不会加入会议、也看不到其他参会者摄像头。'
            '优先 P2P 直连，打不通时自动走中继。',
            style: TextStyle(fontSize: 11, color: AppColors.textTertiary, height: 1.7),
          ),
        ],
      ),
    );
  }

  Widget _statusCard(MeetingSharerController controller) {
    final sharing = controller.sharing;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: sharing ? AppColors.success : AppColors.textTertiary,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                sharing ? '正在共享屏幕' : '未开始共享',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              Text(
                '在线观众 ${controller.viewers}',
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            controller.roomNo.isEmpty ? '正在创建会议房间…' : '会议房间 ${controller.roomNo}',
            style: const TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: controller.starting ? null : _toggleSharing,
              style: FilledButton.styleFrom(
                backgroundColor: sharing ? AppColors.danger : AppColors.primary,
                minimumSize: const Size.fromHeight(46),
              ),
              icon: Icon(sharing ? Icons.stop_rounded : Icons.screen_share_rounded, size: 19),
              label: Text(
                controller.starting ? '正在启动…' : (sharing ? '停止共享' : '开始屏幕共享'),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          if (controller.error != null) ...[
            const SizedBox(height: 8),
            Text(
              controller.error!,
              style: const TextStyle(fontSize: 11.5, color: AppColors.danger, height: 1.5),
            ),
          ],
          if (sharing) ...[
            const SizedBox(height: 8),
            const Text(
              '离开本页共享不会中断，观众画面保持播放；回到本页可随时停止共享。',
              style: TextStyle(fontSize: 11, color: AppColors.textTertiary, height: 1.5),
            ),
          ],
        ],
      ),
    );
  }

  Widget _settingsCard(MeetingSharerController controller) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('链接有效期', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: _expireOptions.entries.map((entry) {
                    final selected = _expireMinutes == entry.key;
                    return ChoiceChip(
                      label: Text(entry.value, style: const TextStyle(fontSize: 12)),
                      selected: selected,
                      onSelected: (_) => setState(() => _expireMinutes = entry.key),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('访问密码（可选）', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                const SizedBox(height: 8),
                TextField(
                  controller: _passwordController,
                  keyboardType: TextInputType.number,
                  maxLength: 12,
                  decoration: const InputDecoration(
                    isDense: true,
                    counterText: '',
                    border: OutlineInputBorder(),
                    hintText: '留空表示无需密码，填写时至少 6 位',
                    hintStyle: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            value: _turnFallback,
            onChanged: (value) => setState(() => _turnFallback = value),
            title: const Text('允许 TURN 中继兜底', style: TextStyle(fontSize: 13)),
            subtitle: const Text(
              'P2P 打不通时自动走中继，弱网/跨运营商更稳',
              style: TextStyle(fontSize: 11),
            ),
            dense: true,
          ),
          SwitchListTile(
            value: _readOnly,
            onChanged: (value) => setState(() => _readOnly = value),
            title: const Text('仅允许观看（只读）', style: TextStyle(fontSize: 13)),
            subtitle: const Text(
              '关闭后留作后续远程操控能力，当前版本网页端仍只观看',
              style: TextStyle(fontSize: 11),
            ),
            dense: true,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('最大观看人数', style: TextStyle(fontSize: 13)),
                    const Spacer(),
                    Text(
                      '$_maxViewers 人',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
                Slider(
                  value: _maxViewers.toDouble(),
                  min: 1,
                  max: 20,
                  divisions: 19,
                  onChanged: (value) => setState(() => _maxViewers = value.round()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
      ),
    );
  }

  Widget _linkItem(MeetingShareLinkItem item) {
    final expired = item.revoked;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.link_rounded, size: 16, color: AppColors.textSecondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  item.url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: expired ? AppColors.textTertiary : AppColors.textPrimary,
                    decoration: expired ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${expired ? '已撤销' : '有效期至 ${_formatTime(item.expiresAt)}'} · 最多 ${item.maxViewers} 人'
            '${item.hasPassword ? ' · 需要密码' : ''} · 访问 ${item.visits} 次',
            style: const TextStyle(fontSize: 10.5, color: AppColors.textTertiary),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: item.url));
                  _toast('链接已复制');
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('复制', style: TextStyle(fontSize: 12)),
              ),
              const Spacer(),
              TextButton(
                onPressed: expired ? null : () async {
                  await _controller.revokeLink(item.id);
                  _toast('已撤销该链接');
                },
                child: Text(
                  '撤销',
                  style: TextStyle(fontSize: 12, color: expired ? AppColors.textTertiary : AppColors.danger),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _formatTime(String iso) {
    final parsed = DateTime.tryParse(iso)?.toLocal();
    if (parsed == null) return '-';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${parsed.month}-${two(parsed.day)} ${two(parsed.hour)}:${two(parsed.minute)}';
  }
}
