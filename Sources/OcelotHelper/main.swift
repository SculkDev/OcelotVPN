import Foundation

// launchd starts us on demand through the Mach service declared in
// Contents/Library/LaunchDaemons/org.openconnect.Ocelot.Helper.plist.
let service = HelperService()
service.run()
