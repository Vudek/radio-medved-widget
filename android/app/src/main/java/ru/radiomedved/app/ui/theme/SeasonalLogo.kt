package ru.radiomedved.app.ui.theme

import java.time.LocalDate
import java.time.ZoneId

/** Moscow time zone used by the radio schedule and holiday campaigns. */
val MoscowZone: ZoneId = ZoneId.of("Europe/Moscow")

/**
 * The New Year logo is shown from December 25 through January 8 inclusive
 * (Moscow time). Outside this window the regular Medved logo is used.
 */
fun isNewYearEvent(date: LocalDate = LocalDate.now(MoscowZone)): Boolean {
    val month = date.monthValue
    val day = date.dayOfMonth
    return (month == 12 && day >= 25) || (month == 1 && day <= 8)
}
