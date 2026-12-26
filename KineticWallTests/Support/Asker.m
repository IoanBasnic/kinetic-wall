#import "Asker.h"

@class WallpaperIDXPC, WallpaperCreationRequestXPC, WallpaperRemoteContextXPC, WallpaperContentTypeSetXPC,
    WallpaperSettingsViewModelsXPC, WallpaperSnapshotXPC, WallpaperChoiceIDXPC, WallpaperExtensionChoiceRequestXPC,
    AuditTokenXPC, WallpaperChoiceRequestAdditionResultXPC, WallpaperDebugRequestXPC, WallpaperDebugResponseXPC;

@protocol PrivateQuestions
- (void)acquireWithId:(WallpaperIDXPC *)place request:(WallpaperCreationRequestXPC *)request reply:(void (^)(WallpaperRemoteContextXPC *, NSError *))reply;
- (void)snapshotWithId:(WallpaperIDXPC *)place reply:(void (^)(WallpaperSnapshotXPC *, NSError *))reply;
- (void)provideSettingsViewModelsWithContentTypes:(WallpaperContentTypeSetXPC *)types reply:(void (^)(WallpaperSettingsViewModelsXPC *, NSError *))reply;
- (void)addChoiceRequestWithChoiceRequest:(WallpaperExtensionChoiceRequestXPC *)request onBehalfOfProcess:(AuditTokenXPC *)process reply:(void (^)(WallpaperChoiceRequestAdditionResultXPC *, NSError *))reply;
- (void)migrateSelectedChoiceFor:(WallpaperChoiceIDXPC *)choice reply:(void (^)(WallpaperChoiceIDXPC *, NSError *))reply;
- (void)handleDebugRequestFor:(WallpaperDebugRequestXPC *)request reply:(void (^)(WallpaperDebugResponseXPC *, NSError *))reply;
@end

void askForSurface(id agent, id place, id request, AskerAnswer answer) {
    [(id<PrivateQuestions>)agent acquireWithId:place request:request reply:^(WallpaperRemoteContextXPC *result, NSError *error) { answer((id)result, error); }];
}

void askForStillPicture(id agent, id place, AskerAnswer answer) {
    [(id<PrivateQuestions>)agent snapshotWithId:place reply:^(WallpaperSnapshotXPC *result, NSError *error) { answer((id)result, error); }];
}

void askForSettings(id agent, AskerAnswer answer) {
    [(id<PrivateQuestions>)agent provideSettingsViewModelsWithContentTypes:nil reply:^(WallpaperSettingsViewModelsXPC *result, NSError *error) { answer((id)result, error); }];
}

void askToAddChoice(id agent, AskerAnswer answer) {
    [(id<PrivateQuestions>)agent addChoiceRequestWithChoiceRequest:nil onBehalfOfProcess:nil reply:^(WallpaperChoiceRequestAdditionResultXPC *result, NSError *error) { answer((id)result, error); }];
}

void askToMigrateChoice(id agent, AskerAnswer answer) {
    [(id<PrivateQuestions>)agent migrateSelectedChoiceFor:nil reply:^(WallpaperChoiceIDXPC *result, NSError *error) { answer((id)result, error); }];
}

void askForDebug(id agent, AskerAnswer answer) {
    [(id<PrivateQuestions>)agent handleDebugRequestFor:nil reply:^(WallpaperDebugResponseXPC *result, NSError *error) { answer((id)result, error); }];
}
