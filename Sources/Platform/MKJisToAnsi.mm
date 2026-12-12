//
//  MKJisToAnsi.mm
//  mkey
//

#import "MKJisToAnsi.h"
#import <Carbon/Carbon.h>
#import <Foundation/Foundation.h>
#include <atomic>

static const int64_t kMKAnsiKeyboardType = 40;
static const uint32_t kMKAppleSiliconJisKeyboardType = 93;
static const uint64_t kMKHidKeyboardPageBase = 0x700000000ULL;

static NSString *const kMKSecureAnsiLayoutID = @"com.apple.keylayout.Australian";
static NSString *const kMKPrevInputSourcePrefKey = @"mkJisPreviousInputSourceID";
static NSString *const kMKDidEnableAnsiLayoutPrefKey = @"mkJisDidEnableAnsiLayout";

static std::atomic<bool> gHidNumberRowActive(false);

static CFDataRef MKCopyUSLayoutData(void) {
    static CFDataRef cachedLayoutData = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSDictionary *filter = @{
            (__bridge NSString *)kTISPropertyInputSourceID : @"com.apple.keylayout.US"
        };
        CFArrayRef list = TISCreateInputSourceList((__bridge CFDictionaryRef)filter, true);
        if (list != NULL) {
            if (CFArrayGetCount(list) > 0) {
                TISInputSourceRef source = (TISInputSourceRef)CFArrayGetValueAtIndex(list, 0);
                CFDataRef data = (CFDataRef)TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData);
                if (data != NULL) {
                    cachedLayoutData = (CFDataRef)CFRetain(data);
                }
            }
            CFRelease(list);
        }
    });
    return cachedLayoutData;
}

// Only the non-letter keys whose output differs between JIS (kbdType 93/42)
// and US ANSI (kbdType 40), plus Space (so Eisu/Kana -> Space delivers " ").
// Letters A-Z are identical on JIS and ANSI and must NOT have their Unicode
// string overridden, nor may Command/Control shortcuts (e.g. Cmd+Q, Cmd+C),
// because CGEventKeyboardSetUnicodeString turns an event into a text-insertion
// event that bypasses AppKit key-equivalent shortcut dispatch.
static bool MKNeedsAnsiUnicodeRewrite(CGKeyCode keycode) {
    switch (keycode) {
        // Numbers 0-9 (Shift layer differs on JIS: Shift+2/6/7/8/9/0)
        case kVK_ANSI_0: case kVK_ANSI_1: case kVK_ANSI_2: case kVK_ANSI_3:
        case kVK_ANSI_4: case kVK_ANSI_5: case kVK_ANSI_6: case kVK_ANSI_7:
        case kVK_ANSI_8: case kVK_ANSI_9:
        // Punctuation (differs on JIS) + Space (for Eisu/Kana -> Space)
        case kVK_ANSI_Grave:
        case kVK_ANSI_Minus:
        case kVK_ANSI_Equal:
        case kVK_ANSI_LeftBracket:
        case kVK_ANSI_RightBracket:
        case kVK_ANSI_Backslash:
        case kVK_ANSI_Semicolon:
        case kVK_ANSI_Quote:
        case kVK_ANSI_Comma:
        case kVK_ANSI_Period:
        case kVK_ANSI_Slash:
        case kVK_Space:
            return true;
        default:
            return false;
    }
}

static UInt32 MKCarbonModifierStateFromCGFlags(CGEventFlags flags) {
    UInt32 mods = 0;
    if (flags & kCGEventFlagMaskCommand)    mods |= (cmdKey >> 8);
    if (flags & kCGEventFlagMaskShift)      mods |= (shiftKey >> 8);
    if (flags & kCGEventFlagMaskAlphaShift) mods |= (alphaLock >> 8);
    if (flags & kCGEventFlagMaskAlternate)  mods |= (optionKey >> 8);
    if (flags & kCGEventFlagMaskControl)    mods |= (controlKey >> 8);
    return mods;
}

