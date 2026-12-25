#import "IDeviceInternal.h"

@interface IDeviceInstallationProxy : NSObject
@end

@implementation IDeviceInstallationProxy {
    InstallationProxyClientHandle *_client;
    IDeviceProvider *_provider;
}

- (instancetype)initWithProvider:(IDeviceProvider *)provider error:(NSError **)error {
    InstallationProxyClientHandle *client = NULL;
    if (!IDeviceCheck(installation_proxy_connect(provider.handle, &client), error)) {
        return nil;
    }
    self = [super init];
    if (self) {
        _client = client;
        _provider = provider;
    } else {
        installation_proxy_client_free(client);
    }
    return self;
}

- (NSArray<NSDictionary<NSString *, id> *> *)appsOfType:(NSString *)applicationType
                                       bundleIdentifiers:(NSArray<NSString *> *)bundleIdentifiers
                                                   error:(NSError **)error {
    NSUInteger idCount = bundleIdentifiers.count;
    const char **ids = NULL;
    if (idCount > 0) {
        ids = calloc(idCount, sizeof(const char *));
        for (NSUInteger i = 0; i < idCount; i++) {
            ids[i] = bundleIdentifiers[i].UTF8String;
        }
    }

    void *raw = NULL;
    size_t count = 0;
    IdeviceFfiError *err = installation_proxy_get_apps(_client,
                                                       applicationType.UTF8String,
                                                       (const char *const *)ids,
                                                       idCount,
                                                       &raw,
                                                       &count);
    free(ids);
    if (!IDeviceCheck(err, error)) {
        return nil;
    }

    plist_t *plists = (plist_t *)raw;
    NSMutableArray *apps = [NSMutableArray arrayWithCapacity:count];
    for (size_t i = 0; i < count; i++) {
        id object = IDevicePlistToObject(plists[i], error);
        if (![object isKindOfClass:[NSDictionary class]]) {
            idevice_plist_array_free(plists, count);
            if (error && *error == nil) {
                *error = [NSError errorWithDomain:IDeviceErrorDomain
                                             code:-2
                                         userInfo:@{NSLocalizedDescriptionKey: @"Unexpected app entry type"}];
            }
            return nil;
        }
        [apps addObject:object];
    }
    idevice_plist_array_free(plists, count);
    return apps;
}

- (BOOL)installPackageAtPath:(NSString *)packagePath error:(NSError **)error {
    return IDeviceCheck(installation_proxy_install(_client, packagePath.UTF8String, NULL), error);
}

- (BOOL)uninstallBundleIdentifier:(NSString *)bundleIdentifier error:(NSError **)error {
    return IDeviceCheck(installation_proxy_uninstall(_client, bundleIdentifier.UTF8String, NULL), error);
}

- (void)dealloc {
    if (_client) {
        installation_proxy_client_free(_client);
    }
}

@end
