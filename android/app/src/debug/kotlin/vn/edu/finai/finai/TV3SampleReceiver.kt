package vn.edu.finai.finai

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Chỉ có trong bản debug: tạo vài thông báo ngân hàng mẫu để thử luồng xác nhận.
 * Manifest đòi quyền DUMP nên app khác không gọi được, chỉ adb gọi được.
 * Mỗi khoản có khóa cố định, gọi lại không tạo trùng.
 */
class TV3SampleReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val now = System.currentTimeMillis()
        var added = 0
        listOf(
            "-35.000" to "Ca phe Highlands",
            "-28.000" to "Grab di hoc",
            "-159.000" to "Shopee mua ao",
            "+300.000" to "Ban tra tien an",
            "-52.000" to "Com trua van phong",
        ).forEachIndexed { index, (amount, content) ->
            val title = "(TPBank)"
            val text = "TK: xxxx0000\nPS:${amount}VND\nSD: 5.000.000VND\nND: $content - DU LIEU MAU"
            val key = "mau-2412-$index"
            if (TV3Events.append(context, key, "bankNotification", mapOf(
                    "packageName" to context.packageName, "appLabel" to "Ngân hàng mẫu",
                    "bankId" to "tpb", "bankName" to "Ngân hàng mẫu",
                    "identityVerification" to "sample", "title" to title, "text" to text,
                    "truncated" to false, "postedAt" to now, "sourceKey" to key))) {
                added++
                if (index == 4) TV3PendingNotice(context).posted(title, text, "Ngân hàng mẫu", now)
            }
        }
        setResult(added, "Đã thêm $added thông báo mẫu", null)
    }
}
