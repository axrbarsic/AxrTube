package app.axrtube.android.parcel

import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/** Кто звонит. Пропуск выдаёт принимающий, когда человек один раз разрешил принимать от этого устройства. */
class Hello(val id: String, val name: String, val pass: String?)

/** Как сообщения выглядят на проводе; имена полей общие с iPhone и Mac. */
object Words {
    fun of(hello: Hello) = JSONObject().put("id", hello.id).put("name", hello.name).putOpt("pass", hello.pass).toString()

    fun of(cargo: Cargo): String {
        val items = JSONArray()
        for (item in cargo.items) {
            items.put(JSONObject().put("path", item.path).put("size", item.size).put("time", item.time).apply { if (item.isProgram) put("isProgram", true) })
        }
        return JSONObject().put("id", cargo.id).put("title", cargo.title).put("items", items).put("folders", JSONArray(cargo.folders)).toString()
    }

    fun of(needs: List<Need>) = JSONArray(needs.map { JSONObject().put("index", it.index).put("from", it.from).put("print", it.print) }).toString()
    fun start(index: Int, from: Long) = JSONObject().put("index", index).put("from", from).toString()
    fun got(bytes: Long) = JSONObject().put("bytes", bytes).toString()
    fun pass(pass: String) = JSONObject().put("pass", pass).toString()
    fun of(trouble: Trouble) = JSONObject().put("text", trouble.text).put("isFinal", trouble.isFinal).toString()

    fun hello(body: ByteArray) = read(body) { Hello(it.getString("id"), it.getString("name"), it.optString("pass").ifEmpty { null }) }

    fun cargo(body: ByteArray) = read(body) { all ->
        val items = all.getJSONArray("items").objects().map {
            Item(it.getString("path"), it.getLong("size"), it.getLong("time"), it.optBoolean("isProgram"))
        }
        Cargo(all.getString("id"), all.getString("title"), items, all.getJSONArray("folders").strings())
    }

    fun needs(body: ByteArray) = try {
        JSONArray(String(body)).objects().map { Need(it.getInt("index"), it.getLong("from"), it.getString("print")) }
    } catch (_: JSONException) {
        throw strange()
    }

    fun <T> read(body: ByteArray, how: (JSONObject) -> T): T = try {
        how(JSONObject(String(body)))
    } catch (_: JSONException) {
        throw strange()
    }

    fun strange() = Trouble("Непонятный ответ другого устройства", isFinal = true)
}

fun JSONArray.objects() = List(length()) { getJSONObject(it) }
fun JSONArray.strings() = List(length()) { getString(it) }
