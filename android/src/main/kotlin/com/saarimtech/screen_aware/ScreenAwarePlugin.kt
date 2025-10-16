package com.saarimtech.screen_aware

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.util.Log
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.Face
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetector
import com.google.mlkit.vision.face.FaceDetectorOptions
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import java.util.concurrent.Executors

class ScreenAwarePlugin: FlutterPlugin, MethodCallHandler, EventChannel.StreamHandler, ActivityAware {
  private lateinit var channel : MethodChannel
  private lateinit var eventChannel: EventChannel
  private var eventSink: EventChannel.EventSink? = null

  private var context: Context? = null
  private var activity: Activity? = null
  private var cameraProvider: ProcessCameraProvider? = null
  private var faceDetector: FaceDetector? = null
  private var isMonitoring = false
  private var sensitivity: Double = 0.7

  private var lastFaceDetectedTime: Long = 0
  private var consecutiveNoFaceCount = 0
  private val requiredConsecutiveFrames = 3

  private val cameraExecutor = Executors.newSingleThreadExecutor()
  private val coroutineScope = CoroutineScope(Dispatchers.Main)

  override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
    context = flutterPluginBinding.applicationContext
    channel = MethodChannel(flutterPluginBinding.binaryMessenger, "screen_aware")
    channel.setMethodCallHandler(this)

