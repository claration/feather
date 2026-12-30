#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

NS_SWIFT_NAME(PairingFile)
@interface IDevicePairingFile : NSObject

- (nullable instancetype)initWithPath:(NSString *)path error:(NSError **)error;
- (nullable instancetype)initWithData:(NSData *)data error:(NSError **)error;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly, getter=isValid) BOOL valid;

- (nullable NSData *)serializedDataWithError:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
