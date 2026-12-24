package app.axrtube.android

import androidx.annotation.OptIn
import androidx.media3.common.ForwardingSimpleBasePlayer
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture

/**
 * Очередь знает приложение, а не плеер: в плеере всегда один ролик. Поэтому кнопки
 * «следующий» и «прошлый» с блокировки и наушников уходят приложению.
 */
@OptIn(UnstableApi::class)
class QueuePlayer(player: Player) : ForwardingSimpleBasePlayer(player) {
    override fun getState(): State {
        val state = super.getState()
        if (turn == null) return state
        val commands = state.availableCommands.buildUpon()
            .addAll(Player.COMMAND_SEEK_TO_NEXT, Player.COMMAND_SEEK_TO_PREVIOUS).build()
        return state.buildUpon().setAvailableCommands(commands).build()
    }

    override fun handleSeek(mediaItemIndex: Int, positionMs: Long, seekCommand: Int): ListenableFuture<*> {
        val turn = turn
        val isNext = seekCommand == Player.COMMAND_SEEK_TO_NEXT || seekCommand == Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM
        val isPrevious = seekCommand == Player.COMMAND_SEEK_TO_PREVIOUS || seekCommand == Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM
        if (turn == null || !(isNext || isPrevious)) return super.handleSeek(mediaItemIndex, positionMs, seekCommand)
        turn(if (isNext) "next" else "previous")
        return Futures.immediateVoidFuture()
    }

    companion object {
        /** Кто перелистывает очередь. `null` — приложение закрыто, играет одна служба. */
        var turn: ((String) -> Unit)? = null
    }
}
