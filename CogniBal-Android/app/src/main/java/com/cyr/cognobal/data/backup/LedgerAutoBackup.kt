package com.cyr.cognobal.data.backup

import android.util.Log
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.launch

/**
 * 账单落库之后，在后台把整本账写成那一份加密备份。
 *
 * 调用方不等这次写入，界面也不提示。本机仍然只留 [LedgerBackup] 的那一个正式文件。
 * 上一笔还在写时又记了新账，写完再补一次，避免同一段时间叠好几次加密。
 */
@Singleton
class LedgerAutoBackup @Inject constructor(
    private val backup: LedgerBackup,
) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val requests = Channel<Unit>(Channel.CONFLATED)

    init {
        scope.launch {
            while (true) {
                requests.receive()
                try {
                    backup.create()
                } catch (cancellation: CancellationException) {
                    throw cancellation
                } catch (exception: Exception) {
                    Log.w(TAG, "自动备份没有写上", exception)
                }
            }
        }
    }

    /** 账单事务已经提交。这里立刻返回，备份在 [scope] 里写。 */
    fun schedule() {
        requests.trySend(Unit)
    }

    private companion object {
        const val TAG: String = "LedgerAutoBackup"
    }
}
