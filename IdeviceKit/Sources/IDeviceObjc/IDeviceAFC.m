#import "IDeviceInternal.h"

@interface IDeviceAFC : NSObject
@end

@implementation IDeviceAFC {
    AfcClientHandle *_client;
    IDeviceProvider *_provider;
}

- (instancetype)initWithProvider:(IDeviceProvider *)provider error:(NSError **)error {
    AfcClientHandle *client = NULL;
    if (!IDeviceCheck(afc_client_connect(provider.handle, &client), error)) {
        return nil;
    }
    self = [super init];
    if (self) {
        _client = client;
        _provider = provider;
    } else {
        afc_client_free(client);
    }
    return self;
}

- (NSArray<NSString *> *)contentsOfDirectoryAtPath:(NSString *)path error:(NSError **)error {
    char **entries = NULL;
    size_t count = 0;
    if (!IDeviceCheck(afc_list_directory(_client, path.UTF8String, &entries, &count), error)) {
        return nil;
    }
    NSMutableArray<NSString *> *result = [NSMutableArray arrayWithCapacity:count];
    for (size_t i = 0; i < count; i++) {
        if (entries[i]) {
            [result addObject:[NSString stringWithUTF8String:entries[i]]];
            idevice_string_free(entries[i]);
        }
    }
    free(entries);
    return result;
}

- (BOOL)createDirectoryAtPath:(NSString *)path error:(NSError **)error {
    return IDeviceCheck(afc_make_directory(_client, path.UTF8String), error);
}

- (BOOL)removeItemAtPath:(NSString *)path error:(NSError **)error {
    return IDeviceCheck(afc_remove_path_and_contents(_client, path.UTF8String), error);
}

- (NSData *)readFileAtPath:(NSString *)path error:(NSError **)error {
    AfcFileHandle *file = NULL;
    if (!IDeviceCheck(afc_file_open(_client, path.UTF8String, AfcRdOnly, &file), error)) {
        return nil;
    }
    uint8_t *bytes = NULL;
    size_t length = 0;
    BOOL ok = IDeviceCheck(afc_file_read_entire(file, &bytes, &length), error);
    NSData *data = nil;
    if (ok) {
        data = [NSData dataWithBytes:bytes length:length];
        if (bytes) {
            afc_file_read_data_free(bytes, length);
        }
    }
    NSError *closeError = nil;
    BOOL closed = IDeviceCheck(afc_file_close(file), &closeError);
    if (ok && !closed) {
        if (error) *error = closeError;
        return nil;
    }
    return data;
}

- (BOOL)writeData:(NSData *)data toPath:(NSString *)path error:(NSError **)error {
    AfcFileHandle *file = NULL;
    if (!IDeviceCheck(afc_file_open(_client, path.UTF8String, AfcWrOnly, &file), error)) {
        return NO;
    }
    BOOL ok = IDeviceCheck(afc_file_write(file, data.bytes, data.length), error);
    NSError *closeError = nil;
    BOOL closed = IDeviceCheck(afc_file_close(file), &closeError);
    if (ok && !closed) {
        if (error) *error = closeError;
        return NO;
    }
    return ok;
}

- (void)dealloc {
    if (_client) {
        afc_client_free(_client);
    }
}

@end
