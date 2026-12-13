import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/download_paths.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json_utils.dart';
import '../../../state/app_services.dart';
import '../../../widgets/app_dialogs.dart';
import '../../../widgets/brand_logo.dart';
import '../../../widgets/settings_widgets.dart';
import '../../../widgets/mobile_page.dart';
import '../../../data/protocol_texts.dart';
import 'web_page.dart';

class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String _version = AppConstants.appVersion;
  String _currentVersion = AppConstants.appVersion;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((info) {
      if (!mounted) return;
      setState(() {
        _currentVersion = info.version;
        _version = '${info.version} (${info.buildNumber})';
      });
    });
  }

  int _compareVersion(String a, String b) {
    List<int> parse(String value) {
      return value
          .split('+')
          .first
          .split('.')
          .map((part) => int.tryParse(part) ?? 0)
          .toList();
    }

    final left = parse(a);
    final right = parse(b);
    for (var i = 0; i < 3; i++) {
      final x = i < left.length ? left[i] : 0;
      final y = i < right.length ? right[i] : 0;
      if (x != y) return x.compareTo(y);
    }
    return 0;
  }

  Future<void> _checkUpdate() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      final platform = Platform.isIOS ? 'ios' : 'android';
      final services = context.read<AppServices>();
      final data = asMap(await services.api.get(
        '/client/versions/latest',
        query: {'platform': platform, 'version': _currentVersion},
      ));
      if (!mounted) return;
      final version = asString(data['version']);
      if (version.isEmpty || _compareVersion(version, _currentVersion) <= 0) {
        await showInfoDialog(context, title: '检查更新', content: '当前已是最新版本。');
        return;
      }
      final downloadUrl = asString(data['downloadUrl']);
      if (downloadUrl.isEmpty) {
        await showInfoDialog(
          context,
          title: '检查更新',
          content: '服务端暂未提供 $version 的安装包，请稍后再试。',
        );
        return;
      }
      await _downloadUpdate(version: version, url: downloadUrl);
    } catch (e) {
      if (mounted) _showSnack('检查更新失败：$e');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// 后台自动下载最新安装包，遵守「不展示下载链接」的要求，进度与结果都在应用内反馈。
  Future<void> _downloadUpdate({required String version, required String url}) async {
    final services = context.read<AppServices>();
    final dir = await resolveDownloadDirectory(configured: services.settings.downloadDir);
    final segments = Uri.parse(url).pathSegments;
    final fileName = segments.isEmpty
        ? 'KKRemote-$version.${Platform.isIOS ? 'ipa' : 'apk'}'
        : segments.last;
    final savePath = p.join(dir.path, fileName);

    final progress = ValueNotifier<double>(0);
    final receivedBytes = ValueNotifier<int>(0);
    final totalBytes = ValueNotifier<int>(0);
    final cancelToken = CancelToken();
    var cancelled = false;
    var dialogClosed = false;

    if (!mounted) return;
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => _UpdateDownloadDialog(
        version: version,
        progress: progress,
        receivedBytes: receivedBytes,
        totalBytes: totalBytes,
        onCancel: () {
          cancelled = true;
          dialogClosed = true;
          cancelToken.cancel('user_cancelled');
          Navigator.of(dialogContext).pop();
        },
      ),
    ));

    try {
      await services.api.download(
        url,
        savePath,
        cancelToken: cancelToken,
        onProgress: (received, total) {
          receivedBytes.value = received;
          totalBytes.value = total;
          if (total > 0) progress.value = (received / total).clamp(0, 1).toDouble();
        },
      );
    } catch (e) {
      if (!dialogClosed) {
        dialogClosed = true;
        _closeTopDialog();
      }
      if (!mounted) return;
      if (cancelled) {
        _showSnack('已取消下载');
        return;
      }
      try {
        final partial = File(savePath);
        if (await partial.exists()) await partial.delete();
      } catch (_) {}
      _showSnack('安装包下载失败：$e');
      return;
    }
    if (!dialogClosed) {
      dialogClosed = true;
      _closeTopDialog();
    }
    if (!mounted || cancelled) return;
    progress.value = 1;
    await _showDownloadedDialog(version: version, path: savePath);
  }

  void _closeTopDialog() {
    if (!mounted) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    if (navigator.canPop()) navigator.pop();
  }

  Future<void> _showDownloadedDialog({required String version, required String path}) async {
    final services = context.read<AppServices>();
    var size = 0;
    try {
      size = await File(path).length();
    } catch (_) {}
    if (!mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('下载完成 · $version'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '安装包已保存（${Formatters.bytes(size)}）：',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 6),
            SelectableText(path, style: const TextStyle(fontSize: 11)),
            const SizedBox(height: 10),
            Text(
              Platform.isAndroid
                  ? '点击「立即安装」调起系统安装器；若提示禁止安装，请在系统设置中允许 KK远程 安装未知应用。'
                  : '未签名 IPA 无法在手机上直接安装，可导出到「文件」后连接电脑用 AltStore / Sideloadly 安装。',
              style: const TextStyle(fontSize: 11, color: AppColors.textTertiary, height: 1.5),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('稍后'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(
              Platform.isAndroid ? 'install' : 'share',
            ),
            child: Text(Platform.isAndroid ? '立即安装' : '导出安装包'),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'install') {
      final ok = await services.native.installApk(path);
      if (!ok && mounted) {
        _showSnack('未获得安装权限，请在系统设置中允许安装未知应用后重试');
      }
    } else if (action == 'share') {
      try {
        // iPad/iOS 的分享面板必须给出锚点矩形，否则会报
        // “sharePositionOrigin argument must be set / must be non-zero”。
        await Share.shareXFiles(
          [XFile(path)],
          text: 'KK远程 $version 安装包',
          sharePositionOrigin: _shareOriginRect(),
        );
      } catch (e) {
        if (mounted) _showSnack('导出失败：$e');
      }
    }
  }

  /// 计算分享面板锚点：优先用当前页面矩形，取不到时退回屏幕中心的小矩形。
  Rect _shareOriginRect() {
    final object = context.findRenderObject();
    if (object is RenderBox && object.hasSize) {
      final size = object.size;
      if (size.width > 0 && size.height > 0) {
        return object.localToGlobal(Offset.zero) & size;
      }
    }
    final screen = MediaQuery.of(context).size;
    if (screen.width <= 0 || screen.height <= 0) {
      return const Rect.fromLTWH(0, 0, 1, 1);
    }
    return Rect.fromCenter(
      center: Offset(screen.width / 2, screen.height / 2),
      width: 2,
      height: 2,
    );
  }

  static const Map<String, String> _protocolPaths = {
    'user': '/terms',
    'privacy': '/privacy',
    'children': '/children-privacy',
    'third_party': '/third-party',
  };

  Future<void> _showProtocol(String type) async {
    // 在 App 内新开页面，用内嵌 WebView 打开官网对应协议链接（不跳外部浏览器）。
    final path = _protocolPaths[type] ?? '/privacy';
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WebPage(
          title: ProtocolTexts.titleOf(type),
          url: '${AppConstants.officialSite}$path',
        ),
      ),
    );
  }

  Future<void> _copyOfficialSite() async {
    await Clipboard.setData(const ClipboardData(text: AppConstants.officialSite));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('官网地址已复制')),
    );
  }

  Future<void> _openOfficialSite() async {
    final ok = await launchUrl(
      Uri.parse(AppConstants.officialSite),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法打开浏览器，请复制官网地址后手动访问')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return MobilePage(
      title: '关于',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          const SizedBox(height: 12),
          const Center(child: BrandLogo(size: 84, subtitle: '安全、流畅的跨端远程控制')),
          const SizedBox(height: 18),
          Center(
            child: Text(
              '版本 $_version',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ),
          const SizedBox(height: 20),
          SettingsGroup(
            children: [
              SettingsTile(
                title: '检查更新',
                subtitle: _checking ? '正在检查…' : '自动下载并安装最新版本，无需手动下载',
                leading: const IconBadge(icon: Icons.system_update_alt_rounded),
                trailing: _checking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : null,
                onTap: _checking ? null : _checkUpdate,
              ),
              SettingsTile(
                title: '官方网站',
                subtitle: AppConstants.officialSite,
                leading: const IconBadge(icon: Icons.public_rounded),
                trailing: IconButton(
                  tooltip: '复制官网地址',
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  onPressed: _copyOfficialSite,
                ),
                onTap: _openOfficialSite,
              ),
              SettingsTile(
                title: '用户协议',
                leading: const IconBadge(icon: Icons.description_outlined),
                onTap: () => _showProtocol('user'),
              ),
              SettingsTile(
                title: '隐私政策',
                leading: const IconBadge(icon: Icons.privacy_tip_outlined),
                onTap: () => _showProtocol('privacy'),
              ),
              SettingsTile(
                title: '儿童隐私政策',
                leading: const IconBadge(icon: Icons.child_care_outlined),
                onTap: () => _showProtocol('children'),
              ),
              SettingsTile(
                title: '第三方服务共享清单',
                leading: const IconBadge(icon: Icons.handshake_outlined),
                onTap: () => _showProtocol('third_party'),
                showDivider: false,
              ),
            ],
          ),
          const SizedBox(height: 24),
          const Center(
            child: Text(
              '© 2026 KK远程 · 保留所有权利',
              style: TextStyle(fontSize: 10, color: AppColors.textTertiary),
            ),
          ),

        ],
      ),
    );
  }
}

/// 安装包下载进度弹窗：百分比、已下载/总大小与取消入口。
class _UpdateDownloadDialog extends StatelessWidget {
  const _UpdateDownloadDialog({
    required this.version,
    required this.progress,
    required this.receivedBytes,
    required this.totalBytes,
    required this.onCancel,
  });

  final String version;
  final ValueNotifier<double> progress;
  final ValueNotifier<int> receivedBytes;
  final ValueNotifier<int> totalBytes;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text('正在下载 $version'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ValueListenableBuilder<double>(
              valueListenable: progress,
              builder: (context, value, _) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: value <= 0 ? null : value,
                        minHeight: 8,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${(value * 100).toStringAsFixed(0)}%'
                      ' · ${Formatters.bytes(receivedBytes.value)}'
                      '${totalBytes.value > 0 ? ' / ${Formatters.bytes(totalBytes.value)}' : ''}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            const Text(
              '安装包在后台自动下载，请保持网络连接。',
              style: TextStyle(fontSize: 11, color: AppColors.textTertiary),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: onCancel, child: const Text('取消下载')),
        ],
      ),
    );
  }
}
