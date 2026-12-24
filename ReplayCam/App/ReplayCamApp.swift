//
//  ReplayCamApp.swift
//  ReplayCam
//
//  Created by 王柏舜 on 2025/10/8.
//

import SwiftUI

@main
struct ReplayCamApp: App {
    init() {
        // The app sends nothing to the network (see OfflineGuard). In place from
        // the first moment, before any library gets a chance to connect.
        OfflineGuard.install()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
