// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

#import "AVFAudioShim.h"

BOOL marionette_player_node_play(AVAudioPlayerNode *node) {
    @try {
        [node play];
        return YES;
    } @catch (NSException *exception) {
        return NO;
    }
}
