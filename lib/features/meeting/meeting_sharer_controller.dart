import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/json_utils.dart';
import '../../data/models/common.dart';
import '../../data/ws/signaling_client.dart';
import '../../state/app_services.dart';
import 'meeting_api.dart';

/// 分享链接条目。
class MeetingShareLinkItem {
  MeetingShareLinkItem(this.json);

  final Map<String, dynamic> json;

  int get id => asInt(json['id']);
  String get url => asString(json['url']);
  bool get hasPassword => json['hasPassword'] == true;
  bool get revoked => json['revokedAt'] != null;
  int get maxViewers => asInt(json['maxViewers']);
  String get expiresAt => asString(json['expiresAt']);
  int get visits => asInt(json['visits']);
}

/// 会议屏幕共享（共享者侧）控制器。
///
/// 共享者以登录身份连接信令（role=controller），绑定会议房间后：
/// - 每位网页观众独立建立一条 PeerConnection（同一屏幕轨道可复用）；
/// - SDP/ICE 通过 webrtc.offer / webrtc.answer / webrtc.ice（带 to 字段）定向转发；
/// - 共享开关通过 share.start / share.stop 广播到所有网页观众。
class MeetingSharerController extends ChangeNotifier {
  MeetingSharerController(this.services) : _api = MeetingApi(services);

  final AppServices services;
  final MeetingApi _api;
  final SignalingClient _signaling = SignalingClient();

  StreamSubscription<SignalingMessage>? _eventsSub;

  String roomNo = '';
  String shareState = 'idle';
  int viewers = 0;
  bool sharing = false;
  bool starting = false;
  bool busy = false;
  String? error;
  List<MeetingShareLinkItem> links = const [];

  MediaStream? _screenStream;
  final Map<String, RTCPeerConnection> _peers = <String, RTCPeerConnection>{};
  final Map<String, RTCRtpSender> _micSenders = <String, RTCRtpSender>{};
  List<IceServerConfig> _iceServers = const [];
  MediaStreamTrack? _videoTrack;
  bool _wsConnected = false;
  bool _disposed = false;
  bool _initializing = false;

  // ---------- 语音（会议内双向通话） ----------
  MediaStream? _micStream;
  MediaStreamTrack? _micTrack;
  bool micOn = false;
  bool speakerOn = true;
  String micError = '';
  /// 观众麦克风状态：viewerId -> 是否开麦。
  final Map<String, bool> _viewerMic = <String, bool>{};

  int get viewerTalkers => _viewerMic.values.where((value) => value).length;

  bool get wsConnected => _wsConnected;
  int get peerCount => _peers.length;

