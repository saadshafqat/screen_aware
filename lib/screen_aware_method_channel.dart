import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'screen_aware_platform_interface.dart';

/// An implementation of [ScreenAwarePlatform] that uses method channels.
class MethodChannelScreenAware extends ScreenAwarePlatform {
  @visibleForTesting
  final methodChannel = const MethodChannel('screen_aware');

  final eventChannel = const EventChannel('screen_aware_events');


  @override
  Future<void> initialize({double sensitivity = 0.7}) async {
    await  methodChannel.invokeMethod('initialize',{
      'sensitivity':sensitivity
    });

  }

  @override
  Future<String?> getPlatformVersion() async {
    final version = await methodChannel.invokeMethod<String>('getPlatformVersion');
    return version;
  }

  @override
  Future<bool> hasPermission() async {
    return await methodChannel.invokeMethod('hasPermission');
  }

  @override
  Future<bool> requestPermission() async {
    if(Platform.isAndroid){
      print("=> Request Camera Permissions using Permission_Handler");
      return false;
    }
    return await methodChannel.invokeMethod('requestPermission');
  }

  @override
  Future<void> dispose() {
    return  methodChannel.invokeMethod('dispose');

  }
  @override
  Future<bool> isRunning() async {
    return await methodChannel.invokeMethod('isRunning');
  }

  @override
  Stream<bool> get onUserAttentionChanged {
    return  eventChannel.receiveBroadcastStream().map((value){
      return value as bool;
    });
  }


}
