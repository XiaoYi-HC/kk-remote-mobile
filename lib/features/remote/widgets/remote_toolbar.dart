import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

class RemoteToolbar extends StatefulWidget {
  const RemoteToolbar({
    super.key,
    required this.keyboardVisible,
    required this.gamepadVisible,
    required this.microphoneEnabled,
    required this.viewOnly,
    required this.antiTouch,
    required this.recording,
    required this.pipActive,
    required this.castingActive,
    required this.privacyEnabled,
    required this.orientationLocked,
    required this.onDisconnect,
    required this.onKeyboard,
    required this.onGamepad,
    required this.onMicrophone,
    required this.onFiles,
    required this.onSystemActions,
    required this.onDisplaySwitch,
    required this.onToggleViewOnly,
    required this.onToggleAntiTouch,
    required this.onScreenshot,
    required this.onRecording,
    required this.onPip,
    required this.onCast,
    required this.onQuality,
    required this.onCamera,
    required this.onPrivacy,
    required this.onOrientationLock,
    required this.onClipboard,
    this.audioEnabled = true,
    this.onAudio,
    this.simplified = false,
    this.showRecording = true,
    this.showPip = true,
    this.showCast = true,
  });

  final bool keyboardVisible;
  final bool gamepadVisible;
  final bool microphoneEnabled;
  final bool viewOnly;
  final bool antiTouch;
  final bool recording;
  final bool pipActive;
  final bool castingActive;
  final bool privacyEnabled;
  final bool orientationLocked;
  final bool audioEnabled;
  final bool showRecording;
  final bool showPip;
  final bool showCast;

  /// 手机↔手机屏幕共享：只保留观看、双向语音、画质与悬浮窗。
  final bool simplified;
  final VoidCallback? onAudio;

  final VoidCallback onDisconnect;
  final VoidCallback onKeyboard;
  final VoidCallback onGamepad;
  final VoidCallback onMicrophone;
  final VoidCallback onFiles;
  final VoidCallback onSystemActions;
  final VoidCallback onDisplaySwitch;
  final VoidCallback onToggleViewOnly;
  final VoidCallback onToggleAntiTouch;
  final VoidCallback onScreenshot;
  final VoidCallback onRecording;
  final VoidCallback onPip;
  final VoidCallback onCast;
  final VoidCallback onQuality;
  final VoidCallback onCamera;
  final VoidCallback onPrivacy;
  final VoidCallback onOrientationLock;
  final VoidCallback onClipboard;

  @override
  State<RemoteToolbar> createState() => _RemoteToolbarState();
}

class _RemoteToolbarState extends State<RemoteToolbar> {
  bool _collapsed = false;

  /// 手机↔手机屏幕共享时保留的工具栏项。
  static const _mobileShareLabels = {
    '断开',
    '麦克风',
    '麦克风开',
    '声音开',
    '声音关',
    '画质',
    '悬浮小窗',
  };

