import os

extension Logger {
    /// For failures that the box does not show. Read them with `log show --predicate 'subsystem == "io.github.sarthak0116.aside"'`.
    static let aside = Logger(subsystem: "io.github.sarthak0116.aside", category: "Aside")
}
