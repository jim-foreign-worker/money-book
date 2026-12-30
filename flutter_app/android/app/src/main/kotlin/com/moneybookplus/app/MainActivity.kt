package com.moneybookplus.app

import com.android.installreferrer.api.InstallReferrerClient
import com.android.installreferrer.api.InstallReferrerStateListener
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 설치한 경로(lib/services/install_source.dart). 첫 실행 때 한 번만 묻는다.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "moneybook/install_referrer")
            .setMethodCallHandler { call, result ->
                if (call.method == "get") readInstallReferrer(result) else result.notImplemented()
            }
    }

    /** Play 가 알려 준 설치 경로. Play 없이 설치했거나 읽지 못하면 null. */
    private fun readInstallReferrer(result: MethodChannel.Result) {
        val client = InstallReferrerClient.newBuilder(applicationContext).build()
        var answered = false
        fun answer(value: String?) {
            if (answered) return
            answered = true
            runCatching { client.endConnection() }
            result.success(value)
        }
        try {
            client.startConnection(object : InstallReferrerStateListener {
                override fun onInstallReferrerSetupFinished(responseCode: Int) {
                    val ok = responseCode == InstallReferrerClient.InstallReferrerResponse.OK
                    answer(if (ok) runCatching { client.installReferrer.installReferrer }.getOrNull() else null)
                }

                override fun onInstallReferrerServiceDisconnected() = answer(null)
            })
        } catch (e: Exception) {
            answer(null)
        }
    }
}
