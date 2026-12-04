#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

NS_SWIFT_NAME(RpPairingFile)
@interface IDeviceRpPairingFile : NSObject

+ (nullable instancetype)generateWithHostname:(NSString *)hostname error:(NSError **)error;

- (nullable instancetype)initWithPath:(NSString *)path error:(NSError **)error;
- (nullable instancetype)initWithData:(NSData *)data error:(NSError **)error;
- (instancetype)init NS_UNAVAILABLE;

- (nullable NSData *)serializedDataWithError:(NSError **)error;
- (BOOL)writeToPath:(NSString *)path error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
