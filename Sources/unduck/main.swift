import DuckingCore
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)

func usage() -> Never {
    FileHandle.standardError.write(Data((L10n.text(.cliUsage) + "\n").utf8))
    exit(2)
}

func runHeadless() -> Never {
    let engine = Engine()
    engine.start()
    let signals = onTerminate { engine.shutdown() }
    var last = ""
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now() + 0.25, repeating: 0.25)
    timer.setEventHandler {
        let p = MenuPresentation(engine.snapshot)
        let text = ([p.headline] + p.deviceLines.map { "  " + $0 } + p.errors.map { "  ⚠︎ " + $0 }).joined(separator: "\n")
        if text != last { print(Date().formatted(date: .omitted, time: .standard) + "  " + text); last = text }
    }
    timer.resume()
    withExtendedLifetime(signals) { dispatchMain() }
}

let args = CommandLine.arguments.dropFirst()
switch args.first {
case nil: UnduckApp.main()
case Pilot.argument?: guard let uid = args.dropFirst().first else { usage() }; Pilot.runChild(deviceUID: uid)
case "run"?: runHeadless()
case "measure"?:
    guard let options = Measure.Options(args.dropFirst()) else { usage() }
    do { try Measure.run(options) } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
default: usage()
}
