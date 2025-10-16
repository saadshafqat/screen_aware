
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:screen_aware_example/main.dart';

class Utils {
  static Utils? _instance;
  Utils._internal(){
    init();
  }

  void init() {
    print("Utils Service Started");
  }
  factory Utils(){
    _instance??=Utils._internal();
    return _instance!;
  }

  void showError(String title, String description){
    final context = navigatorKey.currentContext!;
    showAdaptiveDialog(context: context, builder: (context){
      return Dialog(
       insetAnimationCurve: Curves.bounceIn,
        insetAnimationDuration: Duration(milliseconds: 500),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.all(22.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title,style: Theme.of(context).textTheme.headlineSmall,),
              SizedBox(height: 8,),
              Text(description,style: Theme.of(context).textTheme.bodySmall,),
              SizedBox(height: 16,),
              ElevatedButton(onPressed: (){
                Navigator.pop(context);
              }, child: Text("Close",style: Theme.of(context).textTheme.headlineMedium,))
            ],
          ),
        ),
      );
    });
  }

  void handleError(Object error) {
    if(error is PlatformException){
      showError(error.code, error.message.toString());
      return;
    }
    showError('', error.toString());
  }

}