package app.yanzhen.tianlai

import android.content.Context
import android.system.Os
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.security.KeyStore

class ConnectorCredentialStore(private val context: Context) {
    private companion object {
        val validId = Regex("[A-Za-z0-9_-]{1,128}")
        // Multiple Flutter engines in this process share files and key aliases.
        val lock = Any()
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method !in setOf("read", "write", "delete")) {
            result.notImplemented()
            return
        }
        val arguments = call.arguments as? Map<*, *>
        val id = arguments?.get("connectorId") as? String
        if (id == null || !validId.matches(id)) {
            result.error("invalid_connector_id", "连接器标识无效。", null)
            return
        }
        val secrets = arguments["secrets"] as? Map<*, *>
        if (call.method == "write" &&
            (secrets == null || secrets.any { it.key !is String || it.value !is String })
        ) {
            result.error("invalid_secrets", "凭据必须是字符串映射。", null)
            return
        }
        try {
            val value = synchronized(lock) {
                val directory = File(context.noBackupFilesDir, "connector_credentials")
                check(directory.isDirectory || directory.mkdir())
                val file = File(directory, id)
                val pending = File(directory, "$id.tmp")
                val alias = "tianlai_connector_$id"
                when (call.method) {
                    "read" -> if (file.exists()) {
                        val json = JSONObject(checkNotNull(KeystoreCrypto.decrypt(alias, file.readText())))
                        json.keys().asSequence().associateWith { json.get(it) as String }
                    } else null
                    "write" -> {
                        val encrypted = KeystoreCrypto.encrypt(alias, JSONObject(secrets!!).toString())
                        try {
                            pending.outputStream().use { stream ->
                                stream.write(encrypted.toByteArray(Charsets.US_ASCII))
                                stream.fd.sync()
                            }
                            Os.rename(pending.path, file.path)
                        } finally {
                            if (pending.exists()) check(pending.delete())
                        }
                        null
                    }
                    else -> {
                        if (pending.exists()) check(pending.delete())
                        if (file.exists()) check(file.delete())
                        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                        if (store.containsAlias(alias)) store.deleteEntry(alias)
                        null
                    }
                }
            }
            result.success(value)
        } catch (_: Exception) {
            // Cipher, JSON and filesystem exceptions must never cross the channel.
            result.error("credential_store_failure", "连接器安全存储操作失败。", null)
        }
    }
}
