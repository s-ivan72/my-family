package ru.myfamily.app

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.ContactsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val executor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
                    else -> result.notImplemented()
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
