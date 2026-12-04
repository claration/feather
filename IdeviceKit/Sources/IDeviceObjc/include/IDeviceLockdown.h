#import <Foundation/Foundation.h>
#import <IDeviceProvider.h>

NS_ASSUME_NONNULL_BEGIN

NS_SWIFT_NAME(Lockdown)
@interface IDeviceLockdown : NSObject

- (nullable instancetype)initWithProvider:(IDeviceProvider *)provider error:(NSError **)error;
- (instancetype)init NS_UNAVAILABLE;

- (BOOL)startSessionWithError:(NSError **)error;

- (nullable id)valueForKey:(nullable NSString *)key
                    domain:(nullable NSString *)domain
                     error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
