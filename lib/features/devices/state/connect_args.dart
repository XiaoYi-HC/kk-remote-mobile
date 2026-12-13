class ConnectArgs {
  const ConnectArgs({
    this.deviceCode = '',
    this.deviceName = '',
    this.deviceId = 0,
    this.isLan = false,
    this.lanIp = '',
    this.castMode = false,
    this.showBindOption = true,
    this.verifyCode = '',
    this.autoConnect = false,
  });

  final String deviceCode;
  final String deviceName;
  final int deviceId;
  final bool isLan;
  final String lanIp;
  final bool castMode;
  final bool showBindOption;

  /// 桌面端二维码里携带的验证码，扫码连接时可直接用于配对。
  final String verifyCode;

  /// 扫码进入时自动发起连接，无需用户再点一次「连接」。
  final bool autoConnect;
}
