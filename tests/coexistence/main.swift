import Foundation

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let start = Date(timeIntervalSince1970: 1_800_000_000)

func detectsRelaunch(upstream: Bool, at offset: TimeInterval) -> Bool {
  InputMethodLaunchGuard.detectsRapidRelaunch(
    isUpstreamIdentity: upstream,
    directory: directory,
    now: start.addingTimeInterval(offset)
  )
}

precondition(!detectsRelaunch(upstream: false, at: 0), "First RimeFlow launch should proceed")
precondition(!detectsRelaunch(upstream: true, at: 1), "RimeFlow must not block Squirrel")
precondition(detectsRelaunch(upstream: true, at: 2), "Squirrel still detects its own rapid relaunch")
precondition(!detectsRelaunch(upstream: false, at: 3), "Squirrel must not block RimeFlow")
precondition(detectsRelaunch(upstream: false, at: 4), "RimeFlow still detects its own rapid relaunch")
print("PASS: independent launch histories with relaunch protection for both input methods")
