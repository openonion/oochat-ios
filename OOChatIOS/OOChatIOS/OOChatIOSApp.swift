//
//  OOChatIOSApp.swift
//  OOChatIOS
//
//  Created by Quintus on 7/10/2026.
//

import SwiftUI

@main
struct OOChatIOSApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--work-room-preview") {
                WorkRoomPreviewScreen()
            } else {
                ContentView()
            }
            #else
            ContentView()
            #endif
        }
    }
}
