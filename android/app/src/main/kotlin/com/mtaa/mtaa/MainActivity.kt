package com.mtaa.mtaa

import android.Manifest
import android.content.pm.PackageManager
import android.database.Cursor
import android.provider.ContactsContract
import android.content.Intent
import android.net.Uri
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Vibrator
import android.os.VibrationEffect
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "mtaa/native"
    private var pendingContacts: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "saveSession" -> {
                    val prefs = getSharedPreferences("mtaa_session", MODE_PRIVATE)
                    prefs.edit().putString("token", call.argument<String>("token"))
                        .putString("user", call.argument<String>("user")).apply()
                    result.success(true)
                }
                "getSession" -> {
                    val prefs = getSharedPreferences("mtaa_session", MODE_PRIVATE)
                    result.success(mapOf("token" to prefs.getString("token", null), "user" to prefs.getString("user", null)))
                }
                "clearSession" -> {
                    getSharedPreferences("mtaa_session", MODE_PRIVATE).edit().clear().apply()
                    result.success(true)
                }
                "openUrl" -> {
                    val raw = call.argument<String>("url") ?: ""
                    val uri = Uri.parse(raw)
                    if (uri.scheme != "https" && uri.scheme != "http") {
                        result.error("INVALID_URL", "Only web links can be opened.", null)
                    } else {
                        startActivity(Intent(Intent.ACTION_VIEW, uri))
                        result.success(true)
                    }
                }
                "playTone" -> {
                    val tone = call.argument<String>("tone") ?: "message"
                    val generator = ToneGenerator(AudioManager.STREAM_NOTIFICATION, 80)
                    val type = when (tone) {
                        "classic", "notification" -> ToneGenerator.TONE_PROP_ACK
                        "soft" -> ToneGenerator.TONE_PROP_BEEP
                        "call" -> ToneGenerator.TONE_SUP_RINGTONE
                        else -> ToneGenerator.TONE_PROP_BEEP2
                    }
                    generator.startTone(type, if (tone == "call") 900 else 220)
                    Handler(Looper.getMainLooper()).postDelayed({ generator.release() }, if (tone == "call") 1000 else 300)
                    result.success(true)
                }
                "vibrate" -> {
                    val duration = (call.argument<Number>("duration")?.toLong() ?: 250L).coerceIn(50L, 1000L)
                    val vibrator = getSystemService(VIBRATOR_SERVICE) as Vibrator
                    if (vibrator.hasVibrator()) {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) vibrator.vibrate(VibrationEffect.createOneShot(duration, VibrationEffect.DEFAULT_AMPLITUDE))
                        else vibrator.vibrate(duration)
                    }
                    result.success(true)
                }
                "setAppIcon" -> {
                    val icon = call.argument<Int>("icon") ?: 0
                    try {
                        setLauncherIcon(icon)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ICON_CHANGE_FAILED", e.message, null)
                    }
                }
                "getContacts" -> getContacts(result)
                else -> result.notImplemented()
            }
        }
    }

    private fun setLauncherIcon(icon: Int) {
        val aliases = listOf(
            "$packageName.MainActivityClassic",
            "$packageName.MainActivityBubble",
            "$packageName.MainActivityMinimal"
        )
        val selected = icon.coerceIn(0, 2)
        aliases.forEachIndexed { index, className ->
            packageManager.setComponentEnabledSetting(
                android.content.ComponentName(this, className),
                if (index == selected) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP
            )
        }
    }

    private fun getContacts(result: MethodChannel.Result) {
        if (checkSelfPermission(Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED) {
            pendingContacts = result
            ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.READ_CONTACTS), 4102)
            return
        }
        try {
            val items = mutableListOf<Map<String, String>>()
            val cursor: Cursor? = contentResolver.query(
                ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                arrayOf(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME, ContactsContract.CommonDataKinds.Phone.NUMBER),
                null, null, ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME + " COLLATE NOCASE ASC"
            )
            cursor?.use {
                val nameIndex = it.getColumnIndex(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME)
                val phoneIndex = it.getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER)
                while (it.moveToNext()) {
                    val name = it.getString(nameIndex) ?: ""
                    val phone = it.getString(phoneIndex) ?: ""
                    if (phone.isNotBlank()) items.add(mapOf("name" to name, "phone" to phone))
                }
            }
            result.success(items)
        } catch (e: Exception) {
            result.error("CONTACTS_ERROR", e.message, null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 4102) {
            val callback = pendingContacts
            pendingContacts = null
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                if (callback != null) getContacts(callback)
            } else callback?.error("PERMISSION_DENIED", "Allow MTAA to access your saved contacts.", null)
        }
    }
}