  Future<void> init() async {
    if (_disposed) return;
    // 控制器是全局单例：从会议页返回再进入时复用原房间，避免丢掉正在进行的共享。
    if (roomNo.isNotEmpty) {
      await refreshLinks();
      return;
    }
    if (_initializing) return;
    _initializing = true;
    busy = true;
    error = null;
    notifyListeners();
    try {
      _iceServers = await _api.iceServers();
      final room = await _api.roomStart(title: '屏幕共享');
      roomNo = asString(room['roomNo']);
      shareState = asString(room['shareState']).isEmpty ? 'idle' : asString(room['shareState']);
      await refreshLinks();
    } catch (e) {
      error = '初始化失败：$e';
    } finally {
      _initializing = false;
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> refreshLinks() async {
    if (roomNo.isEmpty) return;
    try {
      final raw = await _api.listShares(roomNo);
      links = raw.map(MeetingShareLinkItem.new).toList();
      final room = await _api.roomGet(roomNo);
      viewers = asInt(room['viewers']);
      shareState = asString(room['shareState']).isEmpty ? shareState : asString(room['shareState']);
      notifyListeners();
    } catch (_) {
      // 列表刷新失败不打断共享
    }
  }

  Future<MeetingShareLinkItem?> createLink({
    required int expireMinutes,
    required String password,
    required int maxViewers,
    required bool turnFallback,
    required bool readOnly,
  }) async {
    if (roomNo.isEmpty) {
      await init();
    }
    if (roomNo.isEmpty) return null;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final data = await _api.createShare(
        roomNo: roomNo,
        expireMinutes: expireMinutes,
        password: password,
        maxViewers: maxViewers,
        turnFallback: turnFallback,
        readOnly: readOnly,
      );
      await refreshLinks();
      return MeetingShareLinkItem(data);
    } catch (e) {
      error = '生成分享链接失败：$e';
      return null;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> revokeLink(int id) async {
    try {
      await _api.revokeShare(id);
      await refreshLinks();
    } catch (e) {
      error = '撤销失败：$e';
      notifyListeners();
    }
  }

  /// 开始共享：连接信令 → 绑定房间 → 采集屏幕 → 通知服务端共享开始。
  Future<bool> startSharing() async {
    if (sharing || starting || _disposed) return sharing;
    starting = true;
    error = null;
    notifyListeners();
    try {
      if (roomNo.isEmpty) {
        await init();
        if (roomNo.isEmpty) throw Exception('会议房间创建失败');
      }
      final token = services.api.token;
      if (token == null || token.isEmpty) throw Exception('请先登录');

      await _connectSignaling(token);
      _send('room.bind', data: {'roomNo': roomNo});
      await Future<void>.delayed(const Duration(milliseconds: 200));

      // Android 14+ 必须先启动 mediaProjection 类型前台服务
      if (Platform.isAndroid) {
        await services.native.startScreenShareService();
      }
      final constraints = <String, dynamic>{
        'video': Platform.isIOS ? {'deviceId': 'broadcast'} : {'frameRate': 24},
        'audio': false,
      };
      _screenStream = await navigator.mediaDevices.getDisplayMedia(constraints);
      _videoTrack = await _waitVideoTrack();
      if (_videoTrack == null) {
        throw Exception('没有拿到屏幕画面，请确认已允许录屏');
      }

      // 语音：共享端默认开麦，观众能直接听到讲解；拿不到麦克风不影响看画面。
      await _prepareMicrophone();
      micOn = _micTrack != null;
      _micTrack?.enabled = micOn;
      try {
        await Helper.setSpeakerphoneOn(true);
      } catch (_) {}

      sharing = true;
      _send('share.start', data: {'quality': 'hd'});
      _sendMediaState();
      unawaited(_api.shareStart(roomNo).catchError((_) {}));
      shareState = 'live';
      notifyListeners();
      return true;
    } catch (e) {
      error = '开始共享失败：$e';
      await _cleanupMedia();
      return false;
    } finally {
      starting = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> stopSharing() async {
    if (!sharing) return;
    sharing = false;
    shareState = 'idle';
    _send('share.stop', data: {});
    unawaited(_api.shareStop(roomNo).catchError((_) {}));
    await _cleanupMedia();
    notifyListeners();
  }

  Future<void> leave() async {
    if (sharing) {
      await stopSharing();
    }
    await _eventsSub?.cancel();
    _eventsSub = null;
    await _signaling.dispose();
    _wsConnected = false;
  }

  /// 采集麦克风（默认静音），轨道会挂到每个观众连接的音频 transceiver 上。
  Future<void> _prepareMicrophone() async {
    if (!(Platform.isAndroid || Platform.isIOS)) return;
    if (_micStream != null) return;
    try {
      final status = await Permission.microphone.request();
      if (!status.isGranted) {
        micError = status.isPermanentlyDenied ? '麦克风权限已被禁用，请到系统设置中开启' : '未获得麦克风权限';
        return;
      }
      final stream = await navigator.mediaDevices.getUserMedia({
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
        },
        'video': false,
      });
      final tracks = stream.getAudioTracks();
      if (tracks.isEmpty) {
        await stream.dispose();
        micError = '未检测到可用的麦克风';
        return;
      }
      _micStream = stream;
      _micTrack = tracks.first;
      _micTrack!.enabled = false;
      micError = '';
    } catch (e) {
      micError = '麦克风初始化失败：$e';
    }
  }

  /// 麦克风开/关：切换本地音轨启用状态，并同步给网页端。
  Future<void> toggleMic() async {
    if (!sharing) return;
    if (_micTrack == null) {
      await _prepareMicrophone();
      final track = _micTrack;
      if (track == null) {
        error = micError.isEmpty ? '当前无法使用麦克风' : micError;
        notifyListeners();
        return;
      }
      // 连接建立后才拿到麦克风：直接替换音频发送轨道，无需重新协商。
      track.enabled = true;
      for (final sender in _micSenders.values) {
        try {
          await sender.replaceTrack(track);
        } catch (_) {}
      }
      micOn = true;
      try {
        await Helper.setSpeakerphoneOn(true);
      } catch (_) {}
      _sendMediaState();
      notifyListeners();
      return;
    }
    micOn = !micOn;
    _micTrack!.enabled = micOn;
    _sendMediaState();
    notifyListeners();
  }

  /// 扬声器开/关：静音或恢复所有观众的语音播放。
  Future<void> toggleSpeaker() async {
    speakerOn = !speakerOn;
    await _applyRemoteAudio();
    _sendMediaState();
    notifyListeners();
  }

  Future<void> _applyRemoteAudio() async {
    for (final pc in _peers.values) {
      try {
        final receivers = await pc.getReceivers();
        for (final receiver in receivers) {
          final track = receiver.track;
          if (track != null && track.kind == 'audio') {
            track.enabled = speakerOn;
          }
        }
      } catch (_) {}
    }
  }

  void _sendMediaState() {
    _send('media.state', data: {
      'micOn': micOn,
      'speakerOn': speakerOn,
    });
  }

  Future<void> _connectSignaling(String token) async {
    if (_wsConnected) return;
    final url = services.signalingUrl.isNotEmpty
        ? services.signalingUrl
        : AppConstants.defaultSignalingUrl;
    await _signaling.connect(
      signalingUrl: url,
      token: token,
      role: 'controller',
      platform: 'android',
      version: AppConstants.appVersion,
    );
    _wsConnected = true;
    _eventsSub ??= _signaling.events.listen(_handleSignal);
  }

  void _handleSignal(SignalingMessage message) {
    if (_disposed) return;
    switch (message.type) {
      case 'room.state':
        final state = asString(message.data['state']);
        if (state.isNotEmpty) shareState = state;
        viewers = asInt(message.data['viewers']);
        notifyListeners();
        break;
      case 'share.viewer.request':
        final viewerId = asString(message.data['viewerId']);
        if (viewerId.isNotEmpty) unawaited(_offerToViewer(viewerId));
        break;
      case 'share.viewer.leave':
        final viewerId = asString(message.data['viewerId']);
        if (viewerId.isNotEmpty) {
          _viewerMic.remove(viewerId);
          unawaited(_closePeer(viewerId));
          notifyListeners();
        }
        break;
      case 'media.state':
        // 观众上报的麦克风状态：用于共享端展示「谁在开麦」。
        if (asString(message.data['role']) == 'viewer') {
          final viewerId = asString(message.data['from']);
          if (viewerId.isNotEmpty) {
            _viewerMic[viewerId] = message.data['micOn'] == true;
            notifyListeners();
          }
        }
        break;
      case 'webrtc.answer':
        final from = asString(message.data['from']);
        final sdp = asString(message.data['sdp']);
        if (from.isNotEmpty && sdp.isNotEmpty) {
          unawaited(_applyAnswer(from, sdp));
        }
        break;
      case 'webrtc.ice':
        final from = asString(message.data['from']);
        final candidate = asString(message.data['candidate']);
        if (from.isNotEmpty && candidate.isNotEmpty) {
          unawaited(_applyIce(from, message.data));
        }
        break;
      case 'session.closed':
        sharing = false;
        shareState = 'idle';
        notifyListeners();
        break;
      default:
        break;
    }
  }

  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;

  void _scheduleReconnect() {
    if (_disposed) return;
    _reconnectTimer?.cancel();
    _reconnectAttempts += 1;
    final delay = _reconnectAttempts <= 3 ? 2 : 5;
    _reconnectTimer = Timer(Duration(seconds: delay), () async {
      if (_disposed) return;
      final token = services.api.token;
      if (token == null || token.isEmpty) return;
      try {
        await _signaling.connect(
          signalingUrl: services.signalingUrl.isNotEmpty
              ? services.signalingUrl
              : AppConstants.defaultSignalingUrl,
          token: token,
          role: 'controller',
          platform: 'android',
          version: AppConstants.appVersion,
        );
        _wsConnected = true;
        _reconnectAttempts = 0;
        _send('room.bind', data: {'roomNo': roomNo});
        if (sharing) {
          _send('share.start', data: {'quality': 'hd'});
          _sendMediaState();
        }
        notifyListeners();
      } catch (_) {
        _scheduleReconnect();
      }
    });
  }

  Future<MediaStreamTrack?> _waitVideoTrack() async {
    for (var i = 0; i < 20; i++) {
      final tracks = _screenStream?.getVideoTracks() ?? const <MediaStreamTrack>[];
      if (tracks.isNotEmpty) return tracks.first;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    return null;
  }

  Future<RTCPeerConnection?> _ensurePeer(String viewerId) async {
    final track = _videoTrack;
    if (track == null) return null;
    final existing = _peers[viewerId];
    if (existing != null) return existing;

    final config = <String, dynamic>{
      'iceServers': _iceServers.map((item) => item.toWebRtcJson()).toList(),
      'sdpSemantics': 'unified-plan',
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
    };
    final pc = await createPeerConnection(config);
    _peers[viewerId] = pc;

    pc.onIceCandidate = (candidate) {
      final value = candidate.candidate;
      if (value == null || value.isEmpty) return;
      _send('webrtc.ice', data: {
        'to': viewerId,
        'candidate': value,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      });
    };
    pc.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        unawaited(_closePeer(viewerId));
      }
    };
    pc.onTrack = (event) {
      // 观众语音由系统音频设备播放，这里只负责应用扬声器静音状态。
      if (event.track.kind == 'audio') {
        event.track.enabled = speakerOn;
      }
    };

    await pc.addTrack(track, _screenStream!);
    // 音频 transceiver 必须显式声明为 sendrecv：
    // 既能下行共享端麦克风，也能上行观众语音，后续换轨无需重新协商。
    try {
      final mic = _micTrack;
      final transceiver = mic != null
          ? await pc.addTransceiver(
              track: mic,
              kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
              init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv),
            )
          : await pc.addTransceiver(
              kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
              init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv),
            );
      _micSenders[viewerId] = transceiver.sender;
    } catch (e) {
      if (kDebugMode) debugPrint('meeting audio transceiver failed: $e');
    }
    return pc;
  }

  /// 屏幕轨道可能因切后台、系统回收或录屏被停止而丢失，这里做一次兜底重采。
  Future<void> _restartCapture() async {
    try {
      _screenStream = await navigator.mediaDevices.getDisplayMedia(<String, dynamic>{
        'video': Platform.isIOS ? {'deviceId': 'broadcast'} : {'frameRate': 24},
        'audio': false,
      });
      _videoTrack = await _waitVideoTrack();
    } catch (e) {
      error = '重新采集屏幕失败：$e';
      notifyListeners();
    }
  }

  Future<void> _offerToViewer(String viewerId) async {
    try {
      // 观众请求到达时轨道丢失（常见于共享端切后台后被系统回收），先重采再建连，
      // 否则观众端会一直停在“正在验证分享链接”。
      if (_videoTrack == null) {
        _videoTrack = await _waitVideoTrack();
        if (_videoTrack == null) await _restartCapture();
      }
      if (_videoTrack == null) {
        error = '屏幕采集未就绪，请回到 App 重新开始共享';
        notifyListeners();
        return;
      }
      final pc = await _ensurePeer(viewerId);
      if (pc == null) return;
      final offer = await pc.createOffer({'offerToReceiveVideo': 0, 'offerToReceiveAudio': 1});
      // Safari 对 VP8/VP9 支持不稳定：发送前裁剪 offer，仅保留 H.264 载荷，避免观众端黑屏。
      final sdp = _keepH264Only(offer.sdp ?? '');
      await pc.setLocalDescription(RTCSessionDescription(sdp, 'offer'));
      _send('webrtc.offer', data: {
        'to': viewerId,
        'sdp': sdp,
        'type': 'offer',
      });
      // 让新观众立即拿到共享端当前的麦克风状态。
      _sendMediaState();
    } catch (e) {
      if (kDebugMode) debugPrint('meeting offer failed: $e');
      await _closePeer(viewerId);
    }
  }

  Future<void> _applyAnswer(String viewerId, String sdp) async {
    final pc = _peers[viewerId];
    if (pc == null) return;
    try {
      await pc.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
    } catch (e) {
      if (kDebugMode) debugPrint('meeting answer failed: $e');
    }
  }

  Future<void> _applyIce(String viewerId, Map<String, dynamic> data) async {
    final pc = _peers[viewerId];
    if (pc == null) return;
    try {
      await pc.addCandidate(RTCIceCandidate(
        asString(data['candidate']),
        asStringOrNull(data['sdpMid']),
        data['sdpMLineIndex'] is int ? data['sdpMLineIndex'] as int : null,
      ));
    } catch (_) {}
  }

  Future<void> _closePeer(String viewerId) async {
    final pc = _peers.remove(viewerId);
    _micSenders.remove(viewerId);
    if (pc == null) return;
    try {
      await pc.close();
      await pc.dispose();
    } catch (_) {}
    notifyListeners();
  }

  /// 只保留 H.264 载荷：Safari 对 VP8/VP9 支持不稳定，强制 H.264 可避免观众端黑屏。
  /// 仅处理 m=video 段，音频段保持原样；没有 H.264 能力时回退原始 SDP。
  String _keepH264Only(String sdp) {
    if (sdp.isEmpty) return sdp;
    final lines = sdp.split('\r\n');
    final codecs = <String, String>{};
    for (final line in lines) {
      final match = RegExp(r'^a=rtpmap:(\d+)\s+([^/]+)/').firstMatch(line);
      if (match != null) codecs[match.group(1)!] = match.group(2)!.toUpperCase();
    }
    final h264 = codecs.entries.where((e) => e.value == 'H264').map((e) => e.key).toSet();
    if (h264.isEmpty) return sdp;

    final out = <String>[];
    var inVideo = false;
    for (final line in lines) {
      if (line.startsWith('m=')) {
        inVideo = line.startsWith('m=video ');
        if (inVideo) {
          final parts = line.split(' ');
          final header = parts.take(3).toList();
          final pts = parts.skip(3).where(h264.contains).toList();
          out.add(pts.isEmpty ? line : '${header.join(' ')} ${pts.join(' ')}');
        } else {
          out.add(line);
        }
        continue;
      }
      if (inVideo &&
          (line.startsWith('a=rtpmap:') ||
              line.startsWith('a=fmtp:') ||
              line.startsWith('a=rtcp-fb:'))) {
        final match = RegExp(r'^a=(?:rtpmap|fmtp|rtcp-fb):(\d+)').firstMatch(line);
        if (match == null) {
          out.add(line);
          continue;
        }
        if (h264.contains(match.group(1))) out.add(line);
        continue;
      }
      out.add(line);
    }
    return out.join('\r\n');
  }

  void _send(String type, {Map<String, dynamic>? data}) {
    if (!_wsConnected) return;
    _signaling.send(type, data: data);
  }

  Future<void> _cleanupMedia() async {
    for (final id in _peers.keys.toList()) {
      await _closePeer(id);
    }
    try {
      await _videoTrack?.stop();
    } catch (_) {}
    _videoTrack = null;
    try {
      await _screenStream?.dispose();
    } catch (_) {}
    _screenStream = null;
    try {
      await _micTrack?.stop();
    } catch (_) {}
    _micTrack = null;
    try {
      await _micStream?.dispose();
    } catch (_) {}
    _micStream = null;
    micOn = false;
    _micSenders.clear();
    _viewerMic.clear();
    if (Platform.isAndroid) {
      try {
        await services.native.stopScreenShareService();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _eventsSub?.cancel();
    _eventsSub = null;
    unawaited(_cleanupMedia());
    unawaited(_signaling.dispose());
    super.dispose();
  }
}
