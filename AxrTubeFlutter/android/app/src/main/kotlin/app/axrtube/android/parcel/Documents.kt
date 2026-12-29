package app.axrtube.android.parcel

import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.provider.OpenableColumns
import java.io.FileNotFoundException
import java.io.InputStream

/** Выбранные человеком файлы, папки и фото. Сами они не копируются. */
class Documents(private val files: ContentResolver) {
    /** Право прочесть присланное из другого приложения кончается вместе с тем экраном, а открытый файл читается и дальше. */
    private val held = mutableMapOf<String, ParcelFileDescriptor>()

    fun hold(chosen: List<Uri>) {
        for (uri in chosen) {
            val isKept = runCatching { files.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION) }.isSuccess
            if (isKept || isTree(uri)) continue
            synchronized(held) {
                if (held.size < MOST) runCatching { files.openFileDescriptor(uri, "r") }.getOrNull()?.let { held.put("$uri", it)?.close() }
            }
        }
    }

    /** Отправленное и отменённое больше не держим. */
    fun release(needed: Set<String>) = synchronized(held) {
        (held.keys - needed).forEach { held.remove(it)?.close() }
    }

    fun name(uri: Uri): String {
        val place = if (isTree(uri)) DocumentsContract.buildDocumentUriUsingTree(uri, DocumentsContract.getTreeDocumentId(uri)) else uri
        val name = runCatching {
            files.query(place, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null }
        }.getOrNull()
        // Косая черта в имени увела бы в другую папку.
        return (name ?: uri.lastPathSegment?.substringAfterLast('/')?.substringAfterLast(':')).orEmpty().ifEmpty { "Файл" }.replace('/', '_')
    }

    fun gather(id: String, chosen: List<String>): Source = try {
        Gathering().run {
            for (text in chosen) {
                val uri = Uri.parse(text)
                val root = root(name(uri))
                if (isTree(uri)) {
                    folder(root)
                    look(uri, DocumentsContract.getTreeDocumentId(uri), root)
                } else {
                    single(uri, root)
                }
            }
            source(id)
        }
    } catch (_: SecurityException) {
        throw gone()
    } catch (_: FileNotFoundException) {
        throw gone()
    }

    private fun Gathering.single(uri: Uri, name: String) {
        val (size, time) = descriptor(uri).use { it.statSize to timeOf(uri) }
        if (size < 0) throw Trouble("Файл «$name» лежит в облаке. Сначала скачайте его на телефон", isFinal = true)
        file(name, size, time) { open(uri, it) }
    }

    private fun Gathering.look(tree: Uri, folder: String, path: String) {
        val inner = mutableListOf<Pair<String, String>>()
        val columns = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE, Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED)
        files.query(DocumentsContract.buildChildDocumentsUriUsingTree(tree, folder), columns, null, null, null)?.use {
            while (it.moveToNext()) {
                val name = it.getString(1).orEmpty().replace('/', '_')
                if (name.isEmpty() || name in Gathering.litter) continue
                val place = "$path/$name"
                if (it.getString(2) == Document.MIME_TYPE_DIR) {
                    folder(place)
                    inner += it.getString(0) to place
                } else {
                    val uri = DocumentsContract.buildDocumentUriUsingTree(tree, it.getString(0))
                    file(place, it.getLong(3), it.getLong(4)) { from -> open(uri, from) }
                }
            }
        } ?: throw gone()
        inner.forEach { (id, place) -> look(tree, id, place) }
    }

    private fun timeOf(uri: Uri): Long = runCatching {
        files.query(uri, arrayOf(Document.COLUMN_LAST_MODIFIED), null, null, null)?.use { if (it.moveToFirst()) it.getLong(0) else 0 }
    }.getOrNull() ?: 0

    private fun descriptor(uri: Uri): ParcelFileDescriptor =
        synchronized(held) { held["$uri"]?.dup() } ?: files.openFileDescriptor(uri, "r") ?: throw gone()

    private fun open(uri: Uri, from: Long): InputStream {
        val stream = ParcelFileDescriptor.AutoCloseInputStream(descriptor(uri))
        // Не всякий файл умеет перематываться; у открытого раньше место чтения могло остаться в конце.
        if (runCatching { stream.channel.position(from) }.isSuccess) return stream
        var left = from
        while (left > 0) left -= stream.skip(left).also { if (it <= 0) throw FileNotFoundException() }
        return stream
    }

    private fun isTree(uri: Uri) = DocumentsContract.isTreeUri(uri)
    private fun gone() = Trouble("Исходного файла больше нет. Отправьте его ещё раз", isFinal = true)

    private companion object {
        const val MOST = 300
    }
}
