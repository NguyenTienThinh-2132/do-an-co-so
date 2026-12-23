package vn.edu.finai.finai

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

class FinAiHomeWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, views(context, manager, id))
    }

    override fun onAppWidgetOptionsChanged(
        context: Context, manager: AppWidgetManager, id: Int, options: Bundle,
    ) = manager.updateAppWidget(id, views(context, manager, id))

    companion object {
        const val OPEN_CASH = "finai.tv3.WIDGET_CASH"
        const val OPEN_TASK = "finai.tv3.WIDGET_TASK"
        private const val STALE = "Mở FinAI để cập nhật"

        fun update(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, FinAiHomeWidget::class.java))
            for (id in ids) manager.updateAppWidget(id, views(context, manager, id))
        }

        fun prefs(context: Context) =
            context.getSharedPreferences("finai_home_widget", Context.MODE_PRIVATE)

        /** Thiếu khóa "expense" hoặc "task" nghĩa là phần đó tải lỗi: giữ số cũ cùng ngày. */
        fun save(context: Context, data: Map<String, Any?>): Boolean {
            val stored = prefs(context)
            val dayStart = (data["dayStart"] as Number).toLong()
            val newDay = stored.getLong("dayStart", 0) != dayStart
            val edit = stored.edit()
                .putLong("dayStart", dayStart)
                .putLong("dayEnd", (data["dayEnd"] as Number).toLong())
            fun put(key: String) {
                when (val value = data[key]) {
                    null -> edit.remove(key)
                    is Number -> edit.putLong(key, value.toLong())
                    is Boolean -> edit.putBoolean(key, value)
                    else -> edit.putString(key, value.toString())
                }
            }
            val finance = listOf("expense", "spentToday", "ateToday", "moneyIn", "moneyAt")
            if ("expense" in data) finance.forEach { put(it) }
            else if (newDay) listOf("expense", "spentToday", "ateToday").forEach { edit.remove(it) }
            if ("task" in data) {
                listOf("task", "taskId", "tasksLeft", "tasksDone", "taskStart").forEach { put(it) }
                edit.putLong("taskUntil", (data["taskUntil"] as Number?)?.toLong() ?: 0L)
            } else if (newDay) listOf("tasksLeft", "tasksDone").forEach { edit.remove(it) }
            return edit.commit()
        }

        /** Thông báo ngân hàng đổi ảnh ngay cả khi Flutter chưa chạy. Chỉ lưu chiều và giờ. */
        fun bankEvent(context: Context, title: String, text: String, at: Long) {
            val stored = prefs(context)
            if (at <= stored.getLong("bankAt", 0) ||
                !WidgetMood.isRecent(at, System.currentTimeMillis())) return
            val moneyIn = WidgetMood.direction(title, text) ?: return
            stored.edit().putBoolean("bankIn", moneyIn).putLong("bankAt", at).commit()
            update(context)
        }

        private fun image(scene: WidgetScene) = when (scene) {
            WidgetScene.MONEY_IN -> R.drawable.widget_luong_ve
            WidgetScene.MONEY_OUT -> R.drawable.widget_tieu_tien
            WidgetScene.NOT_EATEN -> R.drawable.widget_het_tien
            WidgetScene.SAVING -> R.drawable.widget_tiet_kiem
            WidgetScene.BUSY -> R.drawable.widget_nhieu_viec
            WidgetScene.ALL_DONE -> R.drawable.widget_het_viec
            WidgetScene.DAY_OFF -> R.drawable.widget_ngay_nghi
            WidgetScene.CHILL -> R.drawable.widget_chill
            WidgetScene.REMINDER, WidgetScene.HELLO -> R.drawable.widget_nhac_viec
        }

        /** Khổ hiện tại của widget khi cầm dọc. panelDp là phần nền trơn chứa chữ ở dưới. */
        private class Size(val widthDp: Int, val heightDp: Int) {
            private val wide = widthDp >= 200 && widthDp.toFloat() / heightDp >= 1.7f
            val small = !wide && widthDp < 200
            val showTask = !small || heightDp >= 165
            val panelDp = when {
                wide -> 0
                !small -> 68
                showTask -> 84
                else -> 66
            }
            val layout = when {
                wide -> R.layout.finai_home_widget
                small -> R.layout.finai_home_widget_small
                else -> R.layout.finai_home_widget_medium
            }
        }

        private fun size(manager: AppWidgetManager, id: Int): Size {
            val options = manager.getAppWidgetOptions(id)
            return Size(
                options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
                    .takeIf { it > 0 } ?: 150,
                options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0)
                    .takeIf { it > 0 } ?: 150,
            )
        }

        /** Cắt theo khổ widget, giữ nhân vật bên phải, bo góc và làm nền chữ dễ đọc. */
        private fun background(context: Context, scene: WidgetScene, size: Size): Bitmap {
            val source = BitmapFactory.decodeResource(context.resources, image(scene),
                BitmapFactory.Options().apply { inScaled = false })
            val ratio = (size.widthDp.toFloat() / size.heightDp).coerceIn(0.6f, 3.2f)
            val width = if (ratio < 1.2f) 480 else 720
            val height = (width / ratio).toInt()
            val dp = width.toFloat() / size.widthDp
            val panel = size.panelDp * dp
            // Ảnh lấn 12dp xuống phần chữ để hai phần hòa vào nhau.
            val picture = if (panel > 0f) (height - panel + 12 * dp).coerceAtMost(height.toFloat())
                else height.toFloat()
            val scale = maxOf(width.toFloat() / source.width, picture / source.height)
            val matrix = Matrix().apply {
                setScale(scale, scale)
                postTranslate(width - source.width * scale, (picture - source.height * scale) * 0.4f)
            }
            val output = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(output)
            val box = RectF(0f, 0f, width.toFloat(), height.toFloat())
            val radius = 22f * dp
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            paint.shader = BitmapShader(source, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
                .apply { setLocalMatrix(matrix) }
            canvas.drawRoundRect(box, radius, radius, paint)
            val shade = if (scene.darkText) 0x00FFFFFF else 0x00000000
            if (panel > 0f) {
                val fill = panelColor(source.getPixel(source.width * 3 / 100, source.height * 3 / 10),
                    scene.darkText)
                paint.shader = LinearGradient(0f, picture - 24 * dp, 0f, picture - 6 * dp,
                    fill and 0x00FFFFFF, fill, Shader.TileMode.CLAMP)
                canvas.drawRoundRect(box, radius, radius, paint)
            }
            if (!size.small) {
                paint.shader = LinearGradient(0f, 0f, width * 0.62f, 0f,
                    shade or (0x73 shl 24), shade, Shader.TileMode.CLAMP)
                canvas.drawRoundRect(box, radius, radius, paint)
            }
            return output
        }

        /** Màu nền ảnh, pha đậm hoặc nhạt thêm 35% để chữ đủ tương phản. */
        private fun panelColor(color: Int, darkText: Boolean): Int {
            val target = if (darkText) 255 else 0
            fun mix(shift: Int): Int {
                val part = (color shr shift) and 0xFF
                return (part + (target - part) * 35 / 100) shl shift
            }
            return (0xFF shl 24) or mix(16) or mix(8) or mix(0)
        }

        private fun taskTime(start: Long, now: Long): String {
            if (start <= now) return "Đang làm"
            val time = SimpleDateFormat("HH:mm", Locale.US).format(Date(start))
            val day = Calendar.getInstance().apply { timeInMillis = now }
            fun same(at: Calendar) = Calendar.getInstance().apply { timeInMillis = start }.let {
                it.get(Calendar.YEAR) == at.get(Calendar.YEAR) &&
                    it.get(Calendar.DAY_OF_YEAR) == at.get(Calendar.DAY_OF_YEAR)
            }
            if (same(day)) return time
            day.add(Calendar.DAY_OF_YEAR, 1)
            if (same(day)) return "Mai $time"
            return SimpleDateFormat("dd/MM HH:mm", Locale.US).format(Date(start))
        }

        private fun views(context: Context, manager: AppWidgetManager, id: Int): RemoteViews {
            val snapshot = prefs(context)
            val now = System.currentTimeMillis()
            val today = now >= snapshot.getLong("dayStart", 0) &&
                now < snapshot.getLong("dayEnd", 0)
            val storedTask = snapshot.getString("taskId", null)
            val taskId = storedTask?.takeIf { now < snapshot.getLong("taskUntil", 0) }
            val taskStart = snapshot.getLong("taskStart", 0).takeIf { taskId != null && it > 0 }
            val taskLabel = if (storedTask != null && taskId == null) null
                else snapshot.getString("task", null)

            val bankAt = snapshot.getLong("bankAt", 0)
            val ledgerAt = snapshot.getLong("moneyAt", 0)
            val moneyIn = when {
                bankAt == 0L && ledgerAt == 0L -> null
                bankAt > ledgerAt -> snapshot.getBoolean("bankIn", false)
                else -> snapshot.getBoolean("moneyIn", false)
            }
            fun count(key: String) =
                if (snapshot.contains(key)) snapshot.getLong(key, 0) else null
            val calendar = Calendar.getInstance()
            val (scene, caption) = WidgetMood.choose(WidgetFacts(
                now = now,
                hour = calendar.get(Calendar.HOUR_OF_DAY),
                weekend = calendar.get(Calendar.DAY_OF_WEEK) in
                    setOf(Calendar.SATURDAY, Calendar.SUNDAY),
                fresh = today,
                moneyIn = moneyIn,
                moneyAt = maxOf(bankAt, ledgerAt),
                ateToday = if (snapshot.contains("ateToday"))
                    snapshot.getBoolean("ateToday", false) else null,
                spentToday = count("spentToday"),
                tasksLeft = count("tasksLeft")?.toInt(),
                tasksDone = count("tasksDone")?.toInt(),
                nextStart = taskStart,
            ))

            val size = size(manager, id)
            val stale = if (size.small) "Mở FinAI" else STALE
            val views = RemoteViews(context.packageName, size.layout)
            views.setImageViewBitmap(R.id.widget_background, background(context, scene, size))
            views.setViewVisibility(R.id.widget_task_row, if (size.showTask) View.VISIBLE else View.GONE)
            views.setTextViewText(R.id.widget_caption, caption)
            val expense = if (today) snapshot.getString("expense", null) else null
            views.setTextViewText(R.id.widget_expense, when {
                expense == null -> stale
                size.small -> "Chi $expense"
                else -> expense
            })
            views.setTextViewText(R.id.widget_task, when {
                taskLabel == null -> stale
                taskStart != null -> "${taskTime(taskStart, now)} · $taskLabel"
                else -> taskLabel
            })
            val color = if (scene.darkText) 0xFF211539.toInt() else 0xFFFFFFFF.toInt()
            for (text in listOf(R.id.widget_caption, R.id.widget_expense_label,
                    R.id.widget_expense, R.id.widget_task)) views.setTextColor(text, color)

            for ((view, action) in listOf(R.id.widget_cash_row to OPEN_CASH,
                    R.id.widget_task_row to OPEN_TASK)) {
                val intent = Intent(context, MainActivity::class.java)
                    .setAction(action)
                    .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                val targetId = taskId?.takeIf { action == OPEN_TASK }
                if (targetId != null) intent.putExtra("taskId", targetId)
                val pending = PendingIntent.getActivity(context, targetId?.hashCode() ?: 0,
                    intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                views.setOnClickPendingIntent(view, pending)
            }
            return views
        }
    }
}