  @override
  Widget build(BuildContext context) {
    final all = <_ToolItem>[
      _ToolItem(
        label: '断开',
        icon: Icons.power_settings_new_rounded,
        color: AppColors.danger,
        onTap: widget.onDisconnect,
      ),
      _ToolItem(
        label: '键盘',
        icon: Icons.keyboard_alt_outlined,
        active: widget.keyboardVisible,
        onTap: widget.onKeyboard,
      ),
      _ToolItem(
        label: widget.microphoneEnabled ? '麦克风开' : '麦克风',
        icon: widget.microphoneEnabled ? Icons.mic_rounded : Icons.mic_off_rounded,
        active: widget.microphoneEnabled,
        color: widget.microphoneEnabled ? AppColors.primary : null,
        onTap: widget.onMicrophone,
      ),
      _ToolItem(
        label: '游戏按键',
        icon: Icons.sports_esports_outlined,
        active: widget.gamepadVisible,
        onTap: widget.onGamepad,
      ),
      _ToolItem(
        label: '文件',
        icon: Icons.folder_outlined,
        onTap: widget.onFiles,
      ),
      _ToolItem(
        label: '系统操作',
        icon: Icons.settings_suggest_outlined,
        onTap: widget.onSystemActions,
      ),
      _ToolItem(
        label: '显示器',
        icon: Icons.monitor_rounded,
        onTap: widget.onDisplaySwitch,
      ),
      _ToolItem(
        label: widget.viewOnly ? '观看中' : '观看模式',
        icon: widget.viewOnly ? Icons.visibility_rounded : Icons.visibility_outlined,
        active: widget.viewOnly,
        onTap: widget.onToggleViewOnly,
      ),
      _ToolItem(
        label: '防误触',
        icon: widget.antiTouch ? Icons.lock_rounded : Icons.lock_open_rounded,
        active: widget.antiTouch,
        onTap: widget.onToggleAntiTouch,
      ),
      _ToolItem(
        label: '截图',
        icon: Icons.photo_camera_outlined,
        onTap: widget.onScreenshot,
      ),
      if (widget.showRecording)
        _ToolItem(
          label: widget.recording ? '停止录制' : '录制',
          icon: widget.recording ? Icons.stop_circle_rounded : Icons.fiber_manual_record_rounded,
          active: widget.recording,
          color: widget.recording ? AppColors.danger : null,
          onTap: widget.onRecording,
        ),
      if (widget.showPip)
        _ToolItem(
          label: '悬浮小窗',
          icon: Icons.picture_in_picture_alt_rounded,
          active: widget.pipActive,
          onTap: widget.onPip,
        ),
      if (widget.showCast)
        _ToolItem(
          label: '投屏',
          icon: Icons.screen_share_rounded,
          active: widget.castingActive,
          onTap: widget.onCast,
        ),
      _ToolItem(
        label: '画质',
        icon: Icons.tune_rounded,
        onTap: widget.onQuality,
      ),
      _ToolItem(
        label: '摄像头',
        icon: Icons.videocam_outlined,
        onTap: widget.onCamera,
      ),
      _ToolItem(
        label: '隐私屏保',
        icon: widget.privacyEnabled ? Icons.visibility_off_rounded : Icons.visibility_outlined,
        active: widget.privacyEnabled,
        onTap: widget.onPrivacy,
      ),
      _ToolItem(
        label: '方向锁定',
        icon: widget.orientationLocked ? Icons.screen_lock_rotation_rounded : Icons.screen_rotation_rounded,
        active: widget.orientationLocked,
        onTap: widget.onOrientationLock,
      ),
      _ToolItem(
        label: '剪贴板',
        icon: Icons.content_paste_rounded,
        onTap: widget.onClipboard,
      ),
      if (widget.onAudio != null)
        _ToolItem(
          label: widget.audioEnabled ? '声音开' : '声音关',
          icon: widget.audioEnabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
          active: widget.audioEnabled,
          color: widget.audioEnabled ? AppColors.primary : null,
          onTap: widget.onAudio!,
        ),
    ];
    final items = widget.simplified
        ? all.where((item) => _mobileShareLabels.contains(item.label)).toList()
        : all;

    // iOS 使用液态玻璃工具栏：背景保持透明玻璃态，只有激活项图标与文字变蓝。
    final glass = Platform.isIOS && !widget.simplified;

    final container = Container(
      // 手机屏幕共享时工具栏不铺底色，避免遮挡共享画面；按钮自身保留半透明底保证可读性。
      color: widget.simplified
          ? Colors.transparent
          : (glass ? Colors.transparent : const Color(0xD91A1D23)),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: () => setState(() => _collapsed = !_collapsed),
              child: SizedBox(
                height: 32,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      _collapsed ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: Colors.white54,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _collapsed ? '展开工具栏' : '收起工具栏',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: Colors.white54,
                        shadows: widget.simplified
                            ? const [Shadow(color: Colors.black87, blurRadius: 6)]
                            : null,
                      ),
                    ),
                    if (widget.recording) ...[
                      const SizedBox(width: 12),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: AppColors.danger,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Text('录制中', style: TextStyle(fontSize: 10, color: AppColors.danger)),
                    ],
                  ],
                ),
              ),
            ),
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 200),
              crossFadeState: _collapsed ? CrossFadeState.showSecond : CrossFadeState.showFirst,
              firstChild: SizedBox(
                height: 70,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  itemCount: items.length,
                  itemBuilder: (context, index) => _ToolButton(
                    item: items[index],
                    transparent: widget.simplified,
                    glass: glass,
                  ),

                ),
              ),
              secondChild: const SizedBox(width: double.infinity, height: 0),
            ),
          ],
        ),
      ),
    );

    if (!glass) return container;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.white.withAlpha(34), Colors.white.withAlpha(14)],
            ),
            border: Border(
              top: BorderSide(color: Colors.white.withAlpha(70), width: 0.6),
            ),
          ),
          child: container,
        ),
      ),
    );
  }
}

class _ToolItem {
  _ToolItem({
    required this.label,
    required this.icon,
    required this.onTap,
    this.active = false,
    this.color,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool active;
  final Color? color;
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.item, this.transparent = false, this.glass = false});

  final _ToolItem item;

  /// 工具栏透明时，为图标与文字补一层浅色投影与圆形底，避免在画面中看不清。
  final bool transparent;

  /// iOS 液态玻璃：底色保持中性半透明，只有激活项图标/文字变蓝。
  final bool glass;

  @override
  Widget build(BuildContext context) {
    final color = item.color ??
        (item.active
            ? AppColors.primary
            : (transparent || glass ? Colors.white : Colors.white70));
    return Semantics(
      button: true,
      label: item.label,
      selected: item.active,
      child: InkWell(
        onTap: item.onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 64,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 34,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: item.active
                      ? (glass
                          ? Colors.white.withAlpha(40)
                          : AppColors.primary.withAlpha(40))
                      : (glass
                          ? Colors.white.withAlpha(14)
                          : (transparent ? Colors.black.withAlpha(96) : Colors.transparent)),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(item.icon, size: 19, color: color),
              ),
              const SizedBox(height: 2),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: TextStyle(
                  fontSize: 9,
                  color: color,
                  shadows: (transparent || glass)
                      ? const [Shadow(color: Colors.black54, blurRadius: 6)]
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
