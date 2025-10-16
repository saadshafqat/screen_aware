import 'package:flutter_test/flutter_test.dart';
import 'package:screen_aware/screen_aware.dart';
import 'package:screen_aware/screen_aware_platform_interface.dart';
import 'package:screen_aware/screen_aware_method_channel.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class MockScreenAwarePlatform
    with MockPlatformInterfaceMixin
    implements ScreenAwarePlatform {

  @override
  Future<String?> getPlatformVersion() => Future.value('42');

  @override
  Future<void> dispose() {
    // TODO: implement dispose
    throw UnimplementedError();
  }

  @override
  Future<bool> hasPermission() {
    // TODO: implement hasPermission
    throw UnimplementedError();
  }

  @override
  Future<bool> initialize({double sensitivity = 0.7}) {
    // TODO: implement initialize
    throw UnimplementedError();
  }

  @override
  // TODO: implement onUserAttentionChanged
  Stream<bool> get onUserAttentionChanged => throw UnimplementedError();

  @override
  Future<bool> requestPermission() {
    // TODO: implement requestPermission
    throw UnimplementedError();
  }

  @override
  Future<bool> isRunning() {
    // TODO: implement isRunning
    throw UnimplementedError();
  }
}

void main() {
  final ScreenAwarePlatform initialPlatform = ScreenAwarePlatform.instance;

  test('$MethodChannelScreenAware is the default instance', () {
    expect(initialPlatform, isInstanceOf<MethodChannelScreenAware>());
  });

  test('getPlatformVersion', () async {
    ScreenAware screenAwarePlugin = ScreenAware();
    MockScreenAwarePlatform fakePlatform = MockScreenAwarePlatform();
    ScreenAwarePlatform.instance = fakePlatform;

    expect(await screenAwarePlugin.getPlatformVersion(), '42');
  });
}
