import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **每日金句**（2026-12-18 用户拍板：「在书架上增加个每日金句，
//   可以是一段格言一句励志话语，点击切换按钮切换」）⭐⭐⭐⭐⭐
//
// 规则：
//   ① 每天自动换一句：索引 = (当天日序号 + 手动偏移) % 池大小 ⇒ 同一天打开都是同一句
//   ② 点「换一句」⇒ 手动偏移 +1 ⇒ 立刻换下一句；偏移**只记当天**，第二天归零
//   ③ 纯 Foundation（不 import SwiftUI）⇒ 索引/翻日逻辑门禁能真跑真值表
// =============================================================================

enum DailyQuote {
    struct Quote: Equatable {
        let text: String
        let from: String
    }

    /// 格言池（经典诗文 + 劝学格言；出处可查，不编造名人名言）
    static let pool: [Quote] = [
        Quote(text: "不积跬步，无以至千里；不积小流，无以成江海。", from: "荀子 · 劝学"),
        Quote(text: "路漫漫其修远兮，吾将上下而求索。", from: "屈原 · 离骚"),
        Quote(text: "长风破浪会有时，直挂云帆济沧海。", from: "李白 · 行路难"),
        Quote(text: "千磨万击还坚劲，任尔东西南北风。", from: "郑燮 · 竹石"),
        Quote(text: "宝剑锋从磨砺出，梅花香自苦寒来。", from: "警世贤文"),
        Quote(text: "业精于勤，荒于嬉；行成于思，毁于随。", from: "韩愈 · 进学解"),
        Quote(text: "博观而约取，厚积而薄发。", from: "苏轼 · 稼说送张琥"),
        Quote(text: "古之立大事者，不惟有超世之才，亦必有坚忍不拔之志。", from: "苏轼 · 晁错论"),
        Quote(text: "天行健，君子以自强不息。", from: "周易"),
        Quote(text: "学而不思则罔，思而不学则殆。", from: "论语 · 为政"),
        Quote(text: "三人行，必有我师焉。", from: "论语 · 述而"),
        Quote(text: "温故而知新，可以为师矣。", from: "论语 · 为政"),
        Quote(text: "欲穷千里目，更上一层楼。", from: "王之涣 · 登鹳雀楼"),
        Quote(text: "会当凌绝顶，一览众山小。", from: "杜甫 · 望岳"),
        Quote(text: "山重水复疑无路，柳暗花明又一村。", from: "陆游 · 游山西村"),
        Quote(text: "沉舟侧畔千帆过，病树前头万木春。", from: "刘禹锡 · 酬乐天扬州初逢席上见赠"),
        Quote(text: "纸上得来终觉浅，绝知此事要躬行。", from: "陆游 · 冬夜读书示子聿"),
        Quote(text: "问渠那得清如许？为有源头活水来。", from: "朱熹 · 观书有感"),
        Quote(text: "读书破万卷，下笔如有神。", from: "杜甫 · 奉赠韦左丞丈二十二韵"),
        Quote(text: "黑发不知勤学早，白首方悔读书迟。", from: "颜真卿 · 劝学"),
        Quote(text: "少壮不努力，老大徒伤悲。", from: "汉乐府 · 长歌行"),
        Quote(text: "一寸光阴一寸金，寸金难买寸光阴。", from: "增广贤文"),
        Quote(text: "书山有路勤为径，学海无涯苦作舟。", from: "增广贤文"),
        Quote(text: "世上无难事，只怕有心人。", from: "增广贤文"),
        Quote(text: "锲而舍之，朽木不折；锲而不舍，金石可镂。", from: "荀子 · 劝学"),
        Quote(text: "千里之行，始于足下。", from: "老子"),
        Quote(text: "穷且益坚，不坠青云之志。", from: "王勃 · 滕王阁序"),
        Quote(text: "莫等闲，白了少年头，空悲切。", from: "岳飞 · 满江红"),
        Quote(text: "及时当勉励，岁月不待人。", from: "陶渊明 · 杂诗"),
        Quote(text: "读万卷书，行万里路。", from: "董其昌 · 画旨"),
        Quote(text: "腹有诗书气自华。", from: "苏轼 · 和董传留别"),
        Quote(text: "苟日新，日日新，又日新。", from: "礼记 · 大学"),
        Quote(text: "博学之，审问之，慎思之，明辨之，笃行之。", from: "礼记 · 中庸"),
        Quote(text: "非学无以广才，非志无以成学。", from: "诸葛亮 · 诫子书"),
        Quote(text: "非淡泊无以明志，非宁静无以致远。", from: "诸葛亮 · 诫子书"),
        Quote(text: "有志者，事竟成。", from: "后汉书 · 耿弇传"),
    ]

    private static let dayKey = "shelf.quote.day"
    private static let offsetKey = "shelf.quote.offset"

    /// ⭐⭐⭐ **纯逻辑索引**：双取模兜负数（offset 永远 ≥ 0，但取模必须对任意整数成立）
    ///   ⇒ 门禁在 Node 里真跑真值表（含负数/回绕）⭐⭐⭐
    static func index(day: Int, offset: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return ((day + offset) % count + count) % count
    }

    /// 当天日序号（本地时区的「天」⇒ 用户过自己的午夜才换句）
    static func dayNumber(_ date: Date, calendar: Calendar = .current) -> Int {
        Int(calendar.startOfDay(for: date).timeIntervalSince1970 / 86_400)
    }

    /// 今天该显示的那句（新的一天 ⇒ 手动偏移归零）
    static func current(now: Date = Date()) -> Quote {
        let d = UserDefaults.standard
        let day = dayNumber(now)
        if d.integer(forKey: dayKey) != day {
            d.set(day, forKey: dayKey)
            d.set(0, forKey: offsetKey)
        }
        return pool[index(day: day, offset: d.integer(forKey: offsetKey), count: pool.count)]
    }

    /// ⭐⭐⭐ **点「换一句」**：偏移 +1 ⇒ 下一句；跨天点击从 0 重新计 ⭐⭐⭐
    static func advance(now: Date = Date()) -> Quote {
        let d = UserDefaults.standard
        let day = dayNumber(now)
        let off = (d.integer(forKey: dayKey) == day) ? d.integer(forKey: offsetKey) : 0
        d.set(day, forKey: dayKey)
        d.set(off + 1, forKey: offsetKey)
        return pool[index(day: day, offset: off + 1, count: pool.count)]
    }
}