static void MKApplyUSAnsiUnicodeString(CGEventRef event, CGKeyCode keycode, CGEventFlags flags, bool keyDown) {
    if (!MKNeedsAnsiUnicodeRewrite(keycode)) {
        return;
    }
    if (flags & (kCGEventFlagMaskCommand | kCGEventFlagMaskControl | kCGEventFlagMaskSecondaryFn)) {
        return;
    }
    CFDataRef layoutData = MKCopyUSLayoutData();
    if (layoutData == NULL) {
        return;
    }
    const UCKeyboardLayout *layout = (const UCKeyboardLayout *)CFDataGetBytePtr(layoutData);
    if (layout == NULL) {
        return;
    }
    UInt32 deadKeyState = 0;
    UniChar chars[8] = {0};
    UniCharCount actualLength = 0;
    UInt16 action = keyDown ? kUCKeyActionDown : kUCKeyActionUp;
    UInt32 mods = MKCarbonModifierStateFromCGFlags(flags);

    OSStatus err = UCKeyTranslate(layout,
                                  (UInt16)keycode,
                                  action,
                                  mods,
                                  (UInt32)kMKAnsiKeyboardType,
                                  kUCKeyTranslateNoDeadKeysBit,
                                  &deadKeyState,
                                  8,
                                  &actualLength,
                                  chars);
    if (err == noErr && actualLength > 0) {
        CGEventKeyboardSetUnicodeString(event, actualLength, chars);
    }
}

extern "C" {

bool MKIsJisKeyboardType(int64_t keyboardType) {
    if (keyboardType <= 0 || keyboardType > INT16_MAX) {
        return false;
    }
    return KBGetLayoutType((SInt16)keyboardType) == kKeyboardJIS;
}

CGKeyCode MKMapJisKeyCodeToAnsi(CGKeyCode keycode, bool shiftNumberRow) {
    if (keycode == kVK_JIS_Kana) {
        return kVK_Space;
    }
    if (shiftNumberRow) {
        switch (keycode) {
            case kVK_ANSI_1:     return kVK_ANSI_Grave;
            case kVK_ANSI_2:     return kVK_ANSI_1;
            case kVK_ANSI_3:     return kVK_ANSI_2;
            case kVK_ANSI_4:     return kVK_ANSI_3;
            case kVK_ANSI_5:     return kVK_ANSI_4;
            case kVK_ANSI_6:     return kVK_ANSI_5;
            case kVK_ANSI_7:     return kVK_ANSI_6;
            case kVK_ANSI_8:     return kVK_ANSI_7;
            case kVK_ANSI_9:     return kVK_ANSI_8;
            case kVK_ANSI_0:     return kVK_ANSI_9;
            case kVK_ANSI_Minus: return kVK_ANSI_0;
            case kVK_ANSI_Equal: return kVK_ANSI_Minus;
            case kVK_JIS_Yen:    return kVK_ANSI_Equal;
            default: break;
        }
    } else if (keycode == kVK_JIS_Yen) {
        return kVK_ANSI_Grave;
    }
    return keycode;
}

bool MKJisToAnsiNormalizeEvent(CGEventType type, CGEventRef event, bool shiftNumberRow) {
    if (event == NULL || (type != kCGEventKeyDown && type != kCGEventKeyUp)) {
        return false;
    }
    int64_t kbdType = CGEventGetIntegerValueField(event, kCGKeyboardEventKeyboardType);
    if (!MKIsJisKeyboardType(kbdType)) {
        return false;
    }

    CGKeyCode original = (CGKeyCode)CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
    CGKeyCode mapped = MKMapJisKeyCodeToAnsi(original, shiftNumberRow);
    CGEventFlags flags = CGEventGetFlags(event);

    if (mapped != original) {
        CGEventSetIntegerValueField(event, kCGKeyboardEventKeycode, mapped);
    }
    CGEventSetIntegerValueField(event, kCGKeyboardEventKeyboardType, kMKAnsiKeyboardType);
    MKApplyUSAnsiUnicodeString(event, mapped, flags, type == kCGEventKeyDown);
    return true;
}

void MKJisToAnsiNormalizeSynthesizedEvent(CGEventRef event, CGKeyCode keycode, CGEventFlags flags, bool keyDown) {
    if (event == NULL) {
        return;
    }
    CGEventSetIntegerValueField(event, kCGKeyboardEventKeyboardType, kMKAnsiKeyboardType);
    MKApplyUSAnsiUnicodeString(event, keycode, flags, keyDown);
}

static bool MKTranslateChar(const UCKeyboardLayout *layout,
                            UInt16 keycode,
                            UInt32 mods,
                            UInt32 kbdType,
                            UniChar *outChar) {
    if (layout == NULL || outChar == NULL) {
        return false;
    }
    UInt32 deadKeyState = 0;
    UniChar chars[8] = {0};
    UniCharCount actualLength = 0;
    OSStatus err = UCKeyTranslate(layout,
                                  keycode,
                                  kUCKeyActionDown,
                                  mods,
                                  kbdType,
                                  kUCKeyTranslateNoDeadKeysBit,
                                  &deadKeyState,
                                  8,
                                  &actualLength,
                                  chars);
    if (err != noErr || actualLength != 1) {
        return false;
    }
    *outChar = chars[0];
    return true;
}

bool MKJisToAnsiInputSourceNeedsAnsiOverride(TISInputSourceRef source) {
    if (source == NULL) {
        return false;
    }
    CFBooleanRef ascii = (CFBooleanRef)TISGetInputSourceProperty(source, kTISPropertyInputSourceIsASCIICapable);
    if (ascii == NULL || !CFBooleanGetValue(ascii)) {
        return false;
    }
    CFArrayRef langs = (CFArrayRef)TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages);
    if (langs == NULL || CFArrayGetCount(langs) == 0) {
        return false;
    }
    NSString *primaryLang = (__bridge NSString *)CFArrayGetValueAtIndex(langs, 0);
    if (![primaryLang isEqualToString:@"en"]) {
        return false;
    }
    CFDataRef data = (CFDataRef)TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData);
    if (data == NULL) {
        return false;
    }
    const UCKeyboardLayout *layout = (const UCKeyboardLayout *)CFDataGetBytePtr(data);
    UInt32 shiftMod = (shiftKey >> 8);
    UniChar ansiChar = 0;
    UniChar jisChar = 0;
    if (!MKTranslateChar(layout, kVK_ANSI_2, shiftMod, (UInt32)kMKAnsiKeyboardType, &ansiChar)) {
        return false;
    }
    if (!MKTranslateChar(layout, kVK_ANSI_2, shiftMod, kMKAppleSiliconJisKeyboardType, &jisChar)) {
        return false;
    }
    // Only override US-ANSI layouts whose JIS mapping diverges (e.g. Shift+2 -> '"' instead of '@').
    return ansiChar == '@' && jisChar != '@';
}

