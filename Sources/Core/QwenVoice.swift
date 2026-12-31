import Foundation

struct QwenVoice: Identifiable {
    enum Group: String, CaseIterable {
        case female = "女声"
        case male = "男声"
    }

    let id: String
    let name: String
    let group: Group
    let detail: String

    // https://help.aliyun.com/zh/model-studio/qwen-audio-tts-voice-list
    static let all: [Self] = [
        .init(id: "longanlingxin_v4", name: "龙安灵心", group: .female, detail: "社交陪伴（旗舰音色）"),
        .init(id: "longanlingxi_v4", name: "龙安灵希", group: .female, detail: "社交陪伴（精品中文）"),
        .init(id: "longanfengyue_v4", name: "龙安风悦", group: .female, detail: "社交陪伴（精品中文）"),
        .init(id: "tangxiaoning_v4", name: "唐小柠", group: .female, detail: "小女孩"),
        .init(id: "longanhuan_v4", name: "龙安欢", group: .female, detail: "社交陪伴"),
        .init(id: "xunanchuan_v4", name: "许南川", group: .male, detail: "社交陪伴"),
        .init(id: "fangqingyue_v4", name: "方清越", group: .female, detail: "体育解说"),
        .init(id: "hanjinzhou_v4", name: "韩劲舟", group: .male, detail: "体育解说"),
        .init(id: "heyaochen_v4", name: "贺曜辰", group: .male, detail: "体育解说"),
        .init(id: "zhouzhiheng_v4", name: "周知衡", group: .male, detail: "体育解说"),
        .init(id: "chenganhe_v4", name: "程安和", group: .female, detail: "客服"),
        .init(id: "linyujia_v4", name: "林语嘉", group: .female, detail: "客服"),
        .init(id: "qiaoqingyou_v4", name: "乔晴悠", group: .female, detail: "客服"),
        .init(id: "suyuan_v4", name: "苏予安", group: .female, detail: "客服"),
        .init(id: "fangtinglan_v4", name: "方庭岚", group: .female, detail: "客服"),
        .init(id: "chenzhaoyang_v4", name: "陈昭阳", group: .male, detail: "客服"),
        .init(id: "liangmoheng_v4", name: "梁墨衡", group: .male, detail: "说书人"),
        .init(id: "suhuaining_v4", name: "苏怀宁", group: .female, detail: "有声书"),
        .init(id: "chengshuyan_v4", name: "程书晏", group: .male, detail: "有声书"),
        .init(id: "Ethan_v4", name: "Ethan", group: .male, detail: "英文男声"),
        .init(id: "Claire_v4", name: "Claire", group: .female, detail: "英文女声"),
        .init(id: "Beth_v4", name: "Beth", group: .female, detail: "美式女声"),
        .init(id: "Cally_v4", name: "Cally", group: .female, detail: "美式女声"),
        .init(id: "Abby_v4", name: "Abby", group: .female, detail: "美式女声"),
        .init(id: "xuyanchu_v4", name: "许言初", group: .female, detail: "新闻播报、有声书"),
        .init(id: "wenhuaizhi_v4", name: "闻怀之", group: .female, detail: "新闻播报、有声书、广告营销、客服助手、旁白"),
        .init(id: "huozhuoshi_v4", name: "霍拙石", group: .male, detail: "有声书、广告营销、旁白"),
        .init(id: "longxiaoxia_v4", name: "龙小夏", group: .female, detail: "语音助手"),
        .init(id: "yuxiaoyun_v4", name: "于小云", group: .female, detail: "广告营销、广播、客服助手、旁白"),
        .init(id: "anmingyuan_v4", name: "安明远", group: .male, detail: "广告营销、有声书、旁白"),
        .init(id: "longling_v4", name: "龙铃", group: .female, detail: "童声"),
        .init(id: "longniuniu_v4", name: "龙牛牛", group: .male, detail: "消费电子-儿童有声书"),
        .init(id: "longxiu_v4", name: "龙修", group: .male, detail: "有声书"),
    ]

    static let defaultVoice = all.first { $0.id == "longanhuan_v4" }!
}

struct QwenSound: Codable, Equatable {
    enum Style: String, Codable, CaseIterable {
        case standard, natural, explanation, concise, gentle, custom

        var title: String {
            switch self {
            case .standard: return "模型默认"
            case .natural: return "自然朗读"
            case .explanation: return "知识讲解"
            case .concise: return "高效阅读"
            case .gentle: return "温柔陪伴"
            case .custom: return "自定义指令"
            }
        }
    }

    enum Dialect: String, Codable, CaseIterable {
        case automatic = ""
        case shanghai = "zh-sh", cantonese = "zh-yue", northeast = "zh-ne", chongqing = "zh-cq"
        case shaanxi = "zh-sx", yunnan = "zh-yn", gansu = "zh-gs"

        case ha = "zh-ha"
        case qd = "zh-qd"
        case nj = "zh-nj"
        case tj = "zh-tj"
        case nan = "zh-nan"
        case wz = "zh-wz"
        case hn = "zh-hn"
        case sc = "zh-sc"
        case sz = "zh-sz"
        case jn = "zh-jn"
        case shan = "zh-shan"
        case ah = "zh-ah"
        case hz = "zh-hz"
        case hb = "zh-hb"
        case jx = "zh-jx"
        case he = "zh-he"
        case nx = "zh-nx"

        // Older settings may contain a retired dialect such as zh-nb.
        init(from decoder: Decoder) throws {
            let code = try decoder.singleValueContainer().decode(String.self)
            self = Self(rawValue: code) ?? .automatic
        }

        var title: String {
            switch self {
            case .automatic: return "自动"
            case .shanghai: return "上海话"
            case .cantonese: return "广东话"
            case .northeast: return "东北话"
            case .chongqing: return "重庆话"
            case .shaanxi: return "陕西话"
            case .yunnan: return "云南话"
            case .ha: return "河南话"
            case .qd: return "青岛话"
            case .nj: return "南京话"
            case .tj: return "天津话"
            case .nan: return "闽南话"
            case .wz: return "温州话"
            case .hn: return "湖南话"
            case .sc: return "四川话"
            case .sz: return "苏州话"
            case .jn: return "济南话"
            case .shan: return "山西话"
            case .ah: return "安徽话"
            case .hz: return "杭州话"
            case .hb: return "湖北话"
            case .jx: return "江西话"
            case .he: return "河北话"
            case .nx: return "宁夏话"
            case .gansu: return "甘肃话"
            }
        }
    }

    var voiceID = QwenVoice.defaultVoice.id
    var rate = 1.0
    var pitch = 1.0
    var volume = 50
    var style = Style.standard
    var customInstruction = ""
    var dialect = Dialect.automatic

    var voice: QwenVoice {
        let id = voiceID.replacingOccurrences(of: "_v3.1", with: "_v4")
        return QwenVoice.all.first { $0.id == id } ?? QwenVoice.defaultVoice
    }

    var instruction: String {
        switch style {
        case .standard: return ""
        case .natural: return "语气自然亲切，像和朋友聊天，停顿轻松自然。"
        case .explanation: return "耐心清晰地讲解，突出重点，层次分明。"
        case .concise: return "表达清晰干练，语气平稳，减少不必要的停顿。"
        case .gentle: return "温柔舒缓地朗读，声音柔和，情绪起伏自然。"
        case .custom: return customInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
