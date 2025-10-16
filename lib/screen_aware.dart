
import 'screen_aware_platform_interface.dart';

class ScreenAware {
  Future<void> initialize({double sensitivity = 0.7}) {
    return ScreenAwarePlatform.instance.initialize(sensitivity: sensitivity);
  }

  Future<void> dispose() {
    return ScreenAwarePlatform.instance.dispose();
  }

  Future<bool> get hasPermission {
    return ScreenAwarePlatform.instance.hasPermission();
  }

  Future<bool> requestPermission() {
    return ScreenAwarePlatform.instance.requestPermission();
  }


  Stream<bool> get onUserAttentionChanged {
    return ScreenAwarePlatform.instance.onUserAttentionChanged;
  }
  Future<String?> getPlatformVersion() {
    return ScreenAwarePlatform.instance.getPlatformVersion();
  }

  Future<bool> checkPermission() async {
    return await ScreenAwarePlatform.instance.hasPermission();
  }
  Future<bool> isRunning() async{
    return await ScreenAwarePlatform.instance.isRunning();

  }
}
