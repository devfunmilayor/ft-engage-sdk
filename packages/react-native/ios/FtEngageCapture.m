#import <React/RCTBridgeModule.h>

@interface RCT_EXTERN_MODULE(FtEngageCapture, NSObject)

RCT_EXTERN_METHOD(capture:(NSString *)level
                  width:(nonnull NSNumber *)width
                  budgetMs:(nonnull NSNumber *)budgetMs
                  resolver:(RCTPromiseResolveBlock)resolve
                  rejecter:(RCTPromiseRejectBlock)reject)

@end
