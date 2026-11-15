package app.yanzhen.tianlai

import android.content.Context
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// Stores the Supabase Auth session JSON encrypted with the Android Keystore.
/// The session holds the signed-in owner, email and tokens; nothing here is
/// written to logs or shared backups.
class SupabaseSessionBridge(context: Context) {
    private val preferences = context.getSharedPreferences("supabase_session", Context.MODE_PRIVATE)
    private val alias = "tianlai_supabase_session_key"

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "read" -> result.success(
                    KeystoreCrypto.decrypt(alias, preferences.getString("session", null))
                )
                "save" -> {
                    val session = call.arguments as? String
                    check(!session.isNullOrBlank()) { "会话内容为空" }
                    check(
                        preferences.edit()
                            .putString("session", KeystoreCrypto.encrypt(alias, session))
                            .commit()
                    ) { "会话未能保存" }
                    result.success(true)
                }
                "clear" -> {
                    check(preferences.edit().clear().commit()) { "会话未能清除" }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        } catch (failure: Exception) {
            result.error("supabase_session", failure.message ?: "同步会话不可用", null)
        }
    }
}
