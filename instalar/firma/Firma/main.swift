// Nothing to see: Xcode builds this empty app only to get, from Apple, the
// permit that the real one is then signed with. See "Instalar en iPhone.command".
import UIKit

class Delegate: UIResponder, UIApplicationDelegate {}
UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(Delegate.self))
