package app.yanzhen.tianlai

import android.content.Context
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class AiConfigBridge(private val context: Context) {
    private val validScope = Regex("v1-[a-f0-9]{64}")

    // 接口地址与模型名不是凭据，明文保存；凭据仍走 Keystore。
    private val plainKeys = listOf(
        "minimaxBaseUrl",
        "deepseekBaseUrl",
        "transcriptionEndpoint",
        "transcriptionModel",
        "minimaxPolishModel",
        "deepseekPolishModel",
        "ttsModel",
    )

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            val scoped = call.method in setOf("readAccount", "saveAccount", "clearAccount")
            val scope = call.argument<String>("scope")
            val suffix = if (scoped) {
                require(scope != null && validScope.matches(scope))
                "_$scope"
            } else {
                require(scope == null)
                ""
            }
            // The unsuffixed file and key belong only to the original installation.
            val preferences = context.getSharedPreferences("ai_config$suffix", Context.MODE_PRIVATE)
            val alias = "tianlai_ai_config_key$suffix"
            when (if (scoped) call.method.removeSuffix("Account") else call.method) {
                "read" -> {
                    val values = mutableMapOf<String, Any?>(
                        "minimaxApiKey" to KeystoreCrypto.decrypt(alias, preferences.getString("minimax", null)),
                        "minimaxCloneApiKey" to KeystoreCrypto.decrypt(alias, preferences.getString("minimaxClone", null)),
                        "deepseekApiKey" to KeystoreCrypto.decrypt(alias, preferences.getString("deepseek", null)),
                    )
                    for (name in plainKeys) values[name] = preferences.getString(name, null)
                    values["useBuildDefaults"] = !scoped && preferences.getBoolean("useBuildDefaults", true)
                    result.success(values)
                }
                "save" -> {
                    val editor = preferences.edit()
                    call.argument<String>("minimaxApiKey")?.trim()?.takeIf { it.isNotEmpty() }?.let {
                        editor.putString("minimax", KeystoreCrypto.encrypt(alias, it))
                    }
                    call.argument<String>("minimaxCloneApiKey")?.trim()?.takeIf { it.isNotEmpty() }?.let {
                        editor.putString("minimaxClone", KeystoreCrypto.encrypt(alias, it))
                    }
                    call.argument<String>("deepseekApiKey")?.trim()?.takeIf { it.isNotEmpty() }?.let {
                        editor.putString("deepseek", KeystoreCrypto.encrypt(alias, it))
                    }
                    for (name in plainKeys) {
                        val value = call.argument<String>(name) ?: continue
                        val trimmed = value.trim()
                        // 空串表示恢复默认，移除存储项。
                        if (trimmed.isEmpty()) editor.remove(name) else editor.putString(name, trimmed)
                    }
                    check(editor.commit()) { "AI 配置未能保存" }
                    result.success(true)
                }
                "clear" -> {
                    check(preferences.edit().clear().putBoolean("useBuildDefaults", false).commit()) { "AI 配置未能清除" }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        } catch (_: Exception) {
            result.error("ai_config", "AI 配置不可用", null)
        }
    }
}
