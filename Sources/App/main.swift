import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
signal(SIGPIPE, SIG_IGN)  // a dead helper process must not take the panel down

let args = CommandLine.arguments
let app = NSApplication.shared  // before the checks: some of them run it, and nil.run() would go on and open the real panel
app.setActivationPolicy(.accessory)
#if CHECKS
    runChecks()
    exit(3)  // a check that is not known here must never open the real app
#else
    let delegate = App()
    app.delegate = delegate
    app.run()
#endif
