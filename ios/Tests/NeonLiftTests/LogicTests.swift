import Foundation
import Testing
import SwiftData
@testable import NeonLift

private let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Australia/Brisbane")!
    return c
}()

private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
    cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
}

@Test func weekStartsOnTheResetDay() {
    // Tue 1 Dec 2026. Monday reset → Mon 30 Nov. Thursday reset → Thu 26 Nov.
    let now = date(2026, 12, 1)
    #expect(Week.start(of: now, resetWeekday: 2, calendar: cal) == date(2026, 11, 30, 0))
    #expect(Week.start(of: now, resetWeekday: 5, calendar: cal) == date(2026, 11, 26, 0))
    #expect(Week.start(of: now, resetWeekday: 3, calendar: cal) == date(2026, 12, 1, 0))
    #expect(Week.daysLeft(now: now, resetWeekday: 5, calendar: cal) == 2)
    #expect(Week.daysLeft(now: now, resetWeekday: 3, calendar: cal) == 7)
}

@Test func clockAndPace() {
    #expect(Fmt.clock(261) == "4:21")
    #expect(Fmt.clock(1694) == "28:14")
    #expect(Fmt.clock(3725) == "1:02:05")
    #expect(Fmt.pace(seconds: 1694, metres: 5200, type: .run) == "5:26 /km")
    #expect(Fmt.pace(seconds: 261, metres: 1000, type: .ski) == "2:11 /500 m")
    #expect(Fmt.pace(seconds: 3270, metres: 22000, type: .ride) == "24.2 km/h")
    #expect(Fmt.pace(seconds: 0, metres: 5000, type: .run) == nil)
}

@Test func numbersAndUnits() {
    #expect(Fmt.num(80) == "80")
    #expect(Fmt.num(77.5) == "77.5")
    #expect(Fmt.weight(0, .kg) == "Body")
    #expect(Fmt.weight(100, .lbs) == "220.5 lbs")
    #expect(abs(WeightUnit.lbs.toKg(220.462) - 100) < 0.01)
    #expect(Fmt.timeOfDay(date(2026, 12, 1, 6).addingTimeInterval(42 * 60), calendar: cal) == "6:42am")
    #expect(Fmt.timeOfDay(date(2026, 12, 1, 17).addingTimeInterval(40 * 60), calendar: cal) == "5:40pm")
}

@Test func autoSkyFollowsTheClock() {
    #expect(SkyChoice.resolve("auto", at: date(2026, 12, 1, 6), calendar: cal) == .dawn)
    #expect(SkyChoice.resolve("auto", at: date(2026, 12, 1, 12), calendar: cal) == .clean)
    #expect(SkyChoice.resolve("auto", at: date(2026, 12, 1, 18), calendar: cal) == .sundown)
    #expect(SkyChoice.resolve("auto", at: date(2026, 12, 1, 22), calendar: cal) == .night)
    #expect(SkyChoice.resolve("onshore", at: date(2026, 12, 1, 22), calendar: cal) == .onshore)
}

@Test func verdictsForWeightsAndTimes() {
    let w = Progress.verdict(values: [75, 77.5, 80], tracking: .weightReps, unit: .kg)
    #expect(w?.text == "New best · up 2.5 kg")
    let same = Progress.verdict(values: [80, 77.5, 77.5], tracking: .weightReps, unit: .kg)
    #expect(same?.text == "Same as last session")
    let t = Progress.verdict(values: [273, 263, 261], tracking: .timeDistance, unit: .kg)
    #expect(t?.text == "New best · 2 s faster")
    let slower = Progress.verdict(values: [261, 265], tracking: .timeReps, unit: .kg)
    #expect(slower?.text == "4 s slower than last time")
}

@Test func fitbitZonesFromHeartRateReserve() {
    let z = HeartZones(resting: 58, maximum: 190)
    #expect(z.fatBurnFrom == 111)
    #expect(z.cardioFrom == 138)
    #expect(z.peakFrom == 171)
    #expect(z.zone(for: 110) == .below)
    #expect(z.zone(for: 111) == .fatBurn)
    #expect(z.zone(for: 137) == .fatBurn)
    #expect(z.zone(for: 138) == .cardio)
    #expect(z.zone(for: 171) == .peak)
    #expect(z.range(.cardio) == "138–170")
    #expect(z.range(.peak) == "171+")
    #expect(HeartZone.cardio.label == "Zone 2 · Cardio")
}

@Test func bluetoothHeartRateParsing() {
    #expect(HeartRateMonitor.parse(Data([0x00, 142])) == 142)            // 8-bit value
    #expect(HeartRateMonitor.parse(Data([0x01, 0x2C, 0x01])) == 300)     // 16-bit value
    #expect(HeartRateMonitor.parse(Data([0x16, 128, 0x10, 0x03])) == 128) // with RR intervals after
    #expect(HeartRateMonitor.parse(Data([0x01, 0x2C])) == nil)           // truncated
}

