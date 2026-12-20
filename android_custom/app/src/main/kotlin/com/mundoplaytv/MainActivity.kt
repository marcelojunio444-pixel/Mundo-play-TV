package com.mundoplaytv

import android.app.UiModeManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {

    companion object {
        private const val DEVICE_CHANNEL = "mundo_play_tv/dispositivo"
        private const val UPDATE_CHANNEL = "mundo_play_tv/atualizacao"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DEVICE_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isTelevision" -> result.success(isTelevision())
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            UPDATE_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "instalarApk" -> {
                    val caminho = call.argument<String>("caminho")
                    if (caminho.isNullOrBlank()) {
                        result.error("CAMINHO_INVALIDO", "Caminho do APK ausente.", null)
                    } else {
                        instalarApk(caminho, result)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun instalarApk(caminho: String, result: MethodChannel.Result) {
        try {
            val apk = File(caminho)
            if (!apk.isFile || !apk.canRead() || apk.length() <= 0L) {
                result.error("APK_INVALIDO", "O arquivo APK não está disponível.", null)
                return
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !packageManager.canRequestPackageInstalls()
            ) {
                val configuracoes = Intent(
                    android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName")
                )
                startActivity(configuracoes)
                result.success(false)
                return
            }

            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                apk
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            result.success(true)
        } catch (erro: Exception) {
            result.error(
                "FALHA_INSTALACAO",
                erro.message ?: "Não foi possível abrir o instalador Android.",
                null
            )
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