static TISInputSourceRef MKCopyInputSourceByID(NSString *sourceID) {
    if (sourceID == nil || sourceID.length == 0) {
        return NULL;
    }
    NSDictionary *filter = @{
        (__bridge NSString *)kTISPropertyInputSourceID : sourceID
    };
    CFArrayRef list = TISCreateInputSourceList((__bridge CFDictionaryRef)filter, true);
    if (list == NULL) {
        return NULL;
    }
    TISInputSourceRef result = NULL;
    if (CFArrayGetCount(list) > 0) {
        result = (TISInputSourceRef)CFRetain(CFArrayGetValueAtIndex(list, 0));
    }
    CFRelease(list);
    return result;
}

static void MKApplyAnsiInputSourceOnMainThread(bool enable) {
    static bool hasAppliedAnsiLayout = false;
    NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];

    if (enable) {
        TISInputSourceRef current = TISCopyCurrentKeyboardInputSource();
        if (current == NULL) {
            return;
        }
        NSString *currentID = (__bridge NSString *)TISGetInputSourceProperty(current, kTISPropertyInputSourceID);
        if ([currentID isEqualToString:kMKSecureAnsiLayoutID]) {
            if ([prefs stringForKey:kMKPrevInputSourcePrefKey] != nil) {
                hasAppliedAnsiLayout = true;
            }
            CFRelease(current);
            return;
        }
        bool needsOverride = MKJisToAnsiInputSourceNeedsAnsiOverride(current);
        CFRelease(current);
        if (!needsOverride || currentID == nil) {
            return;
        }

        TISInputSourceRef target = MKCopyInputSourceByID(kMKSecureAnsiLayoutID);
        if (target == NULL) {
            return;
        }
        CFBooleanRef enabledRef = (CFBooleanRef)TISGetInputSourceProperty(target, kTISPropertyInputSourceIsEnabled);
        bool wasAlreadyEnabled = (enabledRef != NULL && CFBooleanGetValue(enabledRef));
        if (!wasAlreadyEnabled) {
            OSStatus enableErr = TISEnableInputSource(target);
            if (enableErr != noErr) {
                NSLog(@"mkey: failed to enable %@ (%d)", kMKSecureAnsiLayoutID, (int)enableErr);
                CFRelease(target);
                return;
            }
            [prefs setBool:YES forKey:kMKDidEnableAnsiLayoutPrefKey];
        }
        if ([prefs stringForKey:kMKPrevInputSourcePrefKey] == nil) {
            [prefs setObject:currentID forKey:kMKPrevInputSourcePrefKey];
        }
        OSStatus selectErr = TISSelectInputSource(target);
        if (selectErr == noErr) {
            hasAppliedAnsiLayout = true;
        } else {
            NSLog(@"mkey: failed to select %@ (%d)", kMKSecureAnsiLayoutID, (int)selectErr);
        }
        CFRelease(target);
        return;
    }

    NSString *savedPrevID = [prefs stringForKey:kMKPrevInputSourcePrefKey];
    bool didEnableTarget = [prefs boolForKey:kMKDidEnableAnsiLayoutPrefKey];
    if (!hasAppliedAnsiLayout && savedPrevID == nil && !didEnableTarget) {
        return;
    }

    TISInputSourceRef current = TISCopyCurrentKeyboardInputSource();
    NSString *currentID = current != NULL
        ? (__bridge NSString *)TISGetInputSourceProperty(current, kTISPropertyInputSourceID)
        : nil;
    bool onManagedLayout = [currentID isEqualToString:kMKSecureAnsiLayoutID];
    if (current != NULL) {
        CFRelease(current);
    }

    if (onManagedLayout && savedPrevID != nil) {
        TISInputSourceRef prev = MKCopyInputSourceByID(savedPrevID);
        if (prev != NULL) {
            TISEnableInputSource(prev);
            TISSelectInputSource(prev);
            CFRelease(prev);
        }
    }
    if (didEnableTarget) {
        TISInputSourceRef target = MKCopyInputSourceByID(kMKSecureAnsiLayoutID);
        if (target != NULL) {
            TISDisableInputSource(target);
            CFRelease(target);
        }
    }
    hasAppliedAnsiLayout = false;
    [prefs removeObjectForKey:kMKPrevInputSourcePrefKey];
    [prefs removeObjectForKey:kMKDidEnableAnsiLayoutPrefKey];
}

