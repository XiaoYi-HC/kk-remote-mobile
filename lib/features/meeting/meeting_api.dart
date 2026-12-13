import '../../core/utils/json_utils.dart';
import '../../data/models/common.dart';
import '../../state/app_services.dart';

/// 会议屏幕共享接口（后端 /api/v1/client/meetings/*）。
class MeetingApi {
  MeetingApi(this._services);

  final AppServices _services;

  Future<Map<String, dynamic>> roomStart({String title = ''}) async {
    final data = await _services.api.post('/client/meetings/room/start', data: {
      if (title.isNotEmpty) 'title': title,
    });
    return asMap(data);
  }

  Future<void> roomStop(String roomNo) async {
    await _services.api.post('/client/meetings/room/stop', data: {'roomNo': roomNo});
  }

  Future<Map<String, dynamic>> roomGet(String roomNo) async {
    final data = await _services.api.get('/client/meetings/room/$roomNo');
    return asMap(data);
  }

  Future<void> shareStart(String roomNo, {String quality = 'hd'}) async {
    await _services.api.post('/client/meetings/share/start', data: {
      'roomNo': roomNo,
      'quality': quality,
    });
  }

  Future<void> shareStop(String roomNo) async {
    await _services.api.post('/client/meetings/share/stop', data: {'roomNo': roomNo});
  }

  Future<Map<String, dynamic>> createShare({
    required String roomNo,
    int expireMinutes = 60,
    String password = '',
    int maxViewers = 10,
    bool turnFallback = true,
    bool readOnly = true,
  }) async {
    final data = await _services.api.post('/client/meetings/shares', data: {
      'roomNo': roomNo,
      'expireMinutes': expireMinutes,
      if (password.isNotEmpty) 'password': password,
      'maxViewers': maxViewers,
      'turnFallback': turnFallback,
      'readOnly': readOnly,
    });
    return asMap(data);
  }

  Future<List<Map<String, dynamic>>> listShares(String roomNo) async {
    final data = await _services.api.get('/client/meetings/shares', query: {'roomNo': roomNo});
    return asList(data).map(asMap).toList();
  }

  Future<void> revokeShare(int id) async {
    await _services.api.post('/client/meetings/shares/$id/revoke');
  }

  Future<Map<String, dynamic>> shareConfig() async {
    final data = await _services.api.get('/client/meetings/shares/config');
    return asMap(data);
  }

  Future<List<IceServerConfig>> iceServers() async {
    final data = asMap(await _services.api.get('/client/config/bootstrap'));
    return asList(data['iceServers']).map((item) => IceServerConfig.fromJson(asMap(item))).toList();
  }
}
