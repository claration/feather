#import "IDeviceInternal.h"

@implementation IDeviceRpPairingFile {
    RpPairingFileHandle *_handle;
}

- (instancetype)initWithHandle:(RpPairingFileHandle *)handle {
    self = [super init];
    if (self) {
        _handle = handle;
    } else {
        rp_pairing_file_free(handle);
    }
    return self;
}

+ (instancetype)generateWithHostname:(NSString *)hostname error:(NSError **)error {
    RpPairingFileHandle *handle = NULL;
    if (!IDeviceCheck(rp_pairing_file_generate(hostname.UTF8String, &handle), error)) {
        return nil;
    }
    return [[self alloc] initWithHandle:handle];
}

- (instancetype)initWithPath:(NSString *)path error:(NSError **)error {
    RpPairingFileHandle *handle = NULL;
    if (!IDeviceCheck(rp_pairing_file_read(path.fileSystemRepresentation, &handle), error)) {
        return nil;
    }
    return [self initWithHandle:handle];
}

- (instancetype)initWithData:(NSData *)data error:(NSError **)error {
    RpPairingFileHandle *handle = NULL;
    if (!IDeviceCheck(rp_pairing_file_from_bytes(data.bytes, data.length, &handle), error)) {
        return nil;
    }
    return [self initWithHandle:handle];
}

- (NSData *)serializedDataWithError:(NSError **)error {
    uint8_t *bytes = NULL;
    uintptr_t length = 0;
    if (!IDeviceCheck(rp_pairing_file_to_bytes(_handle, &bytes, &length), error)) {
        return nil;
    }
    NSData *data = [NSData dataWithBytes:bytes length:length];
    idevice_data_free(bytes, length);
    return data;
}

- (BOOL)writeToPath:(NSString *)path error:(NSError **)error {
    return IDeviceCheck(rp_pairing_file_write(_handle, path.fileSystemRepresentation), error);
}

- (void)dealloc {
    if (_handle) {
        rp_pairing_file_free(_handle);
    }
}

@end
