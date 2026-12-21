package ru.myfamily.app

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.app.Activity
import android.content.pm.PackageManager
import android.media.RingtoneManager
import android.net.Uri
import android.os.Bundle
import android.provider.ContactsContract
import android.provider.OpenableColumns
import android.provider.Settings
import java.io.File
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.ExifInterface
import android.graphics.Matrix
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    private lateinit var alerts: CallAlertManager
    private var alertChannel: MethodChannel? = null
    private var pendingCallAction: String? = null
    private var dartReady = false
    private var pickResult: MethodChannel.Result? = null

    private val REQ_PICK_RINGTONE = 7101
    private val REQ_PICK_AUDIO = 7102
    private val REQ_PICK_AVATAR = 7103
    private var avatarKey: String = "contact"

    override fun onCreate(savedInstanceState: Bundle?) {
        alerts = CallAlertManager(this)
        super.onCreate(savedInstanceState)
        handleCallIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleCallIntent(intent)
    }

    // Нажатие «Принять» / «Сбросить» в уведомлении о звонке.
    private fun handleCallIntent(intent: Intent?) {
        val action = intent?.getStringExtra(CallAlertManager.EXTRA_CALL_ACTION) ?: return
        intent.removeExtra(CallAlertManager.EXTRA_CALL_ACTION)
        if (action == "accept" || action == "decline") {
            alerts.stopAll()
            if (dartReady && alertChannel != null) {
                alertChannel!!.invokeMethod("callAction", action)
            } else {
                pendingCallAction = action
            }
        }
    }

    override fun onDestroy() {
        if (isFinishing) alerts.stopAll()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        configureAlerts(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ru.myfamily.app/native")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getContacts" -> getContacts(result)
                    "sendSms" -> sendSms(
                        call.argument<String>("number") ?: "",
                        call.argument<String>("text") ?: "",
                        result
                    )
                    "shareText" -> shareText(call.argument<String>("text") ?: "", result)
                    "pickAvatarPhoto" -> pickAvatarPhoto(call.argument<String>("contactKey") ?: "contact", result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun configureAlerts(flutterEngine: FlutterEngine) {
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ru.myfamily.app/call_alert")
        alertChannel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "startIncomingRing" -> {
                    alerts.startIncomingRing(
                        call.argument<String>("callerName") ?: "",
                        call.argument<String>("ringtoneUri"),
                        call.argument<Boolean>("isVideo") ?: false
                    )
                    result.success(null)
                }
                "startOutgoingTone" -> { alerts.startOutgoingTone(); result.success(null) }
                "stopAll" -> { alerts.stopAll(); result.success(null) }
                "previewRingtone" -> {
                    alerts.previewRingtone(call.argument<String>("ringtoneUri"))
                    result.success(null)
                }
                "stopPreview" -> { alerts.stopPreview(); result.success(null) }
                "openBatterySettings" -> openBatterySettings(result)
                "pickSystemRingtone" -> pickSystemRingtone(call.argument<String>("currentUri"), result)
                "pickAudioFile" -> pickAudioFile(result)
                "getPendingCallAction" -> {
                    dartReady = true
                    val p = pendingCallAction
                    pendingCallAction = null
                    result.success(p)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun openBatterySettings(result: MethodChannel.Result) {
        try {
            val i = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + packageName))
            startActivity(i)
            result.success(null)
        } catch (e: Exception) {
            try {
                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                result.success(null)
            } catch (e2: Exception) {
                result.error("settings_failed", "Не удалось открыть настройки", null)
            }
        }
    }

    private fun pickSystemRingtone(currentUri: String?, result: MethodChannel.Result) {
        if (pickResult != null) { result.error("busy", "Выбор уже открыт", null); return }
        try {
            val i = Intent(RingtoneManager.ACTION_RINGTONE_PICKER)
            i.putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_RINGTONE)
            i.putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, true)
            i.putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false)
            i.putExtra(RingtoneManager.EXTRA_RINGTONE_TITLE, "Мелодия звонка")
            if (!currentUri.isNullOrBlank() && currentUri.startsWith("content://")) {
                i.putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, Uri.parse(currentUri))
            }
            pickResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(i, REQ_PICK_RINGTONE)
        } catch (e: Exception) {
            pickResult = null
            result.error("pick_failed", "Не удалось открыть выбор мелодии", null)
        }
    }

    private fun pickAudioFile(result: MethodChannel.Result) {
        if (pickResult != null) { result.error("busy", "Выбор уже открыт", null); return }
        try {
            val i = Intent(Intent.ACTION_OPEN_DOCUMENT)
            i.addCategory(Intent.CATEGORY_OPENABLE)
            i.type = "audio/*"
            pickResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(i, REQ_PICK_AUDIO)
        } catch (e: Exception) {
            pickResult = null
            result.error("pick_failed", "Не удалось открыть выбор файла", null)
        }
    }

    // Выбор фото контакта из галереи (системный выбор изображений).
    private fun pickAvatarPhoto(contactKey: String, result: MethodChannel.Result) {
        if (pickResult != null) { result.error("busy", "Выбор уже открыт", null); return }
        try {
            avatarKey = contactKey
            val i = Intent(Intent.ACTION_OPEN_DOCUMENT)
            i.addCategory(Intent.CATEGORY_OPENABLE)
            i.type = "image/*"
            pickResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(i, REQ_PICK_AVATAR)
        } catch (e: Exception) {
            pickResult = null
            result.error("pick_failed", "Не удалось открыть галерею", null)
        }
    }

    // Читает картинку, поворачивает по EXIF, обрезает по центру в квадрат 256×256 и сохраняет JPEG (82%).
    private fun saveAvatar(uri: Uri, key: String): String {
        val size = 256
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw IllegalStateException("bad image")
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= size && bounds.outHeight / (sample * 2) >= size) sample *= 2
        val opts = BitmapFactory.Options().apply { inSampleSize = sample }
        val decoded = contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, opts) }
            ?: throw IllegalStateException("decode failed")
        var degrees = 0
        try {
            contentResolver.openInputStream(uri)?.use {
                val orientation = ExifInterface(it).getAttributeInt(
                    ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL
                )
                degrees = when (orientation) {
                    ExifInterface.ORIENTATION_ROTATE_90 -> 90
                    ExifInterface.ORIENTATION_ROTATE_180 -> 180
                    ExifInterface.ORIENTATION_ROTATE_270 -> 270
                    else -> 0
                }
            }
        } catch (_: Exception) {
        }
        val side = minOf(decoded.width, decoded.height)
        val x = (decoded.width - side) / 2
        val y = (decoded.height - side) / 2
        val matrix = Matrix()
        matrix.postScale(size.toFloat() / side, size.toFloat() / side)
        if (degrees != 0) matrix.postRotate(degrees.toFloat())
        val out = Bitmap.createBitmap(decoded, x, y, side, side, matrix, true)
        val safe = key.replace(Regex("[^A-Za-z0-9_-]"), "_").ifBlank { "contact" }
        val dir = File(filesDir, "avatars")
        dir.mkdirs()
        // Старые версии этого фото удаляем; в имени — время, чтобы Flutter не показывал кэш.
        dir.listFiles()?.forEach { if (it.name.startsWith(safe + "_")) it.delete() }
        val dest = File(dir, safe + "_" + System.currentTimeMillis() + ".jpg")
        dest.outputStream().use { out.compress(Bitmap.CompressFormat.JPEG, 82, it) }
        return dest.absolutePath
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQ_PICK_AVATAR) {
            val result = pickResult
            pickResult = null
            if (result == null) return
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                result.success(null)
                return
            }
            val key = avatarKey
            executor.execute {
                try {
                    val path = saveAvatar(uri, key)
                    runOnUiThread { result.success(path) }
                } catch (e: Exception) {
                    runOnUiThread { result.error("photo_failed", "Не удалось обработать фото", null) }
                }
            }
            return
        }
        if (requestCode != REQ_PICK_RINGTONE && requestCode != REQ_PICK_AUDIO) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pickResult
        pickResult = null
        if (result == null) return
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(null)
            return
        }
        if (requestCode == REQ_PICK_RINGTONE) {
            @Suppress("DEPRECATION")
            val uri: Uri? = data.getParcelableExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
            if (uri == null) { result.success(null); return }
            var title = "Мелодия"
            try {
                title = RingtoneManager.getRingtone(this, uri)?.getTitle(this) ?: title
            } catch (_: Exception) {
            }
            result.success(mapOf("uri" to uri.toString(), "title" to title))
        } else {
            val uri = data.data
            if (uri == null) { result.success(null); return }
            executor.execute {
                try {
                    var name = "Свой файл"
                    contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                        if (it.moveToFirst()) {
                            val idx = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                            if (idx >= 0) it.getString(idx)?.let { n -> if (n.isNotBlank()) name = n }
                        }
                    }
                    val dest = File(filesDir, "custom_ringtone")
                    val input = contentResolver.openInputStream(uri)
                    if (input == null) {
                        runOnUiThread { result.error("copy_failed", "Не удалось открыть файл", null) }
                        return@execute
                    }
                    input.use { src -> dest.outputStream().use { out -> src.copyTo(out) } }
                    runOnUiThread {
                        result.success(mapOf("uri" to dest.absolutePath, "title" to name))
                    }
                } catch (e: Exception) {
                    runOnUiThread { result.error("copy_failed", "Не удалось скопировать файл", null) }
                }
            }
        }
    }

    // Чтение телефонной книги (нужно разрешение READ_CONTACTS, его запрашивает Flutter-часть).
    private fun getContacts(result: MethodChannel.Result) {
        val granted = packageManager.checkPermission(
            Manifest.permission.READ_CONTACTS, packageName
        ) == PackageManager.PERMISSION_GRANTED
        if (!granted) {
            result.error("no_permission", "Нет разрешения на чтение контактов", null)
            return
        }
        executor.execute {
            try {
                val list = ArrayList<Map<String, String>>()
                val seen = HashSet<String>()
                val projection = arrayOf(
                    ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                    ContactsContract.CommonDataKinds.Phone.NUMBER
                )
                val cursor = contentResolver.query(
                    ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                    projection,
                    null,
                    null,
                    ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME + " COLLATE NOCASE ASC"
                )
                cursor?.use {
                    val nameIdx = it.getColumnIndex(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME)
                    val numIdx = it.getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER)
                    while (it.moveToNext()) {
                        val name = (if (nameIdx >= 0) it.getString(nameIdx) else null) ?: ""
                        val number = (if (numIdx >= 0) it.getString(numIdx) else null) ?: ""
                        if (number.isBlank()) continue
                        val key = name.lowercase() + "|" + number.filter { ch -> ch.isDigit() }
                        if (seen.add(key)) {
                            list.add(mapOf("name" to name.ifBlank { number }, "number" to number.trim()))
                        }
                    }
                }
                runOnUiThread { result.success(list) }
            } catch (e: Exception) {
                runOnUiThread { result.error("read_failed", "Не удалось прочитать контакты", null) }
            }
        }
    }

    // Стандартное приложение SMS с подставленными номером и текстом.
    private fun sendSms(number: String, text: String, result: MethodChannel.Result) {
        try {
            val clean = number.filter { it.isDigit() || it == '+' }
            val intent = Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:" + clean))
            intent.putExtra("sms_body", text)
            startActivity(intent)
            result.success(null)
        } catch (e: ActivityNotFoundException) {
            result.error("no_sms_app", "На телефоне нет приложения для SMS", null)
        } catch (e: Exception) {
            result.error("sms_failed", "Не удалось открыть SMS", null)
        }
    }

    // Системное меню «Поделиться» (WhatsApp, Telegram, почта и т. д.).
    private fun shareText(text: String, result: MethodChannel.Result) {
        try {
            val send = Intent(Intent.ACTION_SEND)
            send.type = "text/plain"
            send.putExtra(Intent.EXTRA_SUBJECT, "Приглашение в «Моя семья»")
            send.putExtra(Intent.EXTRA_TEXT, text)
            startActivity(Intent.createChooser(send, "Отправить приглашение"))
            result.success(null)
        } catch (e: Exception) {
            result.error("share_failed", "Не удалось открыть «Поделиться»", null)
        }
    }
}
