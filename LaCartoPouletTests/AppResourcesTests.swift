import SwiftUI
import Testing
import UIKit
@testable import LaCartoPoulet

struct AppResourcesTests {
    @Test func displayFontIsBundled() {
        #expect(UIFont(name: "Shrikhand-Regular", size: 17) != nil)
    }

    @Test(arguments: ["Yolk", "Comb", "Feet", "Crispy", "Ink", "Feather", "Flesh"])
    func colorTokenExists(name: String) {
        #expect(UIColor(named: name) != nil)
    }

    @Test(arguments: ["chicken-pin", "chicken-asleep", "chicken-crowned", "drumstick", "nest", "nest-hatched", "badge-egg", "badge-vane"])
    func iconExists(name: String) {
        #expect(UIImage(named: name) != nil)
    }
}
