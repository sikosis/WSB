import SwiftUI

@main
struct WSBApp: App {
    var body: some Scene {
        Window("WHDLoad Slave Builder", id: "builder") {
            BuilderView()
                .frame(minWidth: 680, minHeight: 580)
        }
        .defaultSize(width: 760, height: 650)
    }
}