@Test func liveAndFitbitSessionsOverlap() {
    let start = date(2026, 12, 1, 18)
    #expect(HealthSync.overlap(start, 2700, start.addingTimeInterval(60), 2600) > 0.9)
    #expect(HealthSync.overlap(start, 1800, start.addingTimeInterval(3600), 1800) == 0)
}

@Test func neonColoursMapToLineup() {
    #expect(Accent.fromNeon("#00f0ff") == "#4de3ff")
    #expect(Accent.fromNeon("#39FF14") == "#7cf0b0")
    #expect(Accent.fromNeon("#ffa94d") == "#ffa94d")
    #expect(Accent.fromNeon("nonsense") == "#4de3ff")
}

@Test func webBackupParsesBothSessionShapes() throws {
    let json = """
    {"unit":"kg",
     "exercises":[{"id":"a","name":"Bench Press","color":"#00f0ff"},{"id":"b","name":"Squat","color":"#39ff14"}],
     "sessions":[
       {"id":"1","exerciseId":"a","date":"2026-11-27","weight":77.5,"reps":5,"sets":3},
       {"id":"2","exerciseId":"b","date":"2026-11-20","sets":[{"weight":100,"reps":5},{"weight":105,"reps":3},{"weight":95,"reps":8}]}
     ],
     "bodyweight":[{"id":"w","date":"2026-11-24","weight":83.0}],
     "radar":{"resetWeekday":1,"items":["a","b"]}}
    """
    let b = try WebBackup.parse(Data(json.utf8))
    #expect(b.exercises.map(\.colorHex) == ["#4de3ff", "#7cf0b0"])
    #expect(b.sessions.count == 2)
    #expect(b.sessions[0] == .init(exerciseID: "a", day: DateComponents(year: 2026, month: 11, day: 27, hour: 12), weightKg: 77.5, reps: 5, sets: 3))
    #expect(b.sessions[1].weightKg == 105)
    #expect(b.sessions[1].reps == 3)
    #expect(b.sessions[1].sets == 3)
    #expect(b.weights.first?.kg == 83.0)
}

@Test func webBackupConvertsPounds() throws {
    let json = """
    {"unit":"lbs","exercises":[{"id":"a","name":"Deadlift"}],
     "sessions":[{"exerciseId":"a","date":"2026-11-01","weight":220.462,"reps":5,"sets":1}],
     "bodyweight":[{"date":"2026-11-01","weight":181.6}]}
    """
    let b = try WebBackup.parse(Data(json.utf8))
    #expect(abs(b.sessions[0].weightKg - 100) < 0.01)
    #expect(abs(b.weights[0].kg - 82.37) < 0.01)
}

@Test func cloudDatesRoundTripPostgresTimestamps() {
    let d = CloudDate.date("2026-12-01T08:15:30.123456+00:00")
    #expect(d != nil)
    #expect(CloudDate.string(d!) == "2026-12-01T08:15:30.123Z")
    #expect(CloudDate.date("2026-12-01T08:15:30+00:00") != nil)
    #expect(CloudDate.date("2026-12-01T08:15:30.123Z").map { CloudDate.same($0, d!) } == true)
}

@Test func cloudFingerprintChangesOnlyWithTheRow() {
    let a = CloudBodyweightRow(id: UUID(), date: "2026-12-01T08:00:00.000Z", kg: 75.9, source: "manual")
    var b = a
    #expect(CloudSync.fingerprint(a) == CloudSync.fingerprint(b))
    b.kg = 76
    #expect(CloudSync.fingerprint(a) != CloudSync.fingerprint(b))
}

@MainActor @Test func webImportSkipsEmptyExercisesAndMatchesCurls() throws {
    let container = try ModelContainer(for: Schema(NeonLiftSchema.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let context = container.mainContext
    Seed.insertDefaults(context)
    let json = """
    {"unit":"kg",
     "exercises":[{"id":"a","name":"Curls"},{"id":"b","name":"77.5"},{"id":"c","name":"Incline bench"}],
     "sessions":[{"exerciseId":"a","date":"2026-09-01","weight":17.5,"reps":10,"sets":3},
                 {"exerciseId":"c","date":"2026-09-02","weight":50,"reps":8,"sets":3}],
     "bodyweight":[]}
    """
    let r = try BackupImporter.importData(Data(json.utf8), into: context)
    #expect(r.sessions == 2)
    #expect(r.newExercises == 1) // Incline bench; Curls went to Bicep Curl, 77.5 was skipped
    let names = try context.fetch(FetchDescriptor<Exercise>()).map(\.name)
    #expect(!names.contains("77.5"))
    #expect(!names.contains("Curls"))
    let curl = try context.fetch(FetchDescriptor<Exercise>()).first { $0.name == "Bicep Curl" }
    #expect(curl?.entries?.count == 1)
}
