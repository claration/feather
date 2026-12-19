#import <Foundation/Foundation.h>
#import <idevice.h>
#import <IDeviceError.h>
#import <IDevicePairingFile.h>
#import <IDeviceRpPairingFile.h>
#import <IDevicePairableHost.h>
#import <IDeviceProvider.h>

NS_ASSUME_NONNULL_BEGIN

BOOL IDeviceCheck(IdeviceFfiError *_Nullable err, NSError *_Nullable *_Nullable outError);

id _Nullable IDevicePlistToObject(plist_t plist, NSError *_Nullable *_Nullable outError);

@interface IDevicePairingFile ()
- (instancetype)initWithHandle:(IdevicePairingFile *)handle NS_DESIGNATED_INITIALIZER;
@property (nonatomic, readonly, nullable) IdevicePairingFile *handle;
- (void)markConsumed;
@end

@interface IDeviceRpPairingFile ()
- (instancetype)initWithHandle:(RpPairingFileHandle *)handle NS_DESIGNATED_INITIALIZER;
@end

@interface IDevicePeerDeviceInfo ()
- (nullable instancetype)initByConsumingPeer:(nullable RpPairingPeerDeviceC *)peer;
@end

@interface IDevicePairableHostResult ()
- (instancetype)initWithPairingFile:(IDeviceRpPairingFile *)file
                         hostAltIRK:(NSData *)hostAltIRK
                         peerDevice:(nullable IDevicePeerDeviceInfo *)peer;
@end

@interface IDevicePairableHostCancelToken ()
@property (nonatomic, readonly) PairableHostCancel *handle;
@end

@interface IDeviceProvider ()
@property (nonatomic, readonly) IdeviceProviderHandle *handle;
@end

NS_ASSUME_NONNULL_END
