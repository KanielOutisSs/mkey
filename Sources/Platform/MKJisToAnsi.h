//
//  MKJisToAnsi.h
//  mkey
//
//  Native JIS-to-ANSI conversion for Japanese MacBook / JIS keyboards:
//  - Detects JIS events per-keystroke via KBGetLayoutType so external ANSI
//    keyboards remain untouched.
//  - Remaps physical JIS virtual keycodes (number-row shift, Yen, Kana)
//    and rewrites keyboard type + Unicode string using Apple's US ANSI table.
//  - Applies system-level ANSI layout (com.apple.keylayout.Australian, identical
//    to US ANSI on both JIS and ANSI hardware) and built-in JIS HID key mappings
//    via /usr/bin/hidutil so Secure Input / password fields stay ANSI too.
//

#ifndef MKJisToAnsi_h
#define MKJisToAnsi_h

#include <Carbon/Carbon.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Returns true when the given macOS keyboard type belongs to the JIS family
/// (e.g. 42, 93 on Apple Silicon MacBook JIS). External ANSI boards return false.
bool MKIsJisKeyboardType(int64_t keyboardType);

/// Maps a physical JIS virtual keycode to its ANSI target keycode.
/// - Kana (104) -> Space (49). Eisu (102) is preserved for quick V/E toggle.
/// - When shiftNumberRow is true: 1..0, -, ^, Yen -> `..0, -, =.
/// - When shiftNumberRow is false: Yen (93) -> Grave (50).
CGKeyCode MKMapJisKeyCodeToAnsi(CGKeyCode keycode, bool shiftNumberRow);

/// Normalizes a live kCGEventKeyDown / kCGEventKeyUp event from a JIS keyboard
/// into a standard US ANSI event (keycode, keyboardType = 40, Unicode string).
/// Returns true if the event came from a JIS keyboard and was normalized.
bool MKJisToAnsiNormalizeEvent(CGEventType type, CGEventRef event, bool shiftNumberRow);

/// Applies US ANSI keyboard type + Unicode string to a synthesized keycode event
/// (used by SendKeyCode when vJisToAnsi is active).
void MKJisToAnsiNormalizeSynthesizedEvent(CGEventRef event, CGKeyCode keycode, CGEventFlags flags, bool keyDown);

/// Returns true when the given macOS keyboard input source is an English ASCII
/// US-ANSI layout whose JIS table diverges from ANSI (e.g. U.S. / ABC where
/// Shift+2 produces '"' on JIS keyboardType 93 instead of '@').
bool MKJisToAnsiInputSourceNeedsAnsiOverride(TISInputSourceRef source);

/// Builds the JSON payload passed to `hidutil property --set` for the built-in
/// JIS keyboard. Caller owns the returned CFStringRef and must CFRelease it.
CFStringRef MKJisToAnsiCopyHidMappingJson(bool enable, bool shiftNumberRow, bool remapModifiers);

/// Returns true when the number-row shift is actively applied at the HID driver
/// level so CGEventTap does not shift the same keycodes a second time.
bool MKJisToAnsiIsHidNumberRowActive(void);

/// Synchronizes system-level JIS-to-ANSI state:
/// - Built-in JIS HID key mappings (Kana -> Space, Yen -> Grave/Equal, optional
///   number-row shift, optional JIS Underscore -> Right Shift) via hidutil.
/// - System keyboard layout override to Apple's built-in US-ANSI-on-JIS layout
///   (com.apple.keylayout.Australian) so password fields / Secure Input type '@'
///   and all ANSI symbols natively.
/// Runs HID sync asynchronously unless synchronous is true (used on app exit).
void MKJisToAnsiSyncSystemState(bool enable, bool shiftNumberRow, bool remapModifiers, bool synchronous);

#ifdef __cplusplus
}
#endif

#endif /* MKJisToAnsi_h */
