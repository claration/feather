#import <Foundation/Foundation.h>
#import <IDeviceProvider.h>

NS_ASSUME_NONNULL_BEGIN

NS_SWIFT_NAME(InstallationProxy)
@interface IDeviceInstallationProxy : NSObject

- (nullable instancetype)initWithProvider:(IDeviceProvider *)provider error:(NSError **)error;
- (instancetype)init NS_UNAVAILABLE;

- (nullable NSArray<NSDictionary<NSString *, id> *> *)appsOfType:(nullable NSString *)applicationType
                                                bundleIdentifiers:(nullable NSArray<NSString *> *)bundleIdentifiers
                                                            error:(NSError **)error;

- (BOOL)installPackageAtPath:(NSString *)packagePath error:(NSError **)error;
- (BOOL)uninstallBundleIdentifier:(NSString *)bundleIdentifier error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
