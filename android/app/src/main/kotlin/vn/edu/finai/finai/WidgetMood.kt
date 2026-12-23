package vn.edu.finai.finai

import java.util.Random

/** Ảnh nền và câu chữ của widget. Thuần Kotlin, không phụ thuộc Android. */
enum class WidgetScene(val darkText: Boolean, val captions: List<String>) {
    MONEY_IN(false, listOf(
        "Ting ting! Tiền về rồi nè",
        "Tiền về, mặt vẫn phải ngầu",
        "Ví ấm lên rồi đó",
        "Có tiền rồi, nhớ chia hũ nha",
        "Hôm nay bao trà sữa hông?")),
    MONEY_OUT(false, listOf(
        "Tiền đi chơi hơi nhiều nha",
        "Ví vừa khẽ thở dài",
        "Bay màu thêm một ít rồi",
        "Mua xong thấy vui hông?",
        "Tiền ơi, đi sớm về sớm nha")),
    NOT_EATEN(false, listOf(
        "Mày ơi, không ăn hả?",
        "Mì gói đang vẫy gọi kìa",
        "Bụng réo rồi kìa mày ơi",
        "Ăn gì đi, xỉu bây giờ!")),
    SAVING(false, listOf(
        "Nay tiết kiệm tiền nè!",
        "Ví cười toe toét luôn",
        "Giữ phong độ này nha",
        "Chưa ghi khoản chi nào luôn!")),
    BUSY(false, listOf(
        "Dậy chưa? Nay nhiều việc á",
        "Nằm thêm 5 phút thôi nha",
        "Việc đang xếp hàng chờ kìa",
        "Sạc pin xong mình làm nha")),
    ALL_DONE(false, listOf(
        "Hết việc rồi, ngủ thôi",
        "Xong hết rồi, giỏi ghê!",
        "Hôm nay làm tốt lắm")),
    DAY_OFF(true, listOf(
        "Nay ngày nghỉ, ngủ tiếp đi",
        "Báo thức hả? Không quen",
        "Lịch trống trơn, ôm gối thôi")),
    CHILL(true, listOf(
        "Lịch chill, tận hưởng đi",
        "Làm ly cà phê đã nào",
        "Hôm nay nhẹ nhàng thôi")),
    REMINDER(true, listOf(
        "Nhắc việc nha!",
        "Sắp tới giờ rồi đó",
        "Alo alo, có việc nè",
        "Cà phê xong mình vào việc")),
    HELLO(true, listOf(
        "Ghé FinAI chút nha",
        "Lâu rồi chưa gặp á",
        "Mở app cho mình cập nhật nha")),
}

data class WidgetFacts(
    val now: Long,
    val hour: Int,
    val weekend: Boolean,
    /** Dữ liệu chụp trong ngày hôm nay. */
    val fresh: Boolean,
    val moneyIn: Boolean? = null,
    val moneyAt: Long = 0,
    /** Có khoản chi Ăn uống từ 6 giờ sáng nay; null khi chưa tải được sổ. */
    val ateToday: Boolean? = null,
    val spentToday: Long? = null,
    val tasksLeft: Int? = null,
    val tasksDone: Int? = null,
    val nextStart: Long? = null,
)

object WidgetMood {
    const val EVENT_MS = 2 * 3_600_000L
    private const val HOUR_MS = 3_600_000L
    private const val SLOT_MS = 1_800_000L

    fun isRecent(at: Long, now: Long) = at in (now - EVENT_MS + 1)..now

    /** Tiền vừa vào/ra ưu tiên trước, rồi việc sắp tới, sau đó đổi ngẫu nhiên mỗi 30 phút. */
    fun choose(f: WidgetFacts): Pair<WidgetScene, String> {
        val event = f.moneyIn != null && isRecent(f.moneyAt, f.now)
        // Cùng khung giờ giữ nguyên câu để widget không nhấp nháy khi app cập nhật.
        val random = Random((f.now / SLOT_MS) * 31 + if (event) f.moneyAt else 0)
        random.nextInt()
        val scene = when {
            event && f.moneyIn == true -> WidgetScene.MONEY_IN
            event -> WidgetScene.MONEY_OUT
            f.nextStart != null && f.nextStart - f.now in 0..HOUR_MS -> WidgetScene.REMINDER
            else -> ambient(f).let { it[random.nextInt(it.size)] }
        }
        return scene to scene.captions[random.nextInt(scene.captions.size)]
    }

