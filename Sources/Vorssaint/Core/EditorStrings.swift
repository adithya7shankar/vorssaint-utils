// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

/// A few shared editor labels (they used to live with the Dynamic Island editor).
struct EditorStrings {
    let layout: String
    let reorderHint: String
    let openFeatures: String

    static func localized(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS: return Self(layout: "Layout", reorderHint: "Drag to reorder. Click the checkmark to show or hide.", openFeatures: "Open Features")
        case .ptBR: return Self(layout: "Layout", reorderHint: "Arraste para reordenar. Clique na marca para mostrar ou ocultar.", openFeatures: "Abrir Recursos")
        case .es: return Self(layout: "Diseño", reorderHint: "Arrastra para ordenar. Pulsa la marca para mostrar u ocultar.", openFeatures: "Abrir Funciones")
        case .sk: return Self(layout: "Rozloženie", reorderHint: "Presunutím zmeníte poradie. Kliknutím na fajku zobrazíte alebo skryjete.", openFeatures: "Otvoriť Funkcie")
        case .de: return Self(layout: "Layout", reorderHint: "Zum Sortieren ziehen. Mit dem Häkchen ein- oder ausblenden.", openFeatures: "Funktionen öffnen")
        case .fr: return Self(layout: "Disposition", reorderHint: "Glissez pour réordonner. Cliquez sur la coche pour afficher ou masquer.", openFeatures: "Ouvrir Fonctionnalités")
        case .it: return Self(layout: "Layout", reorderHint: "Trascina per riordinare. Fai clic sulla spunta per mostrare o nascondere.", openFeatures: "Apri Funzioni")
        case .ru: return Self(layout: "Макет", reorderHint: "Перетащите для сортировки. Нажмите галочку, чтобы показать или скрыть.", openFeatures: "Открыть функции")
        case .tr: return Self(layout: "Yerleşim", reorderHint: "Sıralamak için sürükleyin. Göstermek veya gizlemek için onay işaretine tıklayın.", openFeatures: "Özellikler’i aç")
        case .ja: return Self(layout: "レイアウト", reorderHint: "ドラッグして並べ替え、チェックマークで表示を切り替えます。", openFeatures: "機能を開く")
        case .ko: return Self(layout: "레이아웃", reorderHint: "드래그하여 순서를 바꾸고 체크 표시로 표시 여부를 바꾸세요.", openFeatures: "기능 열기")
        case .zhHans: return Self(layout: "布局", reorderHint: "拖动以排序。点击勾选标记来显示或隐藏。", openFeatures: "打开功能")
        case .zhTW: return Self(layout: "佈局", reorderHint: "拖移以排序。按一下勾選標記來顯示或隱藏。", openFeatures: "開啟功能")
        case .zhHK: return Self(layout: "佈局", reorderHint: "拖移以排序。按一下勾選標記來顯示或隱藏。", openFeatures: "開啟功能")
        case .nl: return Self(layout: "Indeling", reorderHint: "Sleep om de volgorde te wijzigen. Klik op het vinkje om te tonen of te verbergen.", openFeatures: "Open Functies")
        case .ca: return Self(layout: "Disposició", reorderHint: "Arrossega per reordenar. Fes clic a la marca de selecció per mostrar o ocultar.", openFeatures: "Obre Funcions")
        case .cs: return Self(layout: "Rozložení", reorderHint: "Přetažením změníte pořadí. Kliknutím na fajfku zobrazíte nebo skryjete.", openFeatures: "Otevřít Funkce")
        case .uk: return Self(layout: "Розкладка", reorderHint: "Перетягуйте, щоб змінити порядок. Натисніть галочку, щоб показати або сховати.", openFeatures: "Відкрити Функції")
        }
    }
}
