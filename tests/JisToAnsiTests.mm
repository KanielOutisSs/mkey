#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import "MKJisToAnsi.h"
#include <cassert>
#include <cstdio>
#include <string>

static std::string readEventUnicode(CGEventRef event) {
    UniChar buf[8] = {0};
    UniCharCount len = 0;
    CGEventKeyboardGetUnicodeString(event, 8, &len, buf);
    NSString *s = [[NSString alloc] initWithCharacters:buf length:len];
    return s ? std::string([s UTF8String]) : "";
}

static CGEventRef makeTestEvent(CGKeyCode keycode, int64_t kbdType, CGEventFlags flags, const char *initialUtf8) {
    CGEventRef ev = CGEventCreateKeyboardEvent(NULL, keycode, true);
    CGEventSetFlags(ev, flags);
    CGEventSetIntegerValueField(ev, kCGKeyboardEventKeyboardType, kbdType);
    if (initialUtf8 != NULL) {
        NSString *s = [NSString stringWithUTF8String:initialUtf8];
        UniChar buf[8] = {0};
        NSUInteger len = MIN(s.length, (NSUInteger)8);
        [s getCharacters:buf range:NSMakeRange(0, len)];
        CGEventKeyboardSetUnicodeString(ev, len, buf);
    }
    return ev;
}

