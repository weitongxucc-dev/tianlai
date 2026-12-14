package app.yanzhen.tianlai

import android.content.Context
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// Stores the Supabase Auth session JSON encrypted with the Android Keystore.
/// The session holds the signed-in owner, email and tokens; nothing here is
/// written to logs or shared backups.
class SupabaseSessionBridge(context: Context) {
    private val preferences = context.getSharedPreferences("supabase_session", Context.MODE_PRIVATE)
    private val validScope = Regex("v1-[a-f0-9]{64}")

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            // A separate method contract prevents older clients from accidentally
            // addressing the legacy slot when an account scope is malformed.
            val scoped = call.method in setOf("readAccount", "saveAccount", "clearAccount")
            val suffix = if (scoped) {
                val scope = call.argument<String>("scope")
                require(scope != null && validScope.matches(scope)) { "资料库标识无效" }
                "_$scope"
            } else ""
            val alias = "tianlai_supabase_session_key$suffix"
            val slot = "session$suffix"
            when (if (scoped) call.method.removeSuffix("Account") else call.method) {
                "read" -> result.success(
                    KeystoreCrypto.decrypt(alias, preferences.getString(slot, null))
                )
                "save" -> {
                    val session = if (scoped) call.argument<String>("session") else call.arguments as? String
                    check(!session.isNullOrBlank()) { "会话内容为空" }
                    check(
                        preferences.edit()
                            .putString(slot, KeystoreCrypto.encrypt(alias, session))
                            .commit()
                    ) { "会话未能保存" }
                    result.success(true)
                }
                "clear" -> {
                    check(preferences.edit().remove(slot).commit()) { "会话未能清除" }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        } catch (_: Exception) {
            result.error("supabase_session", "同步会话不可用", null)
        }
    }
}
