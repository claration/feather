#import "IDeviceInternal.h"

@implementation IDevicePairingFile {
    IdevicePairingFile *_handle;
}

- (instancetype)initWithHandle:(IdevicePairingFile *)handle {
    self = [super init];
    if (self) {
        _handle = handle;
    } else {
        idevice_pairing_file_free(handle);
    }
    return self;
}

- (instancetype)initWithPath:(NSString *)path error:(NSError **)error {
    IdevicePairingFile *handle = NULL;
    if (!IDeviceCheck(idevice_pairing_file_read(path.fileSystemRepresentation, &handle), error)) {
        return nil;
    }
    return [self initWithHandle:handle];
}

- (instancetype)initWithData:(NSData *)data error:(NSError **)error {
    IdevicePairingFile *handle = NULL;
    if (!IDeviceCheck(idevice_pairing_file_from_bytes(data.bytes, data.length, &handle), error)) {
        return nil;
    }
    return [self initWithHandle:handle];
}

- (IdevicePairingFile *)handle {
    return _handle;
}

- (BOOL)isValid {
    return _handle != NULL;
}

- (void)markConsumed {
    _handle = NULL;
}

- (NSData *)serializedDataWithError:(NSError **)error {
    if (_handle == NULL) {
        if (error) {
            *error = [NSError errorWithDomain:IDeviceErrorDomain code:-3
                                     userInfo:@{NSLocalizedDescriptionKey: @"Pairing file was consumed by a provider"}];
        }
        return nil;
    }
    uint8_t *bytes = NULL;
    uintptr_t size = 0;
    if (!IDeviceCheck(idevice_pairing_file_serialize(_handle, &bytes, &size), error)) {
        return nil;
    }
    NSData *data = [NSData dataWithBytes:bytes length:size];
    idevice_data_free(bytes, size);
    return data;
}

- (void)dealloc {
    if (_handle) {
        idevice_pairing_file_free(_handle);
    }
}

@end
