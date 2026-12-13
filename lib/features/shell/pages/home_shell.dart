import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/platform/notification_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../state/app_services.dart';
import '../../auth/state/auth_provider.dart';
import '../../devices/pages/home_page.dart';
import '../../devices/pages/remote_assist_page.dart';
import '../../settings/pages/settings_page.dart';
import '../../support/state/support_notify_service.dart';
import '../widgets/native_liquid_tab_bar.dart';

/// 登录后的主框架：底部标签栏 + 三个页面。
///
/// iOS 26+ 使用系统原生 Liquid Glass（SwiftUI glassEffect），
/// Android 及其它平台保持普通不透明标签栏，不做任何玻璃/模糊效果。
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _items = [
    _TabItem(icon: Icons.home_outlined, activeIcon: Icons.home_rounded, label: '首页'),
    _TabItem(icon: Icons.desktop_windows_outlined, activeIcon: Icons.desktop_windows_rounded, label: '远程协助'),
    _TabItem(icon: Icons.person_outline_rounded, activeIcon: Icons.person_rounded, label: '我的'),
  ];

  @override
  void initState() {
    super.initState();
    // 客服/工单回复通知需要系统通知权限。
    NotificationService.instance.requestPermission();
  }

  @override
  void dispose() {
    // 退出登录或销毁主框架时断开客服通道，并清除本账号残留的通知。
    SupportNotifyService.instance.stop(clearNotifications: true);
    super.dispose();
  }

  void _selectTab(int value) {
    setState(() => _index = value);
  }

  @override
  Widget build(BuildContext context) {
    // 登录状态下常驻客服通道，接收客服/工单回复通知（按账号隔离）。
    final auth = context.watch<AuthProvider>();
    final services = context.read<AppServices>();
    final token = services.api.token;
    final user = auth.user;
    if (token != null && token.isNotEmpty && user != null && user.id > 0) {
      SupportNotifyService.instance.start(
        services: services,
        accountId: user.id,
        token: token,
      );
    }
    final media = MediaQuery.of(context);
    final barInset = 86 + media.padding.bottom;
    // iOS 使用原生 SwiftUI Liquid Glass 标签栏；其它平台使用普通标签栏。
    final nativeBar = defaultTargetPlatform == TargetPlatform.iOS;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          Positioned.fill(
            bottom: barInset,
            child: IndexedStack(
              index: _index,
              children: const [
                HomePage(),
                RemoteAssistPage(),
                SettingsPage(embedded: true),
              ],
            ),
          ),
          Positioned(
            left: nativeBar ? 0 : 20,
            right: nativeBar ? 0 : 20,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(0, 0, 0, nativeBar ? 2 : 12),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => ScaleTransition(
                    scale: animation,
                    alignment: Alignment.bottomRight,
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: nativeBar
                      ? NativeLiquidGlassTabBar(
                          key: const ValueKey('native-bar'),
                          index: _index,
                          items: const [
                            NativeLiquidTabItem(symbol: 'house.fill', label: '首页'),
                            NativeLiquidTabItem(
                              symbol: 'desktopcomputer',
                              label: '远程协助',
                            ),
                            NativeLiquidTabItem(symbol: 'person.fill', label: '我的'),
                          ],
                          onChanged: _selectTab,
                        )
                      : _PlainTabBar(
                          key: const ValueKey('plain-bar'),
                          items: _items,
                          index: _index,
                          onChanged: _selectTab,
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabItem {
  const _TabItem({required this.icon, required this.activeIcon, required this.label});

  final IconData icon;
  final IconData activeIcon;
  final String label;
}

/// 普通标签栏（Android / 其它平台）：纯色背景 + 顶部描边，无模糊与折射。
class _PlainTabBar extends StatelessWidget {
  const _PlainTabBar({
    super.key,
    required this.items,
    required this.index,
    required this.onChanged,
  });

  final List<_TabItem> items;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 62,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
        boxShadow: const [
          BoxShadow(color: Color(0x141F2329), blurRadius: 12, offset: Offset(0, 4)),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: _TabButton(
                item: items[i],
                selected: i == index,
                onTap: () => onChanged(i),
              ),
            ),
        ],
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final _TabItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            color: selected ? AppColors.primarySoft : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? item.activeIcon : item.icon,
                size: 22,
                color: selected ? AppColors.primary : AppColors.textSecondary,
              ),
              const SizedBox(height: 3),
              Text(
                item.label,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? AppColors.primary : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
