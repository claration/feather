#import <Foundation/Foundation.h>
#import <IDeviceProvider.h>

NS_ASSUME_NONNULL_BEGIN

NS_SWIFT_NAME(AFC)
@interface IDeviceAFC : NSObject

- (nullable instancetype)initWithProvider:(IDeviceProvider *)provider error:(NSError **)error;
- (instancetype)init NS_UNAVAILABLE;

- (nullable NSArray<NSString *> *)contentsOfDirectoryAtPath:(NSString *)path error:(NSError **)error;
- (BOOL)createDirectoryAtPath:(NSString *)path error:(NSError **)error;
- (BOOL)removeItemAtPath:(NSString *)path error:(NSError **)error;
- (nullable NSData *)readFileAtPath:(NSString *)path error:(NSError **)error;
- (BOOL)writeData:(NSData *)data toPath:(NSString *)path error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
