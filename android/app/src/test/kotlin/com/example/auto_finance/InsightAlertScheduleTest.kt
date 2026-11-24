package com.example.auto_finance

import org.junit.Assert.assertEquals
import org.junit.Test
import java.util.Calendar
import java.util.TimeZone

class InsightAlertScheduleTest {
    private val zone = TimeZone.getTimeZone("Asia/Jakarta")

    private fun time(day: Int, hour: Int, minute: Int = 0): Long =
        Calendar.getInstance(zone).apply {
            clear()
            set(2026, Calendar.NOVEMBER, day, hour, minute)
        }.timeInMillis

    @Test fun quietHoursStartAtTenAndEndAtSeven() {
        assertEquals(time(22, 21, 59), InsightAlertWorker.nextAllowedAt(time(22, 21, 59), 0, zone))
        assertEquals(time(23, 7), InsightAlertWorker.nextAllowedAt(time(22, 22), 0, zone))
        assertEquals(time(23, 7), InsightAlertWorker.nextAllowedAt(time(23, 6, 59), 0, zone))
        assertEquals(time(23, 7), InsightAlertWorker.nextAllowedAt(time(23, 7), 0, zone))
    }

    @Test fun dailyLimitIsAppliedBeforeQuietHours() {
        assertEquals(time(23, 16), InsightAlertWorker.nextAllowedAt(time(23, 8), time(22, 16), zone))
        assertEquals(time(24, 7), InsightAlertWorker.nextAllowedAt(time(23, 8), time(22, 22), zone))
    }
}
