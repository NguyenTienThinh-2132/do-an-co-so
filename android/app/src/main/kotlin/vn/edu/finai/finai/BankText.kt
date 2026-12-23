package vn.edu.finai.finai

/** Tách phần ngân hàng viết khỏi nội dung chuyển khoản do người dùng tự gõ. */
object BankText {
    private val content = Regex(
        "(?<![\\p{L}\\p{N}])(?:nội dung(?: giao dịch| gd)?|noi dung(?: giao dich| gd)?|nd|description|content|remark)" +
            "\\s*[:=][\\s\\S]*?(?=[\\n|]\\s*(?:SO\\s+GD|mã giao dịch|ma giao dich|ref|SDC?(?: KHA DUNG)?|số dư|so du|balance)\\s*:|\\z)",
        RegexOption.IGNORE_CASE)
    private val balance = Regex("(?:số dư|so du|(?<![\\p{L}])SDC?|balance)[^\\d\\n]*\\d", RegexOption.IGNORE_CASE)
    private val signed = Regex("(?:^|[\\s:(|])[+\\-−]\\s*(?:VND|VNĐ)?\\s*\\d", RegexOption.IGNORE_CASE)

    /** Không còn số nào sau khi bỏ nội dung thì trả nguyên văn, tránh mất số tiền. */
    fun head(title: String, text: String): String {
        val all = "$title\n$text"
        val head = "$title\n${content.replace(text, " ")}"
        return if (head.any { it.isDigit() }) head else all
    }

    /** Có cả số tiền mang dấu và số dư: đây là biến động thật, không phải quảng cáo. */
    fun isBalanceChange(head: String) = balance.containsMatchIn(head) && signed.containsMatchIn(head)
}
