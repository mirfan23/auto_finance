package com.example.auto_finance

import android.app.backup.BackupAgent
import android.app.backup.BackupDataInput
import android.app.backup.BackupDataOutput
import android.app.backup.FullBackupDataOutput
import android.database.sqlite.SQLiteDatabase
import android.os.Build
import android.os.ParcelFileDescriptor
import android.system.Os
import android.util.Log
import java.io.File
import java.io.IOException

class FinanceBackupAgent : BackupAgent() {
    private val financeDatabase: File
        get() = File(applicationInfo.dataDir, "app_flutter/auto_finance.db")
    private val snapshot: File
        get() = File(filesDir, "finance-backup.db")

    override fun onBackup(oldState: ParcelFileDescriptor?, data: BackupDataOutput, newState: ParcelFileDescriptor?) = Unit

    override fun onRestore(data: BackupDataInput, appVersionCode: Int, newState: ParcelFileDescriptor?) = Unit

    override fun onFullBackup(data: FullBackupDataOutput) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P || !financeDatabase.isFile) return

        val staged = snapshot
        clearSnapshot(staged)
        try {
            // Android stops normal app execution during Auto Backup. Replay any
            // remaining SQLite journal on the copy, so the active database stays untouched.
            financeDatabase.copyTo(staged, overwrite = true)
            for (suffix in listOf("-wal", "-journal")) {
                val sidecar = File(financeDatabase.path + suffix)
                if (sidecar.isFile) sidecar.copyTo(File(staged.path + suffix), overwrite = true)
            }

            SQLiteDatabase.openDatabase(
                staged.path, null, SQLiteDatabase.OPEN_READWRITE or SQLiteDatabase.NO_LOCALIZED_COLLATORS
            ).use { db ->
                db.rawQuery("PRAGMA journal_mode = DELETE", null).use { mode ->
                    if (!mode.moveToFirst() || mode.getString(0) != "delete") {
                        throw IOException("Cannot finalize the backup database journal")
                    }
                }
                db.execSQL("DELETE FROM notification_logs_table")
                // Remove freed pages containing old notification text from the physical file.
                db.execSQL("VACUUM")
            }
            super.onFullBackup(data)
        } finally {
            clearSnapshot(staged)
        }
    }

    override fun onRestoreFinished() {
        val restored = snapshot
        if (!restored.isFile) return
        val destination = financeDatabase
        try {
            if (destination.exists()) {
                Log.w(TAG, "Restore skipped because a finance database already exists")
                return
            }
            val largestId = SQLiteDatabase.openDatabase(
                restored.path, null, SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS
            ).use { db ->
                db.rawQuery("PRAGMA quick_check", null).use { check ->
                    if (!check.moveToFirst() || check.getString(0) != "ok") {
                        throw IOException("Invalid backup database")
                    }
                }
                largestSavedNotificationId(db)
            }
            reserveNotificationIds(largestId)
            destination.parentFile?.mkdirs()
            Os.rename(restored.path, destination.path)
            Log.i(TAG, "Finance database restored")
        } finally {
            clearSnapshot(restored)
        }
    }

    private fun largestSavedNotificationId(db: SQLiteDatabase): Long {
        val numericId = Regex("""(?:^|_)notification_(\d+)(?=_|$)""")
        var largest = 0L
        db.rawQuery(
            """
            SELECT id FROM transactions_table
            WHERE id LIKE 'notification_%' OR id LIKE 'transfer_notification_%' OR id LIKE 'transfer_reviewed_%'
            UNION ALL
            SELECT id FROM pending_transactions_table WHERE id LIKE 'notification_%'
            """.trimIndent(), null
        ).use { rows ->
            while (rows.moveToNext()) {
                for (match in numericId.findAll(rows.getString(0))) {
                    largest = maxOf(largest, match.groupValues[1].toLongOrNull() ?: 0L)
                }
            }
        }
        return largest
    }

    private fun reserveNotificationIds(largestId: Long) {
        if (largestId == 0L) return
        val db = DbProvider.get(this).openHelper.writableDatabase
        db.beginTransaction()
        try {
            db.execSQL(
                "INSERT INTO sqlite_sequence(name, seq) SELECT 'notification_logs', ? " +
                    "WHERE NOT EXISTS (SELECT 1 FROM sqlite_sequence WHERE name = 'notification_logs')",
                arrayOf<Any>(largestId)
            )
            db.execSQL(
                "UPDATE sqlite_sequence SET seq = MAX(seq, ?) WHERE name = 'notification_logs'",
                arrayOf<Any>(largestId)
            )
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    private fun clearSnapshot(file: File) {
        for (suffix in listOf("", "-wal", "-shm", "-journal")) {
            File(file.path + suffix).delete()
        }
    }

    private companion object {
        const val TAG = "FinanceBackup"
    }
}
