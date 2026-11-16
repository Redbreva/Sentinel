#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <CoreHaptics/CoreHaptics.h>
#import <AVFAudio/AVFAudio.h>
#import <GameController/GameController.h>
#include <string.h>

void bbc_lock_macos_window_aspect(void *ns_view_ptr, double w, double h, double min_w, double min_h) {
    if (!ns_view_ptr) {
        return;
    }
    @autoreleasepool {
        NSView *view = (__bridge NSView *)ns_view_ptr;
        NSWindow *win = view.window;
        if (win) {
            [win setContentMinSize:NSMakeSize(min_w, min_h)];
            [win setContentAspectRatio:NSMakeSize(w, h)];
        }
    }
}

#define MAX_SOUNDS 64
#define POOL_SIZE 3

static NSMutableArray<AVAudioPlayer *> *g_sound_pools[MAX_SOUNDS];
static int g_pool_cursor[MAX_SOUNDS];

void bbc_audio_register(int sound_id, const unsigned char *wav_data, int wav_len, int looping) {
    if (sound_id < 0 || sound_id >= MAX_SOUNDS || !wav_data || wav_len <= 0) {
        return;
    }
    @autoreleasepool {
        NSData *data = [NSData dataWithBytes:wav_data length:(NSUInteger)wav_len];
        int count = looping ? 1 : POOL_SIZE;
        NSMutableArray<AVAudioPlayer *> *pool = [NSMutableArray arrayWithCapacity:(NSUInteger)count];
        for (int i = 0; i < count; i++) {
            NSError *err = nil;
            AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithData:data error:&err];
            if (player && !err) {
                player.numberOfLoops = looping ? -1 : 0;
                player.volume = 0.55f;
                [player prepareToPlay];
                [pool addObject:player];
            }
        }
        g_sound_pools[sound_id] = pool;
        g_pool_cursor[sound_id] = 0;
    }
}

void bbc_audio_play(int sound_id, float volume) {
    if (sound_id < 0 || sound_id >= MAX_SOUNDS) {
        return;
    }
    @autoreleasepool {
        NSMutableArray<AVAudioPlayer *> *pool = g_sound_pools[sound_id];
        if (!pool || pool.count == 0) {
            return;
        }
        int idx = g_pool_cursor[sound_id] % (int)pool.count;
        g_pool_cursor[sound_id] = (idx + 1) % (int)pool.count;
        AVAudioPlayer *player = pool[(NSUInteger)idx];
        if (player.isPlaying) {
            [player stop];
        }
        player.volume = volume;
        player.currentTime = 0.0;
        [player play];
    }
}

void bbc_audio_set_volume(int sound_id, float volume) {
    if (sound_id < 0 || sound_id >= MAX_SOUNDS) {
        return;
    }
    for (AVAudioPlayer *player in g_sound_pools[sound_id]) {
        player.volume = volume;
    }
}

int bbc_audio_is_playing(int sound_id) {
    if (sound_id < 0 || sound_id >= MAX_SOUNDS) {
        return 0;
    }
    for (AVAudioPlayer *player in g_sound_pools[sound_id]) {
        if (player.isPlaying) {
            return 1;
        }
    }
    return 0;
}

void bbc_audio_stop(int sound_id) {
    if (sound_id < 0 || sound_id >= MAX_SOUNDS) {
        return;
    }
    for (AVAudioPlayer *player in g_sound_pools[sound_id]) {
        if (player.isPlaying) {
            [player stop];
        }
        player.currentTime = 0.0;
    }
}

typedef struct {
    int connected;
    char name[64];
    float lx;
    float ly;
    float rx;
    float ry;
    float l2;
    float r2;
    unsigned int buttons;
} BbcGamepadRaw;

static GCController *bbc_current_controller(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        if (@available(macOS 11.3, *)) {
            GCController.shouldMonitorBackgroundEvents = YES;
        }
        [GCController startWirelessControllerDiscoveryWithCompletionHandler:nil];
    });

    if (@available(macOS 11.0, *)) {
        if (GCController.current && GCController.current.extendedGamepad) {
            return GCController.current;
        }
    }
    for (GCController *c in [GCController controllers]) {
        if (c.extendedGamepad) {
            return c;
        }
    }
    return nil;
}

