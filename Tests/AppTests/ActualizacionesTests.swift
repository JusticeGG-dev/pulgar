import Foundation
import Sparkle
import Testing
@testable import Pulgar

@MainActor @Suite struct Actualizaciones {
    /// Ya pulsado «Instalar», al terminar la descarga no se pregunta otra vez. Se llama como lo llama Sparkle.
    @Test func conUnClicBasta() {
        let driver: any SPUUserDriver = OneClickDriver(hostBundle: .main, delegate: nil)
        var choice: SPUUserUpdateChoice?
        driver.showReady { choice = $0 }
        #expect(choice == .install)
    }
}
