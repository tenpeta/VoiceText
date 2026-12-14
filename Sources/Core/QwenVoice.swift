import Foundation

struct QwenVoice: Identifiable {
    enum Group: String, CaseIterable {
        case multilingual = "多语种与方言"
        case bilingual = "中英双语"
        case female = "普通话 · 女声"
        case male = "普通话 · 男声"
        case child = "普通话 · 童声"
    }

    let id: String
    let name: String
    let group: Group
    let detail: String

    // Beijing, qwen-audio-3.1-tts-flash only. IDs are case-sensitive.
    // https://help.aliyun.com/zh/model-studio/qwen-audio-tts-voice-list
    static let all: [Self] = [
        .init(id: "longanhuan_v3.1", name: "龙安欢", group: .multilingual, detail: "女声"),
        .init(id: "longanlingxin_v3.1", name: "龙安灵心", group: .multilingual, detail: "女声"),
        .init(id: "longanfengyue_v3.1", name: "龙安风悦", group: .multilingual, detail: "女声"),
        .init(id: "xunanchuan_v3.1", name: "许南川", group: .multilingual, detail: "男声"),
        .init(id: "yuxiaoyun_v3.1", name: "于小云", group: .female, detail: "元气、亲切、自然"),
        .init(id: "qiaoxiaojiao_v3.1", name: "乔小娇", group: .female, detail: "俏丽、可爱"),
        .init(id: "xiaxiaochen_v3.1", name: "夏小晨", group: .female, detail: "元气、明亮"),
        .init(id: "anmingyuan_v3.1", name: "安明远", group: .male, detail: "清亮、自然"),
        .init(id: "wenhuaiqing_v3.1", name: "温怀清", group: .female, detail: "清亮、柔和"),
        .init(id: "anxiaolan_v3.1", name: "安小岚", group: .female, detail: "清甜、纯净"),
        .init(id: "xieshurou_v3.1", name: "谢舒柔", group: .female, detail: "柔和、自然、知性"),
        .init(id: "baiqinglan_v3.1", name: "白清岚", group: .female, detail: "明亮、清纯"),
        .init(id: "xuyuyuan_v3.1", name: "许玉远", group: .female, detail: "知性、成熟、质感"),
        .init(id: "anruorou_v3.1", name: "安若柔", group: .female, detail: "气声、知性"),
        .init(id: "wenhuaizhi_v3.1", name: "闻怀之", group: .female, detail: "稳重、成熟"),
        .init(id: "xiaoxingzhi_v3.1", name: "萧行之", group: .female, detail: "端庄、贵气"),
        .init(id: "guyunshu_v3.1", name: "顾云舒", group: .female, detail: "成熟、稳重"),
        .init(id: "huozhuoshi_v3.1", name: "霍拙石", group: .male, detail: "清亮"),
        .init(id: "yeqinghe_v3.1", name: "叶清禾", group: .female, detail: "亲切、温柔"),
        .init(id: "yunhuanhuan_v3.1", name: "云欢欢", group: .female, detail: "高亢、热情"),
        .init(id: "xuxiaoqiao_v3.1", name: "徐小俏", group: .female, detail: "自然、俏皮"),
        .init(id: "baianran_v3.1", name: "白安然", group: .female, detail: "低沉、浑厚、气声"),
        .init(id: "xuyanchu_v3.1", name: "许言初", group: .female, detail: "沉稳、磁性"),
        .init(id: "yezhiqing_v3.1", name: "叶知晴", group: .female, detail: "轻快、自然"),
        .init(id: "andi_v3.1", name: "安迪", group: .male, detail: "ABC口音"),
        .init(id: "anyuqing_v3.1", name: "安语晴", group: .female, detail: "甜妹"),
        .init(id: "linxiaoling_v3.1", name: "林小灵", group: .female, detail: "甜妹"),
        .init(id: "longfeifei_v3.1", name: "龙菲菲", group: .female, detail: "甜妹"),
        .init(id: "longjing_v3.1", name: "龙婧", group: .female, detail: "质感、沉稳"),
        .init(id: "longqiang_v3.1", name: "龙嫱", group: .female, detail: "浪漫、风情"),
        .init(id: "longyan_v3.1", name: "龙颜", group: .female, detail: "温暖、自然、亲切"),
        .init(id: "longxiaobai_v3.1", name: "龙小白", group: .female, detail: "磁性、质感"),
        .init(id: "longyue_v3.1", name: "龙悦", group: .female, detail: "温暖、磁性"),
        .init(id: "longcheng_v3.1", name: "龙橙", group: .male, detail: "智慧、磁性"),
        .init(id: "longlaotie_v3.1", name: "龙老铁", group: .male, detail: "东北、直率"),
        .init(id: "longshao_v3.1", name: "龙邵", group: .male, detail: "积极、元气"),
        .init(id: "longshu_v3.1", name: "龙书", group: .male, detail: "沉稳、磁性"),
        .init(id: "longze_v3.1", name: "龙泽", group: .male, detail: "温暖、元气、自然"),
        .init(id: "longhao_v3.1", name: "龙浩", group: .male, detail: "多情、忧郁"),
        .init(id: "longjin_v3.1", name: "龙津", group: .male, detail: "优雅、温润"),
        .init(id: "longnan_v3.1", name: "龙楠", group: .male, detail: "睿智"),
        .init(id: "longshuo_v3.1", name: "龙硕", group: .male, detail: "博才、干练"),
        .init(id: "longtian_v3.1", name: "龙天", group: .male, detail: "磁性、理智"),
        .init(id: "longxiaocheng_v3.1", name: "龙小诚", group: .male, detail: "磁性、低音"),
        .init(id: "longke_v3.1", name: "龙可", group: .child, detail: "懵懂"),
        .init(id: "loongbella_v3.1", name: "Bella", group: .bilingual, detail: "干练、磁性、知性"),
    ]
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
        case shaanxi = "zh-sx", yunnan = "zh-yn", ningbo = "zh-nb", gansu = "zh-gs"

        var title: String {
            switch self {
            case .automatic: return "自动"
            case .shanghai: return "上海话"
            case .cantonese: return "广东话"
            case .northeast: return "东北话"
            case .chongqing: return "重庆话"
            case .shaanxi: return "陕西话"
            case .yunnan: return "云南话"
            case .ningbo: return "宁波话"
            case .gansu: return "甘肃话"
            }
        }
    }

    var voiceID = "longanhuan_v3.1"
    var rate = 1.0
    var pitch = 1.0
    var volume = 50
    var style = Style.standard
    var customInstruction = ""
    var dialect = Dialect.automatic

    var voice: QwenVoice { QwenVoice.all.first { $0.id == voiceID } ?? QwenVoice.all[0] }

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
