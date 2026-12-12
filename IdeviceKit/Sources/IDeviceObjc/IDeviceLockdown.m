#import "IDeviceInternal.h"

@interface IDeviceLockdown : NSObject
@end

@implementation IDeviceLockdown {
    LockdowndClientHandle *_client;
    IDeviceProvider *_provider;
}

- (instancetype)initWithProvider:(IDeviceProvider *)provider error:(NSError **)error {
    LockdowndClientHandle *client = NULL;
    if (!IDeviceCheck(lockdownd_connect(provider.handle, &client), error)) {
        return nil;
    }
    self = [super init];
    if (self) {
        _client = client;
        _provider = provider;
    } else {
        lockdownd_client_free(client);
    }
    return self;
}

- (BOOL)startSessionWithError:(NSError **)error {
    IDevicePairingFile *pairing = [_provider pairingFileWithError:error];
    if (pairing == nil) {
        return NO;
    }
    return IDeviceCheck(lockdownd_start_session(_client, pairing.handle), error);
}

- (id)valueForKey:(NSString *)key domain:(NSString *)domain error:(NSError **)error {
    plist_t out = NULL;
    if (!IDeviceCheck(lockdownd_get_value(_client, key.UTF8String, domain.UTF8String, &out), error)) {
        return nil;
    }
    id object = IDevicePlistToObject(out, error);
    plist_free(out);
    return object;
}

- (void)dealloc {
    if (_client) {
        lockdownd_client_free(_client);
    }
}

@end
