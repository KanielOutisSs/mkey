#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import "MKBridge.h"
#include "Engine.h"
#include <cassert>
#include <cstdio>
#include <string>

extern "C" {
    extern CGEventFlags _flag, _lastFlag;
    extern bool _hasJustUsedHotKey, _mkEngineSuspended;
    extern bool _axCachedIsSecureField;
    extern CFAbsoluteTime _axCacheTime;
    extern CFAbsoluteTime _lastKeystrokeTime;
    void MKResetAfterInputInterruption(void);
    CGEventRef MKEngineCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *refcon);
}

static std::string readUnicode(CGEventRef event) {
    UniChar buf[8] = {0};
    UniCharCount len = 0;
    CGEventKeyboardGetUnicodeString(event, 8, &len, buf);
    NSString *s = [[NSString alloc] initWithCharacters:buf length:len];
    return s ? std::string([s UTF8String]) : "";
}

int main() {
    @autoreleasepool {
        // Loads the real engine/hook, but does not install an event tap or post keys.
        [MKBridge prepareEngine];
        vLanguage = 1;
        vCodeTable = 0;
        vCheckSpelling = 0;
        vUseMacro = 0;
        vSetCheckSpelling();
        auto *packet = static_cast<vKeyHookState *>(vKeyInit());
        vKeyHandleEvent(vKeyEvent::Keyboard, vKeyEventState::KeyDown, KEY_A);
        vKeyHandleEvent(vKeyEvent::Keyboard, vKeyEventState::KeyDown, KEY_A);
        assert(packet->code == vWillProcess);
        _flag = _lastFlag = kCGEventFlagMaskControl | kCGEventFlagMaskShift;
        _hasJustUsedHotKey = true;
        _lastKeystrokeTime = 123;
        _mkEngineSuspended = true;
        MKResetAfterInputInterruption();
        assert(_flag == 0 && _lastFlag == 0 && !_hasJustUsedHotKey && _lastKeystrokeTime == 0);
        assert(_mkEngineSuspended && vLanguage == 1 && vCodeTable == 0);
        vKeyHandleEvent(vKeyEvent::Keyboard, vKeyEventState::KeyDown, KEY_A);
        assert(packet->code == vDoNothing);
        vKeyHandleEvent(vKeyEvent::Keyboard, vKeyEventState::KeyDown, KEY_A);
        assert(packet->code == vWillProcess && packet->backspaceCount == 1 && packet->newCharCount == 1);

        // Password field (AXSecureTextField) bypass: keeps JIS->ANSI active while
        // preventing Vietnamese composition (e.g. 'a'+'s' -> 'á' or '[' -> 'ơ').
        _mkEngineSuspended = false;
        vJisToAnsi = 1;
        vJisShiftNumberRow = 0;
        vUpperCaseFirstChar = 1;
        startNewSession();
        _axCachedIsSecureField = true;
        _axCacheTime = CFAbsoluteTimeGetCurrent();

        // 'a' then 's' in a password field must pass through raw (no Vietnamese 'á')
        CGEventRef evA = CGEventCreateKeyboardEvent(NULL, kVK_ANSI_A, true);
        CGEventSetIntegerValueField(evA, kCGKeyboardEventKeyboardType, 93);
        assert(MKEngineCallback(NULL, kCGEventKeyDown, evA, NULL) == evA);
        CFRelease(evA);

        CGEventRef evS = CGEventCreateKeyboardEvent(NULL, kVK_ANSI_S, true);
        CGEventSetIntegerValueField(evS, kCGKeyboardEventKeyboardType, 93);
        assert(MKEngineCallback(NULL, kCGEventKeyDown, evS, NULL) == evS);
        CFRelease(evS);

        // Shift+2 on JIS in password field must normalize to ANSI '@' and pass through
        CGEventRef evAt = CGEventCreateKeyboardEvent(NULL, kVK_ANSI_2, true);
        CGEventSetFlags(evAt, kCGEventFlagMaskShift);
        CGEventSetIntegerValueField(evAt, kCGKeyboardEventKeyboardType, 93);
        assert(MKEngineCallback(NULL, kCGEventKeyDown, evAt, NULL) == evAt);
        assert(CGEventGetIntegerValueField(evAt, kCGKeyboardEventKeyboardType) == 40);
        assert(readUnicode(evAt) == "@");
        CFRelease(evAt);

        // Physical JIS '@' key (kVK_ANSI_LeftBracket) must normalize to '[' and NOT become Telex 'ơ'
        CGEventRef evLB = CGEventCreateKeyboardEvent(NULL, kVK_ANSI_LeftBracket, true);
        CGEventSetIntegerValueField(evLB, kCGKeyboardEventKeyboardType, 93);
        assert(MKEngineCallback(NULL, kCGEventKeyDown, evLB, NULL) == evLB);
        assert(readUnicode(evLB) == "[");
        CFRelease(evLB);

        // Focus-navigation key (Tab) must invalidate the cached password-field state
        CGEventRef evTab = CGEventCreateKeyboardEvent(NULL, kVK_Tab, true);
        assert(MKEngineCallback(NULL, kCGEventKeyDown, evTab, NULL) == evTab);
        assert(_axCacheTime == 0 && _axCachedIsSecureField == false);
        CFRelease(evTab);

        std::puts("PASS: real hook resets composition/modifiers, bypasses password fields with JIS-to-ANSI, and invalidates cache on focus navigation");
    }
}
