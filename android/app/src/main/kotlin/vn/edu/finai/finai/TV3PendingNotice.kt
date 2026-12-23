package vn.edu.finai.finai

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.Calendar

/** Nhắc xác nhận khoản ngân hàng: ngay khi có giao dịch và gom một lần lúc 21 giờ. */
class TV3PendingNotice(private val context: Context) {
    companion object {
        const val TAG = "finai_bank_pending"
        const val OPEN = "finai.tv3.OPEN_PENDING"
        private const val CHANNEL = "finai_bank_pending"
        private const val FRESH_MS = 10 * 60_000L

        fun nextEvening(now: Long): Long = Calendar.getInstance().apply {
            timeInMillis = now
            set(Calendar.HOUR_OF_DAY, 21); set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
            if (timeInMillis <= now) add(Calendar.DAY_OF_YEAR, 1)
        }.timeInMillis

        fun isFresh(at: Long, now: Long) = at in (now - FRESH_MS)..(now + 60_000L)

        fun headline(moneyIn: Boolean, amount: String?): String {
            val verb = if (moneyIn) "Vừa nhận" else "Vừa chi"
            return if (amount == null) "$verb tiền" else "$verb $amount ₫"
        }
    }

    private val notifications = context.getSystemService(NotificationManager::class.java)

    fun posted(title: String, text: String, bank: String?, at: Long) {
        val moneyIn = WidgetMood.direction(title, text) ?: return
        scheduleEvening()
        // Lúc mới cấp quyền, Android gửi lại cả thông báo cũ; chỉ nhắc khoản vừa xảy ra.
        if (!isFresh(at, System.currentTimeMillis())) return
        show(headline(moneyIn, WidgetMood.amount(title, text)),
            "${bank ?: "Ngân hàng"} · Chạm để xác nhận vào sổ")
    }

    fun evening() {
        val count = TV3Store(context).use { it.waitingCount() }
        if (count > 0) show("Còn $count khoản chờ xác nhận", "Chạm để ghi vào sổ trước khi hết ngày")
    }

    /** Lệch vài phút không sao nên không cần quyền nhắc chính xác. */
    fun scheduleEvening() {
        val alarm = context.getSystemService(AlarmManager::class.java)
        val tap = PendingIntent.getBroadcast(context, 0, Intent(context, TV3EveningReceiver::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val at = nextEvening(System.currentTimeMillis())
        if (Build.VERSION.SDK_INT >= 23) alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, tap)
        else alarm.set(AlarmManager.RTC_WAKEUP, at, tap)
    }

    private fun show(title: String, text: String) {
        if (!TV3Reminders(context).canNotify()) return
        if (Build.VERSION.SDK_INT >= 26) notifications.createNotificationChannel(
            NotificationChannel(CHANNEL, "Xác nhận khoản ngân hàng", NotificationManager.IMPORTANCE_DEFAULT))
        val open = Intent(context, MainActivity::class.java).setAction(OPEN)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val tap = PendingIntent.getActivity(context, 0, open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, CHANNEL)
            else @Suppress("DEPRECATION") Notification.Builder(context)
        // Màn hình khóa không hiện số tiền.
        notifications.notify(TAG, 1, builder.setSmallIcon(android.R.drawable.ic_menu_agenda)
            .setContentTitle(title).setContentText(text)
            .setContentIntent(tap).setAutoCancel(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setCategory(Notification.CATEGORY_REMINDER).build())
    }
}

class TV3EveningReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val notice = TV3PendingNotice(context)
        try { notice.evening() } catch (_: Exception) {}
        try { notice.scheduleEvening() } catch (_: Exception) {}
    }
}
