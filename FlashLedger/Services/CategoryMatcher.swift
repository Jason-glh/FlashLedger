import Foundation
import SwiftData

@MainActor
enum CategoryMatcher {

    private static let expenseKeywords: [String: [String]] = [
        "餐饮": [
            "早饭", "早餐", "午饭", "午餐", "晚饭", "晚餐", "夜宵", "宵夜", "外卖", "堂食",
            "美团外卖", "饿了么", "麦当劳", "肯德基", "汉堡王", "萨莉亚", "必胜客", "达美乐",
            "瑞幸", "星巴克", "喜茶", "奈雪", "霸王茶姬", "茶百道", "蜜雪冰城", "古茗", "一点点",
            "咖啡", "奶茶", "豆浆", "油条", "包子", "馒头", "面条", "拉面", "米粉", "螺蛳粉",
            "麻辣烫", "火锅", "海底捞", "烧烤", "烤肉", "自助", "快餐", "便当", "盖饭", "冒菜",
            "黄焖鸡", "沙县", "兰州", "餐饮", "饭店", "餐厅", "酒楼", "小吃", "猪脚饭", "轻食"
        ],
        "交通": [
            "打车", "滴滴", "高德打车", "花小猪", "出租车", "网约车", "顺风车", "代驾",
            "地铁", "公交", "乘车码", "交通卡", "一卡通", "羊城通", "深圳通", "上海公共交通",
            "高铁", "火车", "12306", "铁路", "机票", "航空", "携程", "去哪儿", "飞猪",
            "加油", "石化", "石油", "充电桩", "特来电", "停车", "车费", "过路费", "ETC",
            "哈啰", "美团单车", "青桔", "单车"
        ],
        "购物": [
            "淘宝", "天猫", "京东", "拼多多", "抖音电商", "小红书", "闲鱼", "得物", "唯品会",
            "网购", "购物", "商场", "百货", "奥莱", "名创优品", "无印良品", "宜家"
        ],
        "日用": [
            "超市", "便利店", "罗森", "全家", "7-11", "711", "美宜佳", "盒马", "山姆", "大润发",
            "沃尔玛", "永辉", "物美", "纸巾", "抽纸", "洗衣液", "洗发水", "沐浴露", "牙膏",
            "垃圾袋", "日用", "百货", "五金", "快递", "顺丰", "菜鸟"
        ],
        "果蔬零食": [
            "水果", "买菜", "生鲜", "菜市场", "朴朴", "叮咚买菜", "美团买菜", "小象超市",
            "百果园", "鲜丰水果", "零食", "零食很忙", "赵一鸣", "良品铺子", "三只松鼠",
            "面包", "蛋糕", "烘焙", "好利来", "鲍师傅", "甜品", "冰淇淋", "牛奶", "酸奶", "饮料"
        ],
        "娱乐": [
            "电影", "猫眼", "淘票票", "影城", "影院", "游戏", "Steam", "任天堂", "索尼",
            "腾讯游戏", "网易游戏", "米哈游", "充值", "KTV", "桌游", "密室", "剧本杀", "台球",
            "网吧", "演唱会", "门票", "景区", "酒店", "民宿", "旅行", "旅游", "健身", "游泳", "羽毛球"
        ],
        "居住水电": [
            "房租", "租金", "押金", "物业", "水费", "电费", "燃气", "煤气", "暖气", "供电", "供水",
            "宽带", "话费", "流量", "中国移动", "中国联通", "中国电信", "广电", "维修", "保洁", "搬家"
        ],
        "服饰美容": [
            "衣服", "外套", "T恤", "衬衫", "裤子", "裙子", "鞋子", "运动鞋", "优衣库", "ZARA",
            "耐克", "阿迪", "李宁", "安踏", "理发", "剪发", "染发", "烫发", "美甲", "美容",
            "护肤", "化妆品", "口红", "面膜", "防晒", "干洗"
        ],
        "医疗健康": [
            "医院", "门诊", "诊所", "挂号", "体检", "药店", "药房", "大参林", "老百姓", "益丰",
            "海王星辰", "买药", "感冒药", "牙科", "拔牙", "洗牙", "眼科", "眼镜", "医保"
        ],
        "数码订阅": [
            "Apple", "iCloud", "App Store", "会员", "订阅", "月卡", "年卡", "B站", "哔哩哔哩",
            "爱奇艺", "腾讯视频", "优酷", "芒果", "网易云音乐", "QQ音乐", "百度网盘", "阿里云盘",
            "WPS", "ChatGPT", "手机", "电脑", "耳机", "数据线", "充电器", "充电宝", "键盘", "鼠标"
        ],
        "人情社交": [
            "请客", "聚餐", "份子钱", "随礼", "红包", "礼物", "鲜花", "花店", "孝敬", "父母"
        ]
    ]

