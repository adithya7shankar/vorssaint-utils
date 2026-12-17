// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

/// The camera preview's failure message and retry button.
enum CameraPreviewStatusStrings {
    static func localized(_ language: AppLanguage) -> (cameraUnavailable: String, startCamera: String) {
        switch language {
        case .enUS: return ("The camera could not start. Try opening it again.", "Open camera")
        case .ptBR: return ("Não foi possível iniciar a câmera. Tente abri-la novamente.", "Abrir câmera")
        case .es: return ("No se pudo iniciar la cámara. Intenta abrirla de nuevo.", "Abrir cámara")
        case .sk: return ("Kameru sa nepodarilo spustiť. Skúste ju otvoriť znova.", "Otvoriť kameru")
        case .de: return ("Die Kamera konnte nicht starten. Versuche, sie erneut zu öffnen.", "Kamera öffnen")
        case .fr: return ("La caméra n’a pas pu démarrer. Essayez de l’ouvrir à nouveau.", "Ouvrir la caméra")
        case .it: return ("Impossibile avviare la fotocamera. Prova ad aprirla di nuovo.", "Apri fotocamera")
        case .ru: return ("Не удалось запустить камеру. Попробуйте открыть её снова.", "Открыть камеру")
        case .tr: return ("Kamera başlatılamadı. Yeniden açmayı deneyin.", "Kamerayı aç")
        case .ja: return ("カメラを開始できませんでした。もう一度開いてください。", "カメラを開く")
        case .ko: return ("카메라를 시작할 수 없습니다. 다시 열어 보세요.", "카메라 열기")
        case .zhHans: return ("无法启动摄像头，请尝试重新打开。", "打开摄像头")
        case .zhTW: return ("無法啟動相機，請嘗試重新打開。", "打開相機")
        case .zhHK: return ("無法啟動相機，請嘗試重新開啟。", "開啟相機")
        case .nl: return ("De camera kon niet starten. Probeer deze opnieuw te openen.", "Open camera")
        case .ca: return ("No s’ha pogut iniciar la càmera. Prova de tornar a obrir-la.", "Obre la càmera")
        case .cs: return ("Kameru se nepodařilo spustit. Zkuste ji otevřít znovu.", "Otevřít kameru")
        case .uk: return ("Не вдалося запустити камеру. Спробуйте відкрити її знову.", "Відкрити камеру")
        }
    }
}