    eventChannel = EventChannel(flutterPluginBinding.binaryMessenger, "screen_aware_events")
    eventChannel.setStreamHandler(this)
  }

  override fun onMethodCall(call: MethodCall, result: Result) {
    when (call.method) {
      "getPlatformVersion" -> {
        result.success("Android ${android.os.Build.VERSION.RELEASE}")
      }
      "initialize" -> {
        handleInitialize(call, result)
      }
      "dispose" -> {
        handleDispose(result)
      }
      "hasPermission" -> {
        handleHasPermission(result)
      }
      "requestPermission" -> {
        handleRequestPermission(result)
      }
      "isRunning" -> {
        handleIsRunning(result)
      }
      "debugState" -> {
        handleDebugState(result)
      }
      else -> {
        result.notImplemented()
      }
    }
  }

  private fun handleInitialize(call: MethodCall, result: Result) {
    sensitivity = call.argument<Double>("sensitivity") ?: 0.7

    if (activity == null) {
      result.error("ACTIVITY_NOT_AVAILABLE", "Activity not available. Make sure plugin is attached to an activity.", null)
      return
    }

    if (!hasCameraPermission()) {
      result.error("PERMISSION_DENIED", "Camera permission required", null)
      return
    }

    if (isMonitoring) {
      stopCamera()
    }

    coroutineScope.launch {
      try {
        initializeCamera()
        result.success(null)
      } catch (e: Exception) {
        isMonitoring = false
        result.error("INITIALIZATION_FAILED", e.message, null)
      }
    }
  }

  private fun initializeCamera() {
    val cameraProviderFuture = ProcessCameraProvider.getInstance(context!!)

    cameraProviderFuture.addListener({
      try {
        cameraProvider = cameraProviderFuture.get()

        setupFaceDetector()

        startCamera()

      } catch (e: Exception) {
        isMonitoring = false
      }
    }, ContextCompat.getMainExecutor(context!!))
  }

  private fun setupFaceDetector() {
    val options = FaceDetectorOptions.Builder()
      .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
      .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_NONE)
      .setClassificationMode(FaceDetectorOptions.CLASSIFICATION_MODE_NONE)
      .setMinFaceSize(0.1f)
      .build()

    faceDetector = FaceDetection.getClient(options)
  }

  private fun startCamera() {
    val cameraProvider = cameraProvider ?: throw IllegalStateException("CameraProvider not initialized")
    val lifecycleOwner = activity as? LifecycleOwner ?: throw IllegalStateException("Activity is not a LifecycleOwner")

    cameraProvider.unbindAll()

    val cameraSelector = CameraSelector.Builder()
      .requireLensFacing(CameraSelector.LENS_FACING_FRONT)
      .build()

    val imageAnalysis = ImageAnalysis.Builder()
      .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
      .build()

    imageAnalysis.setAnalyzer(cameraExecutor) { imageProxy ->
      processImageForFaceDetection(imageProxy)
    }

    try {
      cameraProvider.bindToLifecycle(
        lifecycleOwner,
        cameraSelector,
        imageAnalysis
      )

      isMonitoring = true
      resetDetectionState()

    } catch (e: Exception) {
      isMonitoring = false
      throw e
    }
  }

  private fun stopCamera() {
    isMonitoring = false
    cameraProvider?.unbindAll()
    resetDetectionState()
  }

  private fun processImageForFaceDetection(imageProxy: ImageProxy) {
    if (!isMonitoring) {
      imageProxy.close()
      return
    }

    val mediaImage = imageProxy.image
    if (mediaImage == null) {
      imageProxy.close()
      return
    }

    val image = InputImage.fromMediaImage(mediaImage, imageProxy.imageInfo.rotationDegrees)

    faceDetector?.process(image)
      ?.addOnSuccessListener { faces ->
        handleFaceDetectionResult(faces)
        imageProxy.close()
      }
      ?.addOnFailureListener { e ->
        imageProxy.close()
      }
      ?.addOnCompleteListener {
      }
  }

  private fun handleFaceDetectionResult(faces: List<Face>) {
    val isFaceDetected = faces.isNotEmpty()
    val currentTime = System.currentTimeMillis()

    if (isFaceDetected) {
      consecutiveNoFaceCount = 0
      lastFaceDetectedTime = currentTime
      sendFaceEvent(true)
    } else {
      consecutiveNoFaceCount++

      if (consecutiveNoFaceCount >= requiredConsecutiveFrames) {
        val threshold = calculateAbsenceThreshold()
        if (currentTime - lastFaceDetectedTime > threshold) {
          sendFaceEvent(false)
        }
      }
    }
  }

  private fun sendFaceEvent(isPresent: Boolean) {
    coroutineScope.launch {
      eventSink?.success(isPresent)
    }
  }

  private fun calculateAbsenceThreshold(): Long {
    return (1000 + (2000 * sensitivity)).toLong()
  }

  private fun resetDetectionState() {
    lastFaceDetectedTime = 0
    consecutiveNoFaceCount = 0
  }

  private fun handleDispose(result: Result) {
    isMonitoring = false

    try {
      cameraProvider?.unbindAll()
    } catch (e: Exception) {
    }

    cameraProvider = null
    faceDetector?.close()
    faceDetector = null
    eventSink = null
    resetDetectionState()

    result.success(null)
  }

  private fun handleHasPermission(result: Result) {
    val hasPermission = hasCameraPermission()
    result.success(hasPermission)
  }

  private fun handleRequestPermission(result: Result) {
    result.success(false)
  }

  private fun handleIsRunning(result: Result) {
    val isCameraActuallyRunning = when {
      !isMonitoring -> false
      cameraProvider == null -> false
      activity == null -> false
      faceDetector == null -> false
      else -> true
    }

    result.success(isCameraActuallyRunning)
  }

  private fun handleDebugState(result: Result) {
    val debugInfo = """
        📊 DEBUG STATE:
        isMonitoring: $isMonitoring
        cameraProvider: ${cameraProvider != null}
        activity: ${activity != null}
        faceDetector: ${faceDetector != null}
        eventSink: ${eventSink != null}
        sensitivity: $sensitivity
    """.trimIndent()

    result.success(debugInfo)
  }

  private fun hasCameraPermission(): Boolean {
    return ContextCompat.checkSelfPermission(
      context!!,
      Manifest.permission.CAMERA
    ) == PackageManager.PERMISSION_GRANTED
  }

  override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
    eventSink = events

    coroutineScope.launch {
      events?.success(true)
    }
  }

  override fun onCancel(arguments: Any?) {
    eventSink = null
  }

  override fun onAttachedToActivity(binding: ActivityPluginBinding) {
    activity = binding.activity
  }

  override fun onDetachedFromActivityForConfigChanges() {
    activity = null
  }

  override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
    activity = binding.activity
  }

  override fun onDetachedFromActivity() {
    activity = null
  }

  override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    channel.setMethodCallHandler(null)
    eventChannel.setStreamHandler(null)
    context = null
    activity = null
  }
}