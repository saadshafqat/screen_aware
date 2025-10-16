import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'screen_aware_method_channel.dart';

abstract class ScreenAwarePlatform extends PlatformInterface {
  /// Constructs a ScreenAwarePlatform.
  ScreenAwarePlatform() : super(token: _token);

  static final Object _token = Object();

  static ScreenAwarePlatform _instance = MethodChannelScreenAware();

  /// The default instance of [ScreenAwarePlatform] to use.
  ///
  /// Defaults to [MethodChannelScreenAware].
  static ScreenAwarePlatform get instance => _instance;

  /// Platform-specific implementations should set this with their own
  /// platform-specific class that extends [ScreenAwarePlatform] when
  /// they register themselves.
  static set instance(ScreenAwarePlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }
  Future<void> initialize({double sensitivity = 0.7}) {
    throw UnimplementedError('initialize() has not been implemented.');
  }
  Future<void> dispose() {
    throw UnimplementedError('dispose() has not been implemented.');
  }
  Future<bool> hasPermission() {
    throw UnimplementedError('hasPermission() has not been implemented.');
  }
  Future<bool> requestPermission() {
    throw UnimplementedError('requestPermission() has not been implemented.');
  }
  Stream<bool> get onUserAttentionChanged {
    throw UnimplementedError('onUserAttentionChanged has not been implemented.');
  }
  Future<String?> getPlatformVersion() {
    throw UnimplementedError('platformVersion() has not been implemented.');
  }
  Future<bool> isRunning() {
    throw UnimplementedError('isRunning has not been implemented.');
  }

}