int main() {
    @autoreleasepool {
        // 1. JIS vs ANSI keyboard type detection
        assert(MKIsJisKeyboardType(93) == true);
        assert(MKIsJisKeyboardType(42) == true);
        assert(MKIsJisKeyboardType(40) == false);
        assert(MKIsJisKeyboardType(0) == false);
        assert(MKIsJisKeyboardType(-1) == false);

        // 2. Keycode mappings (shifted number row = true)
        assert(MKMapJisKeyCodeToAnsi(kVK_ANSI_1, true) == kVK_ANSI_Grave);
        assert(MKMapJisKeyCodeToAnsi(kVK_ANSI_2, true) == kVK_ANSI_1);
        assert(MKMapJisKeyCodeToAnsi(kVK_ANSI_3, true) == kVK_ANSI_2);
        assert(MKMapJisKeyCodeToAnsi(kVK_ANSI_4, true) == kVK_ANSI_3);
        assert(MKMapJisKeyCodeToAnsi(kVK_ANSI_5, true) == kVK_ANSI_4);
        assert(MKMapJisKeyCodeToAnsi(kVK_ANSI_6, true) == kVK_ANSI_5);
        assert(MKMapJisKeyCodeToAnsi(kVK_ANSI_7, true) == kVK_ANSI_6);
        assert(MKMapJisKeyCodeToAnsi(kVK_ANSI_8, true) == kVK_ANSI_7);
        assert(MKMapJisKeyCodeToAnsi(kVK_ANSI_9, true) == kVK_ANSI_8);
        assert(MKMapJisKeyCodeToAnsi(kVK_ANSI_0, true) == kVK_ANSI_9);
        assert(MKMapJisKeyCodeToAnsi(kVK_ANSI_Minus, true) == kVK_ANSI_0);
        assert(MKMapJisKeyCodeToAnsi(kVK_ANSI_Equal, true) == kVK_ANSI_Minus);
        assert(MKMapJisKeyCodeToAnsi(kVK_JIS_Yen, true) == kVK_ANSI_Equal);
        assert(MKMapJisKeyCodeToAnsi(kVK_JIS_Eisu, true) == kVK_JIS_Eisu);
        assert(MKMapJisKeyCodeToAnsi(kVK_JIS_Kana, true) == kVK_Space);

        // 3. Keycode mappings (shifted number row = false)
        assert(MKMapJisKeyCodeToAnsi(kVK_ANSI_1, false) == kVK_ANSI_1);
        assert(MKMapJisKeyCodeToAnsi(kVK_ANSI_2, false) == kVK_ANSI_2);
        assert(MKMapJisKeyCodeToAnsi(kVK_JIS_Yen, false) == kVK_ANSI_Grave);
        assert(MKMapJisKeyCodeToAnsi(kVK_JIS_Eisu, false) == kVK_JIS_Eisu);
        assert(MKMapJisKeyCodeToAnsi(kVK_JIS_Kana, false) == kVK_Space);

        // 4. Full CGEvent normalization from JIS (kbdType = 93) -> ANSI (kbdType = 40)
        struct Case {
            CGKeyCode srcVk;
            CGEventFlags flags;
            const char *jisChar;
            bool shiftRow;
            CGKeyCode wantVk;
            const char *wantUtf8;
        };
        const Case cases[] = {
            // Shifted number row: physical 3 + Shift -> ANSI 2 + Shift -> '@'
            {kVK_ANSI_3, kCGEventFlagMaskShift, "#", true, kVK_ANSI_2, "@"},
            // Unshifted number row: physical 2 + Shift -> ANSI 2 + Shift -> '@'
            {kVK_ANSI_2, kCGEventFlagMaskShift, "\"", false, kVK_ANSI_2, "@"},
            // Physical 1 -> Grave '`' / '~' when shifted row enabled
            {kVK_ANSI_1, 0, "1", true, kVK_ANSI_Grave, "`"},
            {kVK_ANSI_1, kCGEventFlagMaskShift, "!", true, kVK_ANSI_Grave, "~"},
            // Physical Yen -> '=' / '+' when shifted row enabled, '`' when disabled
            {kVK_JIS_Yen, 0, "\\", true, kVK_ANSI_Equal, "="},
            {kVK_JIS_Yen, kCGEventFlagMaskShift, "|", true, kVK_ANSI_Equal, "+"},
            {kVK_JIS_Yen, 0, "\\", false, kVK_ANSI_Grave, "`"},
            // Physical '@' (right of P) -> '[' / '{'
            {kVK_ANSI_LeftBracket, 0, "@", true, kVK_ANSI_LeftBracket, "["},
            {kVK_ANSI_LeftBracket, kCGEventFlagMaskShift, "`", true, kVK_ANSI_LeftBracket, "{"},
            // Physical '[' -> ']' / '}'
            {kVK_ANSI_RightBracket, 0, "[", true, kVK_ANSI_RightBracket, "]"},
            {kVK_ANSI_RightBracket, kCGEventFlagMaskShift, "{", true, kVK_ANSI_RightBracket, "}"},
            // Physical ':' -> '\'' / '"'
            {kVK_ANSI_Quote, 0, ":", true, kVK_ANSI_Quote, "'"},
            {kVK_ANSI_Quote, kCGEventFlagMaskShift, "*", true, kVK_ANSI_Quote, "\""},
            // Physical ']' (next to Return) -> '\\' / '|'
            {kVK_ANSI_Backslash, 0, "]", true, kVK_ANSI_Backslash, "\\"},
            {kVK_ANSI_Backslash, kCGEventFlagMaskShift, "}", true, kVK_ANSI_Backslash, "|"},
            // Physical Eisu is preserved for quick V/E toggle; Kana -> Space ' '
            {kVK_JIS_Eisu, 0, "", true, kVK_JIS_Eisu, ""},
            {kVK_JIS_Kana, 0, "", true, kVK_Space, " "},
        };

        for (const auto &tc : cases) {
            CGEventRef ev = makeTestEvent(tc.srcVk, 93, tc.flags, tc.jisChar);
            bool normalized = MKJisToAnsiNormalizeEvent(kCGEventKeyDown, ev, tc.shiftRow);
            assert(normalized == true);
            assert(CGEventGetIntegerValueField(ev, kCGKeyboardEventKeyboardType) == 40);
            assert((CGKeyCode)CGEventGetIntegerValueField(ev, kCGKeyboardEventKeycode) == tc.wantVk);
            assert(readEventUnicode(ev) == std::string(tc.wantUtf8));
            CFRelease(ev);
        }

        // 5. Command / Control shortcuts & letters must NOT override Unicode string
        // (calling CGEventKeyboardSetUnicodeString on Cmd+Q breaks macOS menu shortcuts)
        {
            CGEventRef cmdQ = makeTestEvent(kVK_ANSI_Q, 93, kCGEventFlagMaskCommand, "");
            assert(MKJisToAnsiNormalizeEvent(kCGEventKeyDown, cmdQ, false) == true);
            assert((CGKeyCode)CGEventGetIntegerValueField(cmdQ, kCGKeyboardEventKeycode) == kVK_ANSI_Q);
            assert(readEventUnicode(cmdQ).empty());
            CFRelease(cmdQ);

            CGEventRef cmdBracket = makeTestEvent(kVK_ANSI_LeftBracket, 93, kCGEventFlagMaskCommand, "");
            assert(MKJisToAnsiNormalizeEvent(kCGEventKeyDown, cmdBracket, false) == true);
            assert(CGEventGetIntegerValueField(cmdBracket, kCGKeyboardEventKeyboardType) == 40);
            assert(readEventUnicode(cmdBracket).empty());
            CFRelease(cmdBracket);

            CGEventRef ctrlC = makeTestEvent(kVK_ANSI_C, 93, kCGEventFlagMaskControl, "");
            assert(MKJisToAnsiNormalizeEvent(kCGEventKeyDown, ctrlC, false) == true);
            assert(readEventUnicode(ctrlC).empty());
            CFRelease(ctrlC);
        }

        // 6. External ANSI keyboard (kbdType = 40) must remain completely untouched
        {
            CGEventRef ev = makeTestEvent(kVK_ANSI_1, 40, 0, "1");
            bool normalized = MKJisToAnsiNormalizeEvent(kCGEventKeyDown, ev, true);
            assert(normalized == false);
            assert(CGEventGetIntegerValueField(ev, kCGKeyboardEventKeyboardType) == 40);
            assert((CGKeyCode)CGEventGetIntegerValueField(ev, kCGKeyboardEventKeycode) == kVK_ANSI_1);
            assert(readEventUnicode(ev) == "1");
            CFRelease(ev);
        }

        // 7. System input source override detection for Secure Input / password fields
        {
            auto copySource = [](NSString *sid) -> TISInputSourceRef {
                NSDictionary *filter = @{ (__bridge NSString *)kTISPropertyInputSourceID : sid };
                CFArrayRef list = TISCreateInputSourceList((__bridge CFDictionaryRef)filter, true);
                if (!list) return NULL;
                TISInputSourceRef src = CFArrayGetCount(list) > 0
                    ? (TISInputSourceRef)CFRetain(CFArrayGetValueAtIndex(list, 0))
                    : NULL;
                CFRelease(list);
                return src;
            };

            assert(MKJisToAnsiInputSourceNeedsAnsiOverride(NULL) == false);

            TISInputSourceRef us = copySource(@"com.apple.keylayout.US");
            assert(us != NULL);
            assert(MKJisToAnsiInputSourceNeedsAnsiOverride(us) == true);
            CFRelease(us);

            TISInputSourceRef abc = copySource(@"com.apple.keylayout.ABC");
            if (abc != NULL) {
                assert(MKJisToAnsiInputSourceNeedsAnsiOverride(abc) == true);
                CFRelease(abc);
            }

            TISInputSourceRef aus = copySource(@"com.apple.keylayout.Australian");
            assert(aus != NULL);
            assert(MKJisToAnsiInputSourceNeedsAnsiOverride(aus) == false);
            // Verify Australian produces US ANSI '@' on Shift+2 even on JIS kbdType 93 and 42
            CFDataRef ausData = (CFDataRef)TISGetInputSourceProperty(aus, kTISPropertyUnicodeKeyLayoutData);
            assert(ausData != NULL);
            const UCKeyboardLayout *ausLayout = (const UCKeyboardLayout *)CFDataGetBytePtr(ausData);
            for (UInt32 kbd : { (UInt32)40, (UInt32)42, (UInt32)93 }) {
                UInt32 dead = 0; UniChar ch[8] = {0}; UniCharCount len = 0;
                OSStatus err = UCKeyTranslate(ausLayout, kVK_ANSI_2, kUCKeyActionDown,
                                              (shiftKey >> 8), kbd, kUCKeyTranslateNoDeadKeysBit,
                                              &dead, 8, &len, ch);
                assert(err == noErr && len == 1 && ch[0] == '@');
            }
            CFRelease(aus);
        }

        // 8. Built-in JIS HID mapping JSON generation (works below Secure Input)
        {
            auto parsePairs = [](bool enable, bool shiftRow, bool remapMods) -> NSArray<NSDictionary *> * {
                CFStringRef jsonRef = MKJisToAnsiCopyHidMappingJson(enable, shiftRow, remapMods);
                assert(jsonRef != NULL);
                NSString *json = (__bridge_transfer NSString *)jsonRef;
                NSData *data = [json dataUsingEncoding:NSUTF8StringEncoding];
                NSError *err = nil;
                NSDictionary *obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
                assert(err == nil && [obj isKindOfClass:[NSDictionary class]]);
                NSArray *pairs = obj[@"UserKeyMapping"];
                assert([pairs isKindOfClass:[NSArray class]]);
                return pairs;
            };

            auto hasPair = [](NSArray<NSDictionary *> *pairs, uint32_t src, uint32_t dst) -> bool {
                uint64_t wantSrc = 0x700000000ULL | src;
                uint64_t wantDst = 0x700000000ULL | dst;
                for (NSDictionary *p in pairs) {
                    if ([p[@"HIDKeyboardModifierMappingSrc"] unsignedLongLongValue] == wantSrc &&
                        [p[@"HIDKeyboardModifierMappingDst"] unsignedLongLongValue] == wantDst) {
                        return true;
                    }
                }
                return false;
            };

            // Disabled -> empty mapping
            assert(parsePairs(false, false, false).count == 0);
            assert(parsePairs(false, true, true).count == 0);

            // Default enabled (shiftRow=false, remapMods=true): Kana->Space, Underscore->RShift, Yen->Grave
            NSArray<NSDictionary *> *defPairs = parsePairs(true, false, true);
            assert(defPairs.count == 3);
            assert(hasPair(defPairs, 0x90, 0x2C)); // Kana -> Space
            assert(hasPair(defPairs, 0x87, 0xE5)); // Underscore -> Right Shift
            assert(hasPair(defPairs, 0x89, 0x35)); // Yen -> Grave

            // Without modifier remap: Kana->Space, Yen->Grave only
            NSArray<NSDictionary *> *noModPairs = parsePairs(true, false, false);
            assert(noModPairs.count == 2);
            assert(hasPair(noModPairs, 0x90, 0x2C));
            assert(hasPair(noModPairs, 0x89, 0x35));
            assert(!hasPair(noModPairs, 0x87, 0xE5));

            // Shifted number row: Kana->Space, Underscore->RShift, 1..0,-,=,Yen -> Grave,1..0,-,=
            NSArray<NSDictionary *> *shiftPairs = parsePairs(true, true, true);
            assert(shiftPairs.count == 15);
            assert(hasPair(shiftPairs, 0x90, 0x2C)); // Kana -> Space
            assert(hasPair(shiftPairs, 0x87, 0xE5)); // Underscore -> Right Shift
            assert(hasPair(shiftPairs, 0x1E, 0x35)); // 1 -> Grave
            assert(hasPair(shiftPairs, 0x20, 0x1F)); // 3 -> 2 (Shift+3 -> @)
            assert(hasPair(shiftPairs, 0x89, 0x2E)); // Yen -> Equal

            assert(MKJisToAnsiIsHidNumberRowActive() == false);
        }

        std::puts("PASS: JIS-to-ANSI detection, keycode remapping, ANSI Unicode rewrite, Secure Input layout/HID, and external ANSI passthrough");
    }
    return 0;
}
