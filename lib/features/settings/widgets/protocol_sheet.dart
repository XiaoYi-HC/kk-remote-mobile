import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/json_utils.dart';
import '../../../data/protocol_texts.dart';
import '../../../state/app_services.dart';

const int _minCompleteLength = 500;

/// 在「关于」页内以底部弹层展示协议正文，点击后不再跳转到独立页面。
Future<void> showProtocolSheet(BuildContext context, String type) {
  final services = context.read<AppServices>();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ProtocolSheet(type: type, services: services),
  );
}

class _ProtocolSheet extends StatefulWidget {
  const _ProtocolSheet({required this.type, required this.services});

  final String type;
  final AppServices services;

  @override
  State<_ProtocolSheet> createState() => _ProtocolSheetState();
}

class _ProtocolSheetState extends State<_ProtocolSheet> {
  String _content = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final fallback = ProtocolTexts.textOf(widget.type);
    var remote = '';
    try {
      final data = await widget.services.contentApi.protocolsLatest();
      remote = asString(asMap(data[widget.type])['content']);
    } catch (_) {
      remote = '';
    }
    if (!mounted) return;
    setState(() {
      _content = remote.trim().length >= _minCompleteLength ? remote : fallback;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.86,
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 8),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    ProtocolTexts.titleOf(widget.type),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Expanded(
            child: _loading
                ? const Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                    child: SelectableText(
                      _content.isEmpty ? '协议内容暂不可用，请稍后重试。' : _content,
                      style: const TextStyle(
                        fontSize: 13.5,
                        height: 1.85,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
