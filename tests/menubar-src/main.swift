// The menu bar settings' checks that need no drawing: the extra usage item's own look (ExtraLook).
import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", name); if !ok { failures += 1 } }

typealias Look = MenuBarImage.ExtraLook
typealias Key = MenuBarImage.Options.Key

/// The extra item's own settings after `migrate`, from settings saved before it had them.
func migratedAll(_ saved: [String: Any]) -> (number: String?, projection: String?, ahead: String?, pace: Bool?) {
    let suite = "local.usagemeter.tests.menubar"
    let d = UserDefaults(suiteName: suite)!
    d.removePersistentDomain(forName: suite)
    defer { d.removePersistentDomain(forName: suite) }
    for (k, v) in saved { d.set(v, forKey: k) }
    Look.migrate(d)
    return (d.string(forKey: Look.numberKey), d.string(forKey: Look.projectionKey), d.string(forKey: Look.aheadKey),
            d.object(forKey: Look.paceKey) as? Bool)
}
func migrated(_ saved: [String: Any]) -> (number: String?, projection: String?) {
    let m = migratedAll(saved); return (m.number, m.projection)
}

check("nothing saved: % and no projection", migrated([:]) == ("percent", "off"))
check("Extra as Amount and Projection on are copied",
      migrated([Key.budgetAs: "amount", Key.projection: "on"]) == ("amount", "on"))
check("Number off hid its number, so it stays off", migrated([Key.percent: false, Key.budgetAs: "amount"]).number == "off")
check("its own choice is kept",
      migrated([Look.numberKey: "percent", Key.budgetAs: "amount", Key.percent: false]).number == "percent")

let fresh = migratedAll([:])
check("nothing saved: When ahead +N and the pace tick on", fresh.ahead == "points" && fresh.pace == true)
let chosen = migratedAll([Key.ahead: true, Key.aheadAs: "early", Key.pace: false])
check("When ahead early and no pace tick are copied", chosen.ahead == "early" && chosen.pace == false)
check("When ahead off stays off", migratedAll([Key.ahead: false, Key.aheadAs: "left"]).ahead == "off")
check("0.2.1's copy is kept, the new ones added",
      migratedAll([Look.numberKey: "amount", Look.projectionKey: "on", Key.ahead: false])
      == ("amount", "on", "off", true))

let main = MenuBarImage.Options(pace: true, ahead: true, aheadAs: .points, budgetAs: .percent, projection: .on)
let own = Look.options(main, number: "amount", projection: "off", ahead: "left", pace: false)
check("its own number, projection, When ahead and pace tick, not the limits'",
      own.percent && own.budgetAs == .amount && own.projection == .off && own.ahead && own.aheadAs == .left && !own.pace)
check("Number off and When ahead off",
      { let o = Look.options(main, number: "off", projection: "on", ahead: "off", pace: true); return !o.percent && !o.ahead }())
check("Indicator Same follows the limits', its own doesn't",
      Look.style(saved: "same", main: .dots) == .dots && Look.style(saved: "bars", main: .dots) == .bars)

print(failures == 0 ? "menubar: all passed" : "menubar: \(failures) failed")
exit(failures == 0 ? 0 : 1)
