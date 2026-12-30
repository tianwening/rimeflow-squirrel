import Foundation

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
  guard condition() else {
    fatalError("FAILED: \(message)")
  }
  print("PASS: \(message)")
}

let unquoted = """
distribution_name: RimeFlow
distribution_version: 1.1.2
rime_version: 1.19.0
"""
check(
  RimeFlowVersionPolicy.distributionVersion(in: unquoted) == "1.1.2",
  "reads unquoted distribution version"
)

let quoted = """
  distribution_version: "1.2.0"
"""
check(
  RimeFlowVersionPolicy.distributionVersion(in: quoted) == "1.2.0",
  "reads quoted distribution version"
)
check(
  RimeFlowVersionPolicy.distributionVersion(in: "rime_version: 1.19.0\n") == nil,
  "missing distribution version returns nil"
)
check(
  RimeFlowVersionPolicy.shouldForceFullDeployment(
    installedVersion: "1.1.2",
    runningVersion: "1.2.0"
  ),
  "version change forces full deployment"
)
check(
  !RimeFlowVersionPolicy.shouldForceFullDeployment(
    installedVersion: "1.2.0",
    runningVersion: "1.2.0"
  ),
  "same version keeps normal deployment"
)
check(
  !RimeFlowVersionPolicy.shouldForceFullDeployment(
    installedVersion: nil,
    runningVersion: "1.2.0"
  ),
  "missing installed version does not force deployment"
)
print("ALL VERSION POLICY CHECKS PASSED")
