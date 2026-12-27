import SwiftUI

/// Use `@ViewState` instead of `@State` in this project.
///
/// Since the macOS 27 SDK, `@State` resolves to a macro whose compiler plugin
/// (`SwiftUIMacros`) ships only with Xcode, not the Command Line Tools. The
/// `State` property wrapper it replaced is still public, and an alias can only
/// refer to that type, so this builds with either toolchain.
typealias ViewState<Value> = SwiftUI.State<Value>
