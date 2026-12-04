#import "IDeviceInternal.h"

NSErrorDomain const IDeviceErrorDomain = @"IDeviceErrorDomain";
NSErrorUserInfoKey const IDeviceErrorSubCodeKey = @"IDeviceErrorSubCode";

BOOL IDeviceCheck(IdeviceFfiError *err, NSError **outError) {
    if (err == NULL) {
        return YES;
    }
    if (outError) {
        NSString *message = err->message ? [NSString stringWithUTF8String:err->message] : nil;
        *outError = [NSError errorWithDomain:IDeviceErrorDomain
                                        code:err->code
                                    userInfo:@{
            NSLocalizedDescriptionKey: message ?: @"Unknown idevice error",
            IDeviceErrorSubCodeKey: @(err->sub_code),
        }];
    }
    idevice_error_free(err);
    return NO;
}

id IDevicePlistToObject(plist_t plist, NSError **outError) {
    char *xml = NULL;
    uint32_t length = 0;
    if (plist_to_xml(plist, &xml, &length) != PLIST_ERR_SUCCESS || xml == NULL) {
        if (outError) {
            *outError = [NSError errorWithDomain:IDeviceErrorDomain
                                            code:-1
                                        userInfo:@{NSLocalizedDescriptionKey: @"Failed to serialize plist"}];
        }
        return nil;
    }
    NSData *data = [NSData dataWithBytes:xml length:length];
    plist_mem_free(xml);
    return [NSPropertyListSerialization propertyListWithData:data
                                                     options:NSPropertyListImmutable
                                                      format:NULL
                                                       error:outError];
}
