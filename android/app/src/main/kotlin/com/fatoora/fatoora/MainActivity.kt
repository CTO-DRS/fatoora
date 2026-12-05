package com.fatoora.fatoora

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/// نشاط التطبيق الرئيسي مع قنوات إخفاء المعاينة وخزنة مفاتيح AI المشفرة.
class MainActivity : FlutterActivity() {

    private val securityChannel = "fatoora/security"
    private val aiVaultChannel = "fatoora/ai_vault"
    private val keyStoreName = "AndroidKeyStore"
    private val preferencesName = "fatoora_ai_keys_v1"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, securityChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecureFlag" -> {
                        val hide = call.argument<Boolean>("hide") ?: false
                        runOnUiThread {
                            if (hide) {
                                window.setFlags(
                                    WindowManager.LayoutParams.FLAG_SECURE,
                                    WindowManager.LayoutParams.FLAG_SECURE
                                )
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            }
                            result.success(true)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, aiVaultChannel)
            .setMethodCallHandler { call, result ->
                try {
                    val provider = call.argument<String>("provider")
                    // القائمة البيضاء: مزودا الذكاء الاصطناعي + مفتاحا ختم
                    // ZATCA ('zatca' لمادة التوقيع و'zatca_csid' لرمز الاعتماد
                    // CSID). إصلاح المرحلة 0: كان الرفض هنا يفشل قناة الخزنة
                    // عند طلب مفاتيح ZATCA فيتعطل التوقيع والإبلاغ على أندرويد.
                    if (provider !in listOf("gemini", "openrouter", "zatca", "zatca_csid")) {
                        result.error("invalid_provider", "Unsupported provider", null)
                        return@setMethodCallHandler
                    }
                    val storageKey = "api_key_$provider"
                    val preferences = getSharedPreferences(preferencesName, MODE_PRIVATE)
                    when (call.method) {
                        "writeKey" -> {
                            val value = call.argument<String>("key")
                            if (value.isNullOrBlank() || value.length > 4096) {
                                result.error("invalid_key", "Invalid API key", null)
                                return@setMethodCallHandler
                            }
                            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                            cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey(provider!!))
                            val iv = cipher.iv
                            val encrypted = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
                            val packed = byteArrayOf(iv.size.toByte()) + iv + encrypted
                            val encoded = Base64.encodeToString(packed, Base64.NO_WRAP)
                            preferences.edit().putString(storageKey, encoded).apply()
                            result.success(true)
                        }
                        "readKey" -> {
                            val encoded = preferences.getString(storageKey, null)
                            if (encoded == null) {
                                result.success(null)
                                return@setMethodCallHandler
                            }
                            val packed = Base64.decode(encoded, Base64.NO_WRAP)
                            if (packed.isEmpty()) throw IllegalStateException("Empty ciphertext")
                            val ivSize = packed[0].toInt() and 0xff
                            if (ivSize < 12 || packed.size <= 1 + ivSize) {
                                throw IllegalStateException("Invalid encrypted payload")
                            }
                            val iv = packed.copyOfRange(1, 1 + ivSize)
                            val ciphertext = packed.copyOfRange(1 + ivSize, packed.size)
                            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                            cipher.init(
                                Cipher.DECRYPT_MODE,
                                getOrCreateKey(provider!!),
                                GCMParameterSpec(128, iv)
                            )
                            val clear = cipher.doFinal(ciphertext).toString(Charsets.UTF_8)
                            result.success(clear)
                        }
                        "hasKey" -> result.success(preferences.contains(storageKey))
                        "deleteKey" -> {
                            preferences.edit().remove(storageKey).apply()
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("ai_vault_error", "Secure key storage operation failed", null)
                }
            }
    }

    private fun getOrCreateKey(provider: String): SecretKey {
        val alias = "fatoora_ai_$provider"
        val keyStore = KeyStore.getInstance(keyStoreName).apply { load(null) }
        val existing = keyStore.getKey(alias, null)
        if (existing is SecretKey) return existing
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, keyStoreName)
        generator.init(
            KeyGenParameterSpec.Builder(
                alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setRandomizedEncryptionRequired(true)
                .build()
        )
        return generator.generateKey()
    }
}
