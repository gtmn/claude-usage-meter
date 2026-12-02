// The menu bar settings' checks that need no drawing: the extra usage item's own look (ExtraLook).
import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", name); if !ok { failures += 1 } }

typealias Look = MenuBarImage.ExtraLook
typealias Key = MenuBarImage.Options.Key

/// The extra item's number and projection after `migrate`, from settings saved before 0.2.1.
func migrated(_ saved: [String: Any]) -> (number: String?, projection: String?) {
    let suite = "local.usagemeter.tests.menubar"
    let d = UserDefaults(suiteName: suite)!
    d.removePersistentDomain(forName: suite)
    defer { d.removePersistentDomain(forName: suite) }
    for (k, v) in saved { d.set(v, forKey: k) }
    Look.migrate(d)
    return (d.string(forKey: Look.numberKey), d.string(forKey: Look.projectionKey))
}

check("nothing saved: % and no projection", migrated([:]) == ("percent", "off"))
check("Extra as Amount and Projection on are copied",
      migrated([Key.budgetAs: "amount", Key.projection: "on"]) == ("amount", "on"))
check("Number off hid its number, so it stays off", migrated([Key.percent: false, Key.budgetAs: "amount"]).number == "off")
check("its own choice is kept",
      migrated([Look.numberKey: "percent", Key.budgetAs: "amount", Key.percent: false]).number == "percent")

let main = MenuBarImage.Options(percent: false, budgetAs: .percent, projection: .on)
let own = Look.options(main, number: "amount", projection: "off")
check("its number and projection, not the limits'", own.percent && own.budgetAs == .amount && own.projection == .off)
check("Number off", !Look.options(main, number: "off", projection: "on").percent)
check("Indicator Same follows the limits', its own doesn't",
      Look.style(saved: "same", main: .dots) == .dots && Look.style(saved: "bars", main: .dots) == .bars)

print(failures == 0 ? "menubar: all passed" : "menubar: \(failures) failed")
exit(failures == 0 ? 0 : 1)