void bbc_poll_gamepad(BbcGamepadRaw *out_state) {
    if (!out_state) {
        return;
    }
    memset(out_state, 0, sizeof(BbcGamepadRaw));

    @autoreleasepool {
        GCController *ctrl = bbc_current_controller();
        if (!ctrl || !ctrl.extendedGamepad) {
            return;
        }
        GCExtendedGamepad *gp = ctrl.extendedGamepad;

        out_state->connected = 1;
        NSString *vname = ctrl.vendorName ?: @"";
        NSString *cat = ctrl.productCategory ?: @"";
        NSString *displayName = vname;
        if (displayName.length == 0) {
            displayName = cat.length > 0 ? cat : @"Gamepad";
        } else if ([cat rangeOfString:@"Xbox" options:NSCaseInsensitiveSearch].location != NSNotFound &&
                   [displayName rangeOfString:@"Xbox" options:NSCaseInsensitiveSearch].location == NSNotFound) {
            displayName = [NSString stringWithFormat:@"%@ (%@)", displayName, cat];
        }
        const char *utf8 = [displayName UTF8String];
        if (utf8) {
            strncpy(out_state->name, utf8, sizeof(out_state->name) - 1);
            out_state->name[sizeof(out_state->name) - 1] = '\0';
        }

        // In Apple's GCExtendedGamepad, thumbstick yAxis is +1 UP, -1 DOWN.
        // We negate yAxis here so ly matches SDL2/Pygame (-1 UP, +1 DOWN).
        out_state->lx = gp.leftThumbstick.xAxis.value;
        out_state->ly = -gp.leftThumbstick.yAxis.value;
        out_state->rx = gp.rightThumbstick.xAxis.value;
        out_state->ry = -gp.rightThumbstick.yAxis.value;
        out_state->l2 = gp.leftTrigger.value;
        out_state->r2 = gp.rightTrigger.value;

        unsigned int mask = 0;
        if (gp.buttonA.isPressed) mask |= (1u << 0);  // 0: Xbox A / PS5 Cross (X)
        if (gp.buttonB.isPressed) mask |= (1u << 1);  // 1: Xbox B / PS5 Circle (O)
        if (gp.buttonX.isPressed) mask |= (1u << 2);  // 2: Xbox X / PS5 Square
        if (gp.buttonY.isPressed) mask |= (1u << 3);  // 3: Xbox Y / PS5 Triangle
        if (gp.buttonOptions && gp.buttonOptions.isPressed) mask |= (1u << 4); // 4: Xbox View / PS5 Create
        if (gp.buttonHome && gp.buttonHome.isPressed) mask |= (1u << 5);       // 5: Xbox Guide / PS5 PS
        if (gp.buttonMenu.isPressed) mask |= (1u << 6);                        // 6: Xbox Menu / PS5 Options
        if (gp.leftThumbstickButton && gp.leftThumbstickButton.isPressed) mask |= (1u << 7);  // 7: LS / L3
        if (gp.rightThumbstickButton && gp.rightThumbstickButton.isPressed) mask |= (1u << 8); // 8: RS / R3
        if (gp.leftShoulder.isPressed) mask |= (1u << 9);   // 9: LB / L1
        if (gp.rightShoulder.isPressed) mask |= (1u << 10); // 10: RB / R1
        if (gp.dpad.up.isPressed) mask |= (1u << 11);       // 11: D-Pad Up
        if (gp.dpad.down.isPressed) mask |= (1u << 12);     // 12: D-Pad Down
        if (gp.dpad.left.isPressed) mask |= (1u << 13);     // 13: D-Pad Left
        if (gp.dpad.right.isPressed) mask |= (1u << 14);    // 14: D-Pad Right
        if (@available(macOS 11.0, *)) {
            GCControllerButtonInput *shareBtn = ctrl.physicalInputProfile.buttons[@"Button Share"];
            GCControllerButtonInput *touchpadBtn = ctrl.physicalInputProfile.buttons[@"Touchpad Button"];
            if ((shareBtn && shareBtn.isPressed) || (touchpadBtn && touchpadBtn.isPressed)) {
                mask |= (1u << 15); // 15: Share / Touchpad Click
            }
        }

        out_state->buttons = mask;
    }
}

static CHHapticEngine *g_haptic_engine API_AVAILABLE(macos(11.0)) = nil;
static __weak GCController *g_haptic_controller = nil;

void bbc_rumble(float low_freq, float high_freq, int duration_ms) {
    if (@available(macOS 11.0, *)) {
        @autoreleasepool {
            GCController *ctrl = bbc_current_controller();
            if (!ctrl || !ctrl.haptics) {
                return;
            }
            if (g_haptic_engine == nil || g_haptic_controller != ctrl) {
                g_haptic_engine = [ctrl.haptics createEngineWithLocality:GCHapticsLocalityDefault];
                g_haptic_controller = ctrl;
                if (g_haptic_engine == nil) {
                    return;
                }
                g_haptic_engine.stoppedHandler = ^(__unused CHHapticEngineStoppedReason reason) {
                    g_haptic_engine = nil;
                };
                NSError *startErr = nil;
                if (![g_haptic_engine startAndReturnError:&startErr]) {
                    g_haptic_engine = nil;
                    return;
                }
            }

            float lo = MAX(0.0f, MIN(1.0f, low_freq));
            float hi = MAX(0.0f, MIN(1.0f, high_freq));
            float intensity = MAX(lo, hi);
            float sharpness = (lo + hi) > 0.001f ? hi / (lo + hi) : 0.5f;
            NSTimeInterval duration = MAX(0.01, duration_ms / 1000.0);

            CHHapticEventParameter *pI = [[CHHapticEventParameter alloc]
                initWithParameterID:CHHapticEventParameterIDHapticIntensity value:intensity];
            CHHapticEventParameter *pS = [[CHHapticEventParameter alloc]
                initWithParameterID:CHHapticEventParameterIDHapticSharpness value:sharpness];
            CHHapticEvent *ev = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticContinuous
                                                             parameters:@[pI, pS]
                                                           relativeTime:0
                                                               duration:duration];
            NSError *err = nil;
            CHHapticPattern *pattern = [[CHHapticPattern alloc] initWithEvents:@[ev] parameters:@[] error:&err];
            if (!pattern || err) {
                return;
            }
            id<CHHapticPatternPlayer> player = [g_haptic_engine createPlayerWithPattern:pattern error:&err];
            if (!player || err) {
                g_haptic_engine = nil;
                return;
            }
            [player startAtTime:CHHapticTimeImmediate error:nil];
        }
    }
}
