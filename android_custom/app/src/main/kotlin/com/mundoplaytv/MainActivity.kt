
package com.mundoplaytv

import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL = "mundo_play_tv/dispositivo"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL
        ).setMethodCallHandler { call, result ->

            when (call.method) {
                "isTelevision" -> {
                    result.success(isTelevision())
                }

                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    private fun isTelevision(): Boolean {
        val packageManager = applicationContext.packageManager

        val possuiLeanback = packageManager.hasSystemFeature(
            PackageManager.FEATURE_LEANBACK
        )

        val uiModeManager = getSystemService(
            Context.UI_MODE_SERVICE
        ) as? UiModeManager

        val modoTelevisao = uiModeManager?.currentModeType ==
            Configuration.UI_MODE_TYPE_TELEVISION

        return possuiLeanback || modoTelevisao
    }
}
