package id.paday.paday_kontak

import android.Manifest
import android.app.Activity
import android.content.ContentProviderOperation
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.ContactsContract
import android.provider.ContactsContract.CommonDataKinds.Phone
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private val permissionCode = 1001
    private val backupCode = 1002
    private var waitingPermission: Pair<MethodCall, MethodChannel.Result>? = null
    private var waitingBackup: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "paday/contacts")
            .setMethodCallHandler { call, result -> withPermission(call, result) }
    }

    private fun withPermission(call: MethodCall, result: MethodChannel.Result) {
        val needed = arrayOf(
            Manifest.permission.READ_CONTACTS,
            Manifest.permission.WRITE_CONTACTS,
        )
        if (needed.all { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }) {
            handle(call, result)
        } else if (waitingPermission != null) {
            result.error("sibuk", "Menunggu izin kontak.", null)
        } else {
            waitingPermission = call to result
            requestPermissions(needed, permissionCode)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != permissionCode) return
        val (call, result) = waitingPermission ?: return
        waitingPermission = null
        if (grantResults.isNotEmpty() &&
            grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        ) {
            handle(call, result)
        } else {
            result.error("izin", "Izin kontak ditolak.", null)
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "scan" -> background(result) { scan() }
            "delete" -> background(result) { delete(ids(call)) }
            "merge" -> background(result) { merge(ids(call)) }
            "backup" -> pickBackupFile(result)
            else -> result.notImplemented()
        }
    }

    private fun ids(call: MethodCall): List<Long> =
        call.argument<List<Number>>("ids").orEmpty().map { it.toLong() }

    private fun background(result: MethodChannel.Result, job: () -> Any?) {
        thread {
            try {
                val value = job()
                runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                runOnUiThread { result.error("gagal", e.message, null) }
            }
        }
    }

    private fun scan(): Map<String, Any> {
        val names = linkedMapOf<Long, String>()
        val numbers = hashMapOf<Long, MutableSet<String>>()
        contentResolver.query(
            Phone.CONTENT_URI,
            arrayOf(Phone.CONTACT_ID, Phone.DISPLAY_NAME, Phone.NUMBER),
            null, null, Phone.DISPLAY_NAME,
        )?.use { c ->
            while (c.moveToNext()) {
                val id = c.getLong(0)
                val number = c.getString(2) ?: continue
                names[id] = c.getString(1) ?: number
                numbers.getOrPut(id) { linkedSetOf() }.add(number)
            }
        }
        return mapOf(
            "contacts" to names.map { (id, name) ->
                mapOf("id" to id, "name" to name, "numbers" to numbers[id]!!.toList())
            },
            "whatsapp" to whatsappNumbers(),
        )
    }

    /** Nomor yang ditandai WhatsApp / WhatsApp Business di buku kontak. */
    private fun whatsappNumbers(): List<String> {
        val found = hashSetOf<String>()
        contentResolver.query(
            ContactsContract.Data.CONTENT_URI,
            arrayOf(ContactsContract.Data.DATA1),
            "${ContactsContract.Data.MIMETYPE} IN (?, ?)",
            arrayOf(
                "vnd.android.cursor.item/vnd.com.whatsapp.profile",
                "vnd.android.cursor.item/vnd.com.whatsapp.w4b.profile",
            ),
            null,
        )?.use { c ->
            while (c.moveToNext()) {
                val jid = c.getString(0) ?: continue
                if (jid.endsWith("@s.whatsapp.net")) found.add(jid.substringBefore('@'))
            }
        }
        return found.toList()
    }

    private fun lookupKey(id: Long): String? = contentResolver.query(
        ContentUris.withAppendedId(ContactsContract.Contacts.CONTENT_URI, id),
        arrayOf(ContactsContract.Contacts.LOOKUP_KEY), null, null, null,
    )?.use { if (it.moveToFirst()) it.getString(0) else null }

    private fun delete(ids: List<Long>): Int = ids.count { id ->
        val key = lookupKey(id) ?: return@count false
        val uri = Uri.withAppendedPath(ContactsContract.Contacts.CONTENT_LOOKUP_URI, key)
        contentResolver.delete(uri, null, null) > 0
    }

    /** Menautkan kontak (bisa dipisah lagi lewat aplikasi Kontak). */
    private fun merge(ids: List<Long>): Boolean {
        val raw = mutableListOf<Long>()
        for (id in ids) {
            contentResolver.query(
                ContactsContract.RawContacts.CONTENT_URI,
                arrayOf(ContactsContract.RawContacts._ID),
                "${ContactsContract.RawContacts.CONTACT_ID} = ? AND " +
                    "${ContactsContract.RawContacts.DELETED} = 0",
                arrayOf(id.toString()), null,
            )?.use { c -> while (c.moveToNext()) raw.add(c.getLong(0)) }
        }
        if (raw.size < 2) return false
        val ops = ArrayList<ContentProviderOperation>()
        for (other in raw.drop(1)) {
            ops.add(
                ContentProviderOperation
                    .newUpdate(ContactsContract.AggregationExceptions.CONTENT_URI)
                    .withValue(
                        ContactsContract.AggregationExceptions.TYPE,
                        ContactsContract.AggregationExceptions.TYPE_KEEP_TOGETHER,
                    )
                    .withValue(ContactsContract.AggregationExceptions.RAW_CONTACT_ID1, raw[0])
                    .withValue(ContactsContract.AggregationExceptions.RAW_CONTACT_ID2, other)
                    .build(),
            )
        }
        contentResolver.applyBatch(ContactsContract.AUTHORITY, ops)
        return true
    }

    private fun pickBackupFile(result: MethodChannel.Result) {
        if (waitingBackup != null) {
            result.error("sibuk", "Cadangan sedang diproses.", null)
            return
        }
        waitingBackup = result
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "text/x-vcard"
            putExtra(Intent.EXTRA_TITLE, "cadangan-kontak-${System.currentTimeMillis()}.vcf")
        }
        startActivityForResult(intent, backupCode)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != backupCode) return
        val result = waitingBackup ?: return
        waitingBackup = null
        val target = data?.data
        if (resultCode != Activity.RESULT_OK || target == null) {
            result.success(false)
            return
        }
        background(result) { writeBackup(target) }
    }

    /** Semua kontak ditulis ke .vcf. Gagal satu berarti cadangan dianggap gagal. */
    private fun writeBackup(target: Uri): Boolean {
        val keys = mutableListOf<String>()
        contentResolver.query(
            ContactsContract.Contacts.CONTENT_URI,
            arrayOf(ContactsContract.Contacts.LOOKUP_KEY), null, null, null,
        )?.use { c -> while (c.moveToNext()) keys.add(c.getString(0)) }
        check(keys.isNotEmpty()) { "Tidak ada kontak untuk dicadangkan." }
        val output = checkNotNull(contentResolver.openOutputStream(target)) {
            "File cadangan tidak bisa dibuat."
        }
        output.use { out ->
            for (key in keys) {
                val uri = Uri.withAppendedPath(ContactsContract.Contacts.CONTENT_VCARD_URI, key)
                val input = checkNotNull(contentResolver.openInputStream(uri)) {
                    "Ada kontak yang gagal dibaca."
                }
                input.use { it.copyTo(out) }
            }
        }
        return true
    }
}
