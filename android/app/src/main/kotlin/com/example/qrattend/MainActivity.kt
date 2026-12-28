package com.example.qrattend

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var timetableDocuments: TimetableDocumentChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        timetableDocuments = TimetableDocumentChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        timetableDocuments?.close()
        timetableDocuments = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
