package com.jarvis.hud

import android.Manifest
import android.app.ActivityManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Environment
import android.os.StatFs
import android.provider.AlarmClock
import android.provider.ContactsContract
import android.telephony.TelephonyManager
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SYSTEM_CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "getDiagnostics" -> result.success(collectDiagnostics())
                        "launchApp" -> result.success(launchApp(call.argument<String>("name").orEmpty()))
                        "openUri" -> result.success(
                            openUri(call.argument<String>("uri").orEmpty(), call.argument<String>("package"))
                        )
                        "setAlarm" -> result.success(
                            setAlarm(
                                call.argument<Int>("hour") ?: 0,
                                call.argument<Int>("minute") ?: 0,
                                call.argument<String>("label").orEmpty()
                            )
                        )
                        "setTimer" -> result.success(
                            setTimer(call.argument<Int>("seconds") ?: 0, call.argument<String>("label").orEmpty())
                        )
                        "dial" -> result.success(
                            dial(call.argument<String>("number").orEmpty(), call.argument<Boolean>("direct") ?: false)
                        )
                        "composeSms" -> result.success(
                            composeSms(call.argument<String>("number").orEmpty(), call.argument<String>("body").orEmpty())
                        )
                        "findContacts" -> result.success(findContacts(call.argument<String>("query").orEmpty()))
                        "setBrightness" -> result.success(setBrightness(call.argument<Double>("level") ?: -1.0))
                        "setTorch" -> result.success(setTorch(call.argument<Boolean>("on") ?: false))
                        "setVolume" -> result.success(setVolume(call.argument<Int>("percent") ?: -1))
                        else -> result.notImplemented()
                    }
                } catch (e: Throwable) {
                    result.error("ACTION_FAILED", e.message ?: e.javaClass.simpleName, null)
                }
            }
    }

    // ------------------------------------------------------------------ diagnostics

    private fun collectDiagnostics(): HashMap<String, Any?> {
        val out = HashMap<String, Any?>()

        val activityManager = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val memoryInfo = ActivityManager.MemoryInfo()
        activityManager.getMemoryInfo(memoryInfo)
        out["ramTotalMb"] = memoryInfo.totalMem / BYTES_PER_MB
        out["ramAvailMb"] = memoryInfo.availMem / BYTES_PER_MB

        val stat = StatFs(Environment.getDataDirectory().path)
        out["storageTotalMb"] = stat.totalBytes / BYTES_PER_MB
        out["storageFreeMb"] = stat.availableBytes / BYTES_PER_MB

        collectNetwork(out)
        return out
    }

    private fun collectNetwork(out: HashMap<String, Any?>) {
        var link = "NONE"
        var level = -1
        var rssi: Int? = null

        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val network = cm.activeNetwork
        val caps = if (network != null) cm.getNetworkCapabilities(network) else null

        if (caps != null) {
            when {
                caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> {
                    link = "WIFI"
                    val reading = readWifiRssi()
                    if (reading != null) {
                        rssi = reading
                        level = wifiLevel(reading)
                    }
                }
                caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> {
                    link = "CELL"
                    level = readCellLevel()
                }
                caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> link = "ETHERNET"
                caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> link = "VPN"
                else -> link = "OTHER"
            }
        }

        out["linkType"] = link
        out["signalLevel"] = level
        out["rssiDbm"] = rssi
    }

    @Suppress("DEPRECATION")
    private fun readWifiRssi(): Int? {
        return try {
            val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            val rssi = wifiManager.connectionInfo?.rssi
            if (rssi != null && rssi > -127) rssi else null
        } catch (e: Throwable) {
            null
        }
    }

    private fun wifiLevel(rssi: Int): Int = when {
        rssi >= -55 -> 4
        rssi >= -65 -> 3
        rssi >= -75 -> 2
        rssi >= -85 -> 1
        else -> 0
    }

    private fun readCellLevel(): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return -1
        return try {
            val telephony = getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager
            telephony.signalStrength?.level ?: -1
        } catch (e: Throwable) {
            -1
        }
    }

    // ------------------------------------------------------------------ app launcher

    private fun normalize(value: String): String =
        value.lowercase()
            .replace(Regex("[^\\p{L}\\p{N} ]"), " ")
            .replace(Regex("\\s+"), " ")
            .trim()

    private fun scoreLabel(label: String, wanted: String, packageName: String): Int {
        if (label.isEmpty() || wanted.isEmpty()) return 0
        return when {
            label == wanted -> 100
            label.startsWith(wanted) -> 85 - minOf(20, label.length - wanted.length)
            wanted.startsWith(label) && label.length >= 3 -> 70
            label.contains(wanted) && wanted.length >= 3 -> 60
            wanted.length >= 4 && packageName.lowercase().contains(wanted.replace(" ", "")) -> 55
            else -> 0
        }
    }

    @Suppress("DEPRECATION")
    private fun launchApp(query: String): String? {
        val spoken = normalize(query)
        if (spoken.isEmpty()) return null
        val wanted = APP_ALIASES[spoken] ?: spoken

        val pm = packageManager
        val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val candidates = pm.queryIntentActivities(launcher, 0)

        var bestPackage: String? = null
        var bestLabel: String? = null
        var bestScore = 0
        for (info in candidates) {
            val label = info.loadLabel(pm).toString()
            val packageName = info.activityInfo.packageName
            val score = scoreLabel(normalize(label), wanted, packageName)
            if (score > bestScore) {
                bestScore = score
                bestPackage = packageName
                bestLabel = label
            }
        }

        if (bestPackage == null || bestScore < 50) return null
        val intent = pm.getLaunchIntentForPackage(bestPackage) ?: return null
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(intent)
        return bestLabel
    }

    // ------------------------------------------------------------------ deep links

    private fun openUri(uri: String, packageName: String?): Boolean {
        if (uri.isEmpty()) return false
        return try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(uri))
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            if (!packageName.isNullOrEmpty()) intent.setPackage(packageName)
            startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        } catch (e: SecurityException) {
            false
        }
    }

    // ------------------------------------------------------------------ alarms and timers

    private fun setAlarm(hour: Int, minute: Int, label: String): Boolean {
        val intent = Intent(AlarmClock.ACTION_SET_ALARM).apply {
            putExtra(AlarmClock.EXTRA_HOUR, hour)
            putExtra(AlarmClock.EXTRA_MINUTES, minute)
            putExtra(AlarmClock.EXTRA_SKIP_UI, true)
            if (label.isNotEmpty()) putExtra(AlarmClock.EXTRA_MESSAGE, label)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        } catch (e: SecurityException) {
            false
        }
    }

    private fun setTimer(seconds: Int, label: String): Boolean {
        if (seconds <= 0) return false
        val intent = Intent(AlarmClock.ACTION_SET_TIMER).apply {
            putExtra(AlarmClock.EXTRA_LENGTH, seconds)
            putExtra(AlarmClock.EXTRA_SKIP_UI, true)
            if (label.isNotEmpty()) putExtra(AlarmClock.EXTRA_MESSAGE, label)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        } catch (e: SecurityException) {
            false
        }
    }

    // ------------------------------------------------------------------ calls, SMS, contacts

    private fun dial(number: String, direct: Boolean): Boolean {
        if (number.isEmpty()) return false
        val canCall = direct &&
            checkSelfPermission(Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED
        val action = if (canCall) Intent.ACTION_CALL else Intent.ACTION_DIAL
        val intent = Intent(action, Uri.fromParts("tel", number, null))
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        } catch (e: SecurityException) {
            false
        }
    }

    private fun composeSms(number: String, body: String): Boolean {
        if (number.isEmpty()) return false
        val intent = Intent(Intent.ACTION_SENDTO, Uri.fromParts("smsto", number, null))
        intent.putExtra("sms_body", body)
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        } catch (e: SecurityException) {
            false
        }
    }

    private fun findContacts(query: String): List<Map<String, String>> {
        if (query.isBlank()) return emptyList()
        if (checkSelfPermission(Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED) {
            return emptyList()
        }

        val matches = ArrayList<Map<String, String>>()
        val seen = HashSet<String>()
        val projection = arrayOf(
            ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
            ContactsContract.CommonDataKinds.Phone.NUMBER
        )
        val selection = "${ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME} LIKE ?"

        contentResolver.query(
            ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
            projection,
            selection,
            arrayOf("%$query%"),
            "${ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME} ASC"
        )?.use { cursor ->
            while (cursor.moveToNext() && matches.size < MAX_CONTACT_MATCHES) {
                val name = cursor.getString(0)
                val number = cursor.getString(1)
                if (name == null || number == null) continue
                val digits = number.filter { it.isDigit() }
                if (digits.isEmpty() || !seen.add(digits)) continue
                matches.add(mapOf("name" to name, "number" to number))
            }
        }
        return matches
    }

    // ------------------------------------------------------------------ hardware

    private fun setBrightness(level: Double): Boolean {
        val params = window.attributes
        params.screenBrightness = if (level < 0.0) {
            WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
        } else {
            level.toFloat().coerceIn(0.01f, 1.0f)
        }
        window.attributes = params
        return true
    }

    private fun setTorch(on: Boolean): Boolean {
        val manager = getSystemService(Context.CAMERA_SERVICE) as CameraManager
        var torchId: String? = null
        for (id in manager.cameraIdList) {
            val characteristics = manager.getCameraCharacteristics(id)
            val hasFlash = characteristics.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
            val facing = characteristics.get(CameraCharacteristics.LENS_FACING)
            if (hasFlash && facing == CameraCharacteristics.LENS_FACING_BACK) {
                torchId = id
                break
            }
        }
        if (torchId == null) {
            throw IllegalStateException("This device has no flash unit")
        }
        manager.setTorchMode(torchId, on)
        return true
    }

    private fun setVolume(percent: Int): Boolean {
        if (percent < 0) return false
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        val index = Math.round(max * percent.coerceIn(0, 100) / 100.0f)
        audio.setStreamVolume(AudioManager.STREAM_MUSIC, index, AudioManager.FLAG_SHOW_UI)
        return true
    }

    companion object {
        private const val SYSTEM_CHANNEL = "com.jarvis.hud/system"
        private const val BYTES_PER_MB = 1024L * 1024L
        private const val MAX_CONTACT_MATCHES = 8

        private val APP_ALIASES = mapOf(
            "insta" to "instagram",
            "ig" to "instagram",
            "fb" to "facebook",
            "yt" to "youtube",
            "you tube" to "youtube",
            "whats app" to "whatsapp",
            "google maps" to "maps",
            "gmaps" to "maps",
            "google photos" to "photos",
            "gallery" to "photos",
            "play store" to "play store",
            "google play" to "play store",
            "google chrome" to "chrome",
            "browser" to "chrome",
            "mail" to "gmail",
            "email" to "gmail",
            "clock" to "clock",
            "phone" to "phone",
            "dialer" to "phone",
            "messages" to "messages",
            "sms" to "messages",
            "texts" to "messages"
        )
    }
}
