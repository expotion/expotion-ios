import Testing
@testable import ExpCalc

struct AppEnvironmentTests {
    @Test(arguments: ["nutrition.snapshot", "home.widget.snapshot", "routine-inbox.json", "expcalc.water.a"])
    func productionBackedDevSharesOnlyItsOwnKeys(_ name: String) {
        let local = AppEnvironment.key(name, production: false, bundleID: "ru.expcalc.app.dev")
        let live = AppEnvironment.key(name, production: true, bundleID: "ru.expcalc.app.dev")
        #expect(local == name)
        #expect(live != local)
        #expect(live == AppEnvironment.key(name, production: true, bundleID: "ru.expcalc.app.dev.widgets"))
        #expect(AppEnvironment.key(name, production: true, bundleID: "ru.expcalc.app") == name)
    }
}
