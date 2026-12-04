#import <Foundation/Foundation.h>
#import <IDevicePairingFile.h>

NS_ASSUME_NONNULL_BEGIN

NS_SWIFT_NAME(Provider)
@interface IDeviceProvider : NSObject

- (nullable instancetype)initWithPairingFile:(IDevicePairingFile *)pairingFile
                                        host:(NSString *)host
                                        port:(uint16_t)port
                                       label:(NSString *)label
                                       error:(NSError **)error;
- (instancetype)init NS_UNAVAILABLE;

- (nullable IDevicePairingFile *)pairingFileWithError:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