    private static let incomeKeywords: [String: [String]] = [
        "工资": ["工资", "薪水", "发薪", "月薪", "底薪", "稿费", "劳务", "兼职"],
        "奖金补贴": ["奖金", "年终奖", "绩效", "补贴", "津贴", "报销", "公积金", "退税"],
        "理财收益": ["理财", "基金", "股票", "利息", "分红", "收益", "余额宝"],
        "红包转账": ["红包", "转账", "收款", "闲鱼", "回血", "退款", "退费", "二手"]
    ]

    private static let stopWords: Set<String> = [
        "支付成功", "付款成功", "交易成功", "微信支付", "支付宝", "Apple Pay", "实付", "合计", "消费"
    ]

    static func detectTransactionType(from text: String) -> TransactionType {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("+") {
            return .income
        }
        let incomeSignals = ["发工资", "工资", "发薪", "奖金", "年终奖", "报销", "收款", "收入", "回血", "退款", "退税", "分红", "利息"]
        for word in incomeSignals where trimmed.localizedCaseInsensitiveContains(word) {
            return .income
        }
        return .expense
    }

    static func matchCategory(
        for text: String,
        type: TransactionType,
        in context: ModelContext
    ) -> LedgerCategory {
        SharedModelContainer.ensureDefaultCategories(in: context)

        let allCategories = (try? context.fetch(
            FetchDescriptor<LedgerCategory>(sortBy: [SortDescriptor(\.sortOrder)])
        )) ?? []
        let typedCategories = allCategories.filter { $0.type == type }
        let categoryById = Dictionary(uniqueKeysWithValues: typedCategories.map { ($0.id, $0) })

        let normalized = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. 本地自学习词库优先匹配（按关键词长度 + 命中次数排序）
        if !normalized.isEmpty {
            let learnedRules = (try? context.fetch(FetchDescriptor<LearnedRule>())) ?? []
            let matchingRules = learnedRules
                .filter { $0.type == type && !$0.keyword.isEmpty && normalized.contains($0.keyword) }
                .sorted { lhs, rhs in
                    let lhsScore = lhs.keyword.count * 10 + min(lhs.hitCount, 50)
                    let rhsScore = rhs.keyword.count * 10 + min(rhs.hitCount, 50)
                    return lhsScore > rhsScore
                }

            for rule in matchingRules {
                if let matched = categoryById[rule.categoryId] {
                    return matched
                }
            }
        }

        // 2. 内置高频生活关键词词库匹配
        let dictionary = (type == .expense) ? expenseKeywords : incomeKeywords
        var bestCategoryName: String?
        var bestMatchLength = 0

        for (categoryName, keywords) in dictionary {
            for kw in keywords {
                if normalized.contains(kw.lowercased()), kw.count > bestMatchLength {
                    bestMatchLength = kw.count
                    bestCategoryName = categoryName
                }
            }
        }

        if let name = bestCategoryName,
           let matched = typedCategories.first(where: { $0.name == name }) {
            return matched
        }

        // 3. 兜底分类
        if type == .expense {
            return typedCategories.first(where: { $0.name == "其他支出" })
                ?? typedCategories.first!
        } else {
            return typedCategories.first(where: { $0.name == "其他收入" })
                ?? typedCategories.first!
        }
    }

    /// 当用户手动保存或修改分类时，自动学习备注/商户名与分类的映射
    static func learn(note: String, category: LedgerCategory, in context: ModelContext) {
        let cleaned = cleanKeywordForLearning(note)
        guard cleaned.count >= 2, cleaned.count <= 24 else { return }
        guard !stopWords.contains(cleaned) else { return }

        let allRules = (try? context.fetch(FetchDescriptor<LearnedRule>())) ?? []
        if let existing = allRules.first(where: { $0.keyword == cleaned && $0.type == category.type }) {
            if existing.categoryId == category.id {
                existing.hitCount += 1
            } else {
                existing.categoryId = category.id
                existing.hitCount = max(1, existing.hitCount)
            }
            existing.updatedAt = Date()
        } else {
            let rule = LearnedRule(
                keyword: cleaned,
                categoryId: category.id,
                type: category.type,
                hitCount: 1
            )
            context.insert(rule)
        }
    }

    private static func cleanKeywordForLearning(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let bracketRange = text.range(of: "（") {
            text = String(text[..<bracketRange.lowerBound])
        }
        if let parenRange = text.range(of: "(") {
            text = String(text[..<parenRange.lowerBound])
        }
        return text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
