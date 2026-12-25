#import "IDeviceInternal.h"

static NSString *IDeviceString(const char *c) {
    return c ? ([NSString stringWithUTF8String:c] ?: @"") : @"";
}

static void IDevicePinTrampoline(const char *pin, void *context) {
    IDevicePinHandler handler = (__bridge IDevicePinHandler)context;
    if (handler && pin) {
        handler(IDeviceString(pin));
    }
}

#pragma mark - PeerDeviceInfo

@implementation IDevicePeerDeviceInfo

- (instancetype)initByConsumingPeer:(RpPairingPeerDeviceC *)peer {
    if (peer == NULL) {
        return nil;
    }
    self = [super init];
    if (self) {
        _accountID = [IDeviceString(peer->account_id) copy];
        _model = [IDeviceString(peer->model) copy];
        _name = [IDeviceString(peer->name) copy];
        _udid = [IDeviceString(peer->udid) copy];
        _altIRK = [NSData dataWithBytes:peer->alt_irk length:sizeof(peer->alt_irk)];
    }
    rppairing_peer_device_free(peer);
    return self;
}

@end

#pragma mark - Result

@implementation IDevicePairableHostResult

- (instancetype)initWithPairingFile:(IDeviceRpPairingFile *)file
                         hostAltIRK:(NSData *)hostAltIRK
                         peerDevice:(IDevicePeerDeviceInfo *)peer {
    self = [super init];
    if (self) {
        _pairingFile = file;
        _hostAltIRK = [hostAltIRK copy];
        _peerDevice = peer;
    }
    return self;
}

@end

#pragma mark - Cancel token

@implementation IDevicePairableHostCancelToken {
    PairableHostCancel *_handle;
}

- (instancetype)init {
    PairableHostCancel *handle = pairable_host_cancel_new();
    if (handle == NULL) {
        return nil;
    }
    self = [super init];
    if (self) {
        _handle = handle;
    } else {
        pairable_host_cancel_free(handle);
    }
    return self;
}

- (PairableHostCancel *)handle {
    return _handle;
}

- (void)signal {
    pairable_host_cancel_signal(_handle);
}

- (void)dealloc {
    if (_handle) {
        pairable_host_cancel_free(_handle);
    }
}

@end

#pragma mark - PairableHost

@implementation IDevicePairableHost {
    PairableHostHandle *_handle;
}

+ (IDevicePairableHostResult *)acceptPairingWithName:(NSString *)name
                                               model:(NSString *)model
                                                port:(uint16_t)port
                                allowsPinlessPairing:(BOOL)allowsPinlessPairing
                                         cancelToken:(IDevicePairableHostCancelToken *)cancelToken
                                          pinHandler:(IDevicePinHandler)pinHandler
                                               error:(NSError **)error {
    IDevicePinHandler handler = [pinHandler copy];
    uint8_t hostAltIRK[16] = {0};
    RpPairingPeerDeviceC *peer = NULL;
    RpPairingFileHandle *file = NULL;

    IdeviceFfiError *err = pairable_host_accept_with_options(name.UTF8String,
                                                             model.UTF8String,
                                                             port,
                                                             allowsPinlessPairing,
                                                             handler ? IDevicePinTrampoline : NULL,
                                                             (__bridge void *)handler,
                                                             cancelToken.handle,
                                                             hostAltIRK,
                                                             &peer,
                                                             &file);
	
    [handler self];

    if (!IDeviceCheck(err, error)) {
        rppairing_peer_device_free(peer);
        rp_pairing_file_free(file);
        return nil;
    }
    return [[IDevicePairableHostResult alloc]
            initWithPairingFile:[[IDeviceRpPairingFile alloc] initWithHandle:file]
            hostAltIRK:[NSData dataWithBytes:hostAltIRK length:sizeof(hostAltIRK)]
            peerDevice:[[IDevicePeerDeviceInfo alloc] initByConsumingPeer:peer]];
}

+ (instancetype)prepareWithName:(NSString *)name
                          model:(NSString *)model
           allowsPinlessPairing:(BOOL)allowsPinlessPairing
                          error:(NSError **)error {
    PairableHostHandle *handle = NULL;
    char *serviceID = NULL;
    uint8_t *txt = NULL;
    uintptr_t txtLength = 0;
    uint8_t hostAltIRK[16] = {0};

    IdeviceFfiError *err = pairable_host_prepare(name.UTF8String,
                                                 model.UTF8String,
                                                 allowsPinlessPairing,
                                                 &handle,
                                                 &serviceID,
                                                 &txt,
                                                 &txtLength,
                                                 hostAltIRK);
    if (!IDeviceCheck(err, error)) {
        pairable_host_free(handle);
        if (serviceID) idevice_string_free(serviceID);
        if (txt) idevice_data_free(txt, txtLength);
        return nil;
    }

    IDevicePairableHost *host = [[self alloc] initPrivate];
    host->_handle = handle;
    host->_serviceID = [IDeviceString(serviceID) copy];
    host->_txtRecordData = txt ? [NSData dataWithBytes:txt length:txtLength] : [NSData data];
    host->_hostAltIRK = [NSData dataWithBytes:hostAltIRK length:sizeof(hostAltIRK)];
    if (serviceID) idevice_string_free(serviceID);
    if (txt) idevice_data_free(txt, txtLength);
    return host;
}

- (instancetype)initPrivate {
    return [super init];
}

- (IDevicePairableHostResult *)acceptFileDescriptor:(int32_t)fd
                                         pinHandler:(IDevicePinHandler)pinHandler
                                              error:(NSError **)error {
    IDevicePinHandler handler = [pinHandler copy];
    RpPairingPeerDeviceC *peer = NULL;
    RpPairingFileHandle *file = NULL;

    IdeviceFfiError *err = pairable_host_accept_fd(_handle,
                                                   fd,
                                                   handler ? IDevicePinTrampoline : NULL,
                                                   (__bridge void *)handler,
                                                   &peer,
                                                   &file);
    [handler self];

    if (!IDeviceCheck(err, error)) {
        rppairing_peer_device_free(peer);
        rp_pairing_file_free(file);
        return nil;
    }
    return [[IDevicePairableHostResult alloc]
            initWithPairingFile:[[IDeviceRpPairingFile alloc] initWithHandle:file]
            hostAltIRK:_hostAltIRK
            peerDevice:[[IDevicePeerDeviceInfo alloc] initByConsumingPeer:peer]];
}

- (void)dealloc {
    if (_handle) {
        pairable_host_free(_handle);
    }
}

@end
