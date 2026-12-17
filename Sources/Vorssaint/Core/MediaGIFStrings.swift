// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

/// The GIF maker's length limit message (it used to live with the recorder).
enum MediaGIFStrings {
    static func tooLongFormat(_ language: AppLanguage) -> String {
        switch language {
        case .enUS: return "A GIF can be up to %d seconds long"
        case .ptBR: return "Um GIF pode ter até %d segundos"
        case .tr: return "GIF en fazla %d saniye uzunluğunda olabilir"
        case .ru: return "GIF может длиться до %d секунд"
        case .es: return "Un GIF puede durar como máximo %d segundos"
        case .sk: return "Maximálna dĺžka GIF: %d s"
        case .de: return "Ein GIF darf höchstens %d Sekunden lang sein"
        case .fr: return "Un GIF peut durer jusqu’à %d secondes"
        case .it: return "Una GIF può durare al massimo %d secondi"
        case .ja: return "GIFの長さは最大%d秒です"
        case .ko: return "GIF는 최대 %d초까지 만들 수 있습니다"
        case .zhHans: return "GIF 最长为 %d 秒"
        case .zhTW: return "GIF 長度最多 %d 秒"
        case .zhHK: return "GIF 最長 %d 秒"
        case .nl: return "Een GIF kan maximaal %d seconden lang zijn"
        case .ca: return "Un GIF pot durar com a màxim %d segons"
        case .cs: return "Maximální délka GIF: %d s"
        case .uk: return "GIF може тривати щонайбільше %d с"
        }
    }
}
