package app.axrtube.android.parcel

import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

/** Ждёт устройство, ждёт разрешения, идёт, дошла, застряла. */
enum class Stage { waiting, asking, moving, done, stuck }

/** Посылка, какой её видит человек. */
data class Parcel(
    val id: String,
    val isMine: Boolean,
    val peer: String,
    val peerName: String,
    val title: String,
    val files: Int = 0,
    val size: Long = 0,
    val done: Long = 0,
    val stage: Stage = Stage.waiting,
    val problem: String? = null,
    /** Где лежит принятое. */
    val places: List<String> = emptyList(),
    val at: Long = System.currentTimeMillis(),
    /** Что отправляем. */
    val chosen: List<String> = emptyList(),
)

/** Всё, что должно пережить перезапуск. */
class Ledger(private val file: File) {
    var me: String = UUID.randomUUID().toString().uppercase()
        private set
    var parcels = listOf<Parcel>()

    /** Пропуска, которые выдали мы, и которые выдали нам. */
    val given = mutableMapOf<String, String>()
    val held = mutableMapOf<String, String>()

    /** Принятое целиком: отправитель мог не услышать, что всё дошло. */
    var received = listOf<String>()

    init {
        runCatching { JSONObject(file.readText()) }.getOrNull()?.let(::read)
        save()
    }

    private fun read(all: JSONObject) {
        me = all.getString("me")
        parcels = all.getJSONArray("parcels").objects().map {
            val stage = Stage.valueOf(it.getString("stage"))
            Parcel(
                it.getString("id"), it.getBoolean("mine"), it.getString("peer"), it.getString("peerName"), it.getString("title"),
                it.getInt("files"), it.getLong("size"), it.getLong("done"),
                if (stage == Stage.moving || stage == Stage.asking) Stage.waiting else stage,
                it.optString("problem").ifEmpty { null }, it.getJSONArray("places").strings(), it.getLong("at"), it.getJSONArray("chosen").strings(),
            )
        }
        for ((name, map) in listOf("given" to given, "held" to held)) {
            val from = all.getJSONObject(name)
            from.keys().forEach { map[it] = from.getString(it) }
        }
        received = all.getJSONArray("received").strings()
    }

    fun save() {
        received = received.takeLast(REMEMBERED * 5)
        val over = parcels.filter { it.stage == Stage.done }.sortedByDescending { it.at }.drop(REMEMBERED).map { it.id }.toSet()
        parcels = parcels.filter { it.id !in over }
        val list = JSONArray(parcels.map {
            JSONObject().put("id", it.id).put("mine", it.isMine).put("peer", it.peer).put("peerName", it.peerName).put("title", it.title)
                .put("files", it.files).put("size", it.size).put("done", it.done).put("stage", it.stage.name).putOpt("problem", it.problem)
                .put("places", JSONArray(it.places)).put("at", it.at).put("chosen", JSONArray(it.chosen))
        })
        val all = JSONObject().put("me", me).put("parcels", list).put("given", JSONObject(given.toMap()))
            .put("held", JSONObject(held.toMap())).put("received", JSONArray(received))
        file.parentFile?.mkdirs()
        // Пишем рядом и подменяем: вылет посреди записи не испортит прежнюю.
        val fresh = File(file.path + ".new")
        fresh.writeText(all.toString())
        fresh.renameTo(file)
    }

    private companion object {
        const val REMEMBERED = 100
    }
}
