#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Asks the questions whose answers contain one of Apple's private types.
///
/// macOS compares the types on both sides of a connection. Swift can't name a type that it doesn't know, while
/// Objective-C only needs to be told that it exists.
typedef void (^AskerAnswer)(id _Nullable, NSError *_Nullable);

void askForSurface(id agent, id _Nullable place, id _Nullable request, NS_SWIFT_SENDABLE AskerAnswer answer);
void askForStillPicture(id agent, id _Nullable place, NS_SWIFT_SENDABLE AskerAnswer answer);
void askForSettings(id agent, NS_SWIFT_SENDABLE AskerAnswer answer);
void askToAddChoice(id agent, NS_SWIFT_SENDABLE AskerAnswer answer);
void askToMigrateChoice(id agent, NS_SWIFT_SENDABLE AskerAnswer answer);
void askForDebug(id agent, NS_SWIFT_SENDABLE AskerAnswer answer);

NS_ASSUME_NONNULL_END