static void MKAppendHidPair(NSMutableArray<NSString *> *pairs, uint32_t srcUsage, uint32_t dstUsage) {
    unsigned long long src = kMKHidKeyboardPageBase | (uint64_t)srcUsage;
    unsigned long long dst = kMKHidKeyboardPageBase | (uint64_t)dstUsage;
    [pairs addObject:[NSString stringWithFormat:
                      @"{\"HIDKeyboardModifierMappingSrc\":%llu,\"HIDKeyboardModifierMappingDst\":%llu}",
                      src, dst]];
}

CFStringRef MKJisToAnsiCopyHidMappingJson(bool enable, bool shiftNumberRow, bool remapModifiers) {
    if (!enable) {
        return (__bridge_retained CFStringRef)@"{\"UserKeyMapping\":[]}";
    }

    NSMutableArray<NSString *> *pairs = [NSMutableArray arrayWithCapacity:16];
    // JIS Kana (0x90) -> Space (0x2C) so Kana behaves like Space even in Secure Input.
    MKAppendHidPair(pairs, 0x90, 0x2C);

    if (remapModifiers) {
        // JIS Underscore (0x87) -> Right Shift (0xE5).
        MKAppendHidPair(pairs, 0x87, 0xE5);
    }

    if (shiftNumberRow) {
        // Shift top number row right by 1 key at HID level so Secure Input stays shifted too:
        // 1..0, -, =, Yen -> Grave, 1..0, -, =.
        MKAppendHidPair(pairs, 0x1E, 0x35); // 1 -> Grave
        MKAppendHidPair(pairs, 0x1F, 0x1E); // 2 -> 1
        MKAppendHidPair(pairs, 0x20, 0x1F); // 3 -> 2
        MKAppendHidPair(pairs, 0x21, 0x20); // 4 -> 3
        MKAppendHidPair(pairs, 0x22, 0x21); // 5 -> 4
        MKAppendHidPair(pairs, 0x23, 0x22); // 6 -> 5
        MKAppendHidPair(pairs, 0x24, 0x23); // 7 -> 6
        MKAppendHidPair(pairs, 0x25, 0x24); // 8 -> 7
        MKAppendHidPair(pairs, 0x26, 0x25); // 9 -> 8
        MKAppendHidPair(pairs, 0x27, 0x26); // 0 -> 9
        MKAppendHidPair(pairs, 0x2D, 0x27); // Minus -> 0
        MKAppendHidPair(pairs, 0x2E, 0x2D); // Equal -> Minus
        MKAppendHidPair(pairs, 0x89, 0x2E); // JIS Yen -> Equal
    } else {
        // JIS Yen (0x89) -> Grave (0x35).
        MKAppendHidPair(pairs, 0x89, 0x35);
    }

    NSString *json = [NSString stringWithFormat:@"{\"UserKeyMapping\":[%@]}",
                      [pairs componentsJoinedByString:@","]];
    return (__bridge_retained CFStringRef)json;
}

