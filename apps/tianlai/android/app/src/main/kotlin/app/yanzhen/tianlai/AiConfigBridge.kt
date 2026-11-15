package app.yanzhen.tianlai

import android.content.Context
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class AiConfigBridge(context: Context) {
    private val preferences = context.getSharedPreferences("ai_config", Context.MODE_PRIVATE)
    private val alias = "tianlai_ai_config_key"

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "read" -> result.success(mapOf(
                    "minimaxApiKey" to KeystoreCrypto.decrypt(alias, preferences.getString("minimax", null)),
                    "deepseekApiKey" to KeystoreCrypto.decrypt(alias, preferences.getString("deepseek", null)),
                ))
                "save" -> {
                    val editor = preferences.edit()
                    call.argument<String>("minimaxApiKey")?.trim()?.takeIf { it.isNotEmpty() }?.let {
                        editor.putString("minimax", KeystoreCrypto.encrypt(alias, it))
                    }
                    call.argument<String>("deepseekApiKey")?.trim()?.takeIf { it.isNotEmpty() }?.let {
                        editor.putString("deepseek", KeystoreCrypto.encrypt(alias, it))
                    }
                    check(editor.commit()) { "AI 配置未能保存" }
                    result.success(true)
                }
                "clear" -> {
                    check(preferences.edit().clear().commit()) { "AI 配置未能清除" }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        } catch (failure: Exception) {
            result.error("ai_config", failure.message ?: "AI 配置不可用", null)
        }
    }
}
