#import "IDeviceInternal.h"
#import <arpa/inet.h>
#import <netinet/in.h>
#import <sys/socket.h>

static BOOL IDeviceFillSockaddr(NSString *host, uint16_t port, struct sockaddr_storage *out, NSError **error) {
    memset(out, 0, sizeof(*out));

    struct sockaddr_in *v4 = (struct sockaddr_in *)out;
    if (inet_pton(AF_INET, host.UTF8String, &v4->sin_addr) == 1) {
        v4->sin_family = AF_INET;
        v4->sin_port = htons(port);
#ifdef __APPLE__
        v4->sin_len = sizeof(struct sockaddr_in);
#endif
        return YES;
    }

    memset(out, 0, sizeof(*out));
    struct sockaddr_in6 *v6 = (struct sockaddr_in6 *)out;
    if (inet_pton(AF_INET6, host.UTF8String, &v6->sin6_addr) == 1) {
        v6->sin6_family = AF_INET6;
        v6->sin6_port = htons(port);
#ifdef __APPLE__
        v6->sin6_len = sizeof(struct sockaddr_in6);
#endif
        return YES;
    }

    if (error) {
        *error = [NSError errorWithDomain:IDeviceErrorDomain code:-4
                                 userInfo:@{NSLocalizedDescriptionKey: @"Host must be an IPv4 or IPv6 address literal"}];
    }
    return NO;
}

@implementation IDeviceProvider {
    IdeviceProviderHandle *_handle;
}

- (instancetype)initWithPairingFile:(IDevicePairingFile *)pairingFile
                               host:(NSString *)host
                               port:(uint16_t)port
                              label:(NSString *)label
                              error:(NSError **)error {
    IdevicePairingFile *pf = pairingFile.handle;
    if (pf == NULL) {
        if (error) {
            *error = [NSError errorWithDomain:IDeviceErrorDomain code:-3
                                     userInfo:@{NSLocalizedDescriptionKey: @"Pairing file was already consumed"}];
        }
        return nil;
    }

    struct sockaddr_storage addr;
    if (!IDeviceFillSockaddr(host, port, &addr, error)) {
        return nil;
    }

    IdeviceProviderHandle *handle = NULL;
    if (!IDeviceCheck(idevice_tcp_provider_new((const idevice_sockaddr *)&addr, pf, label.UTF8String, &handle),
                      error)) {
        return nil;
    }
	
    [pairingFile markConsumed];

    self = [super init];
    if (self) {
        _handle = handle;
    } else {
        idevice_provider_free(handle);
    }
    return self;
}

- (IdeviceProviderHandle *)handle {
    return _handle;
}

- (IDevicePairingFile *)pairingFileWithError:(NSError **)error {
    IdevicePairingFile *pf = NULL;
    if (!IDeviceCheck(idevice_provider_get_pairing_file(_handle, &pf), error)) {
        return nil;
    }
    return [[IDevicePairingFile alloc] initWithHandle:pf];
}

- (void)dealloc {
    if (_handle) {
        idevice_provider_free(_handle);
    }
}

@end