    private fun ambient(f: WidgetFacts): List<WidgetScene> {
        if (!f.fresh) return listOf(WidgetScene.HELLO)
        val evening = f.hour >= 18
        val scenes = mutableListOf<WidgetScene>()
        if (evening && f.spentToday == 0L) scenes += WidgetScene.SAVING
        val left = f.tasksLeft
        when {
            left == null -> {}
            left >= 3 -> scenes += WidgetScene.BUSY
            left > 0 -> scenes += WidgetScene.CHILL
            evening && (f.tasksDone ?: 0) > 0 -> scenes += WidgetScene.ALL_DONE
            f.weekend && f.tasksDone == 0 -> scenes += WidgetScene.DAY_OFF
            else -> scenes += WidgetScene.CHILL
        }
        // 6h đến 22h chưa ghi khoản ăn uống nào: khoảng nửa số lượt nhắc ăn.
        if (f.ateToday == false && f.hour in 6..21)
            repeat(maxOf(1, scenes.size)) { scenes += WidgetScene.NOT_EATEN }
        return scenes.ifEmpty { listOf(WidgetScene.HELLO) }
    }

    private val notMoney = Regex(
        "thất bại|that bai|không thành công|khong thanh cong|failed|pending|đang xử lý|dang xu ly|" +
            "dự kiến|du kien|ưu đãi|uu dai|khuyến m[ãạ]i|khuyen mai|voucher",
        RegexOption.IGNORE_CASE)
    private val balance = Regex(
        "(?:số dư|so du|SDC?(?: KHA DUNG)?|balance)[^\\d\\n+\\-−]*[+\\-−]?\\s*[\\d.,]+",
        RegexOption.IGNORE_CASE)
    private val signed = Regex("(?:^|[\\s:(|])([+\\-−])\\s*(?:VND|VNĐ)?\\s*\\d{1,3}(?:[.,]\\d{3})+")
    private val incoming = Regex(
        "ghi có|ghi co\\b|báo có|bao co\\b|credited|cộng tiền|cong tien|nhận tiền|nhan tien",
        RegexOption.IGNORE_CASE)
    private val outgoing = Regex(
        "ghi nợ|ghi no\\b|báo nợ|bao no\\b|debited|trừ tiền|tru tien|" +
            "thanh toán thành công|thanh toan thanh cong|chuyển tiền thành công|chuyen tien thanh cong",
        RegexOption.IGNORE_CASE)

    private val money = Regex("(?<![\\d.,])\\d{1,3}(?:[.,]\\d{3})+(?![\\d.,]*\\d)")

    /** Số tiền để ghi lên thông báo nhắc; null khi có nhiều số khác nhau. */
    fun amount(title: String, text: String): String? {
        val all = balance.replace(BankText.head(title, text), " ")
        val signs = signed.findAll(all).flatMap { money.findAll(it.value) }.toList()
        val tokens = signs.ifEmpty { money.findAll(all).toList() }
            .map { it.value.replace(',', '.') }.toSet()
        return tokens.singleOrNull()
    }

    /** true = tiền vào, false = tiền ra, null = chưa chắc nên giữ ảnh hiện tại. */
    fun direction(title: String, text: String): Boolean? {
        val all = BankText.head(title, text)
        if (notMoney.containsMatchIn(all) && !BankText.isBalanceChange(all)) return null
        val signs = signed.findAll(balance.replace(all, " "))
            .map { it.groupValues[1] == "+" }.toSet()
        if (signs.size == 1) return signs.first()
        if (signs.size > 1) return null
        val plus = incoming.containsMatchIn(all)
        return if (plus == outgoing.containsMatchIn(all)) null else plus
    }
}