bool MKJisToAnsiIsHidNumberRowActive(void) {
    return gHidNumberRowActive.load(std::memory_order_relaxed);
}

static bool MKRunHidutilMapping(NSString *mappingJson) {
    static NSString *const kBuiltInJisMatch =
        @"{\"Built-In\":1,\"CountryCode\":15,\"PrimaryUsagePage\":1,\"PrimaryUsage\":6}";

    @try {
        NSTask *task = [[NSTask alloc] init];
        task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/hidutil"];
        task.arguments = @[
            @"property",
            @"--matching", kBuiltInJisMatch,
            @"--set", mappingJson
        ];
        task.standardOutput = [NSPipe pipe];
        task.standardError = [NSPipe pipe];
        NSError *error = nil;
        if ([task launchAndReturnError:&error]) {
            [task waitUntilExit];
            return task.terminationStatus == 0;
        } else if (error != nil) {
            NSLog(@"mkey: hidutil launch failed: %@", error);
        }
    } @catch (NSException *ex) {
        NSLog(@"mkey: hidutil exception: %@", ex);
    }
    return false;
}

void MKJisToAnsiSyncSystemState(bool enable, bool shiftNumberRow, bool remapModifiers, bool synchronous) {
    if ([NSThread isMainThread]) {
        MKApplyAnsiInputSourceOnMainThread(enable);
    } else if (synchronous) {
        dispatch_sync(dispatch_get_main_queue(), ^{
            MKApplyAnsiInputSourceOnMainThread(enable);
        });
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            MKApplyAnsiInputSourceOnMainThread(enable);
        });
    }

    static dispatch_queue_t hidQueue = nil;
    static dispatch_once_t onceToken;
    static bool hasAppliedHidMapping = false;
    dispatch_once(&onceToken, ^{
        hidQueue = dispatch_queue_create("vn.mkey.jis-hid-sync", DISPATCH_QUEUE_SERIAL);
    });

    dispatch_block_t work = ^{
        // Avoid clobbering any unrelated external hidutil mapping if we never applied one.
        if (!enable && !hasAppliedHidMapping) {
            gHidNumberRowActive.store(false, std::memory_order_relaxed);
            return;
        }
        CFStringRef jsonRef = MKJisToAnsiCopyHidMappingJson(enable, shiftNumberRow, remapModifiers);
        NSString *json = (__bridge_transfer NSString *)jsonRef;
        bool ok = MKRunHidutilMapping(json);
        if (ok) {
            hasAppliedHidMapping = enable;
            gHidNumberRowActive.store(enable && shiftNumberRow, std::memory_order_relaxed);
        } else if (!enable) {
            gHidNumberRowActive.store(false, std::memory_order_relaxed);
        }
    };

    if (synchronous) {
        dispatch_sync(hidQueue, work);
    } else {
        dispatch_async(hidQueue, work);
    }
}

} // extern "C"
