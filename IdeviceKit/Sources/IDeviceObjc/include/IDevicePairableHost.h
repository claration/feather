#import <Foundation/Foundation.h>
#import <IDeviceRpPairingFile.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^IDevicePinHandler)(NSString *pin) NS_SWIFT_NAME(PinHandler);

NS_SWIFT_NAME(PeerDeviceInfo)
@interface IDevicePeerDeviceInfo : NSObject
@property (nonatomic, readonly, copy) NSString *accountID;
@property (nonatomic, readonly, copy) NSString *model;
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly, copy) NSString *udid;
@property (nonatomic, readonly, copy) NSData *altIRK;
@end

NS_SWIFT_NAME(PairableHostResult)
@interface IDevicePairableHostResult : NSObject
@property (nonatomic, readonly) IDeviceRpPairingFile *pairingFile;
@property (nonatomic, readonly, copy) NSData *hostAltIRK;
@property (nonatomic, readonly, nullable) IDevicePeerDeviceInfo *peerDevice;
@end

NS_SWIFT_NAME(PairableHostCancelToken)
@interface IDevicePairableHostCancelToken : NSObject
- (nullable instancetype)init;
- (void)signal;
@end

NS_SWIFT_NAME(PairableHost)
@interface IDevicePairableHost : NSObject

+ (nullable IDevicePairableHostResult *)acceptPairingWithName:(NSString *)name
                                                        model:(nullable NSString *)model
                                                         port:(uint16_t)port
                                       allowsPinlessPairing:(BOOL)allowsPinlessPairing
                                                  cancelToken:(nullable IDevicePairableHostCancelToken *)cancelToken
                                                   pinHandler:(nullable IDevicePinHandler)pinHandler
                                                        error:(NSError **)error;

+ (nullable instancetype)prepareWithName:(NSString *)name
                                   model:(nullable NSString *)model
                    allowsPinlessPairing:(BOOL)allowsPinlessPairing
                                   error:(NSError **)error;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly, copy) NSString *serviceID;
@property (nonatomic, readonly, copy) NSData *txtRecordData;
@property (nonatomic, readonly, copy) NSData *hostAltIRK;

- (nullable IDevicePairableHostResult *)acceptFileDescriptor:(int32_t)fd
                                                  pinHandler:(nullable IDevicePinHandler)pinHandler
                                                       error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
