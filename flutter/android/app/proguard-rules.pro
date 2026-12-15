# TensorFlow Lite GPU (tflite_flutter, packages/ai_engine): these optional
# classes are not in the GPU library. The release build (R8) stops without this.
-dontwarn org.tensorflow.lite.gpu.GpuDelegateFactory$Options$GpuBackend
-dontwarn org.tensorflow.lite.gpu.GpuDelegateFactory$Options
