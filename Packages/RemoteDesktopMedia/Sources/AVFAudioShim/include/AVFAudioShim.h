// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

#import <AVFAudio/AVFAudio.h>

NS_ASSUME_NONNULL_BEGIN

/// `-[AVAudioPlayerNode play]`, returning false where that raises an exception, which Swift cannot
/// catch. For systems before iOS 27, which have no `playAndReturnError:`.
BOOL marionette_player_node_play(AVAudioPlayerNode *node);

NS_ASSUME_NONNULL_END
