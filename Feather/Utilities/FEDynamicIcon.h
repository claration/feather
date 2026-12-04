//
//  FRIconGenerator.h
//  TestUIKitObjC
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface FEDynamicIcon : NSObject

/// Generates a customized and tinted app icon from a given file URL using IconServices and NSUserDefaults settings.
/// @param url The local file URL pointing to the source image (e.g., PNG).
+ (UIImage * _Nullable)generateIconFromURL:(NSURL *)url;

@end

NS_ASSUME_NONNULL_END